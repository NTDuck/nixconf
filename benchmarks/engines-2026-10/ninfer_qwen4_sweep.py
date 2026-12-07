#!/usr/bin/env python3
"""Qwen4-35B-A3B (UD-Q4_K_XL) VRAM/tps sweep — 2026-12-07, engine
v0.24.0-rtx3090-687dc24a.

Modeled on ninfer_granular_sweep.py (same resource-safety contract:
ONE engine at a time, stop-drain-start bracketing, failed-fast,
systemd-run wrapper, nvidia-smi TOTAL-VRAM drain gate). Differences:
- MoE with --partial-ram-residency: the ladder is short by design.
  Probes C1..C4 per ctx, no binary search (upstream measured C1; the
  expert bank, not KV, is the binding constraint — each extra lane
  costs draft state + verification, not 1/C of the bank).
- ctxs: 16k, 32k, 65k, 131k — 262k skipped unless 131k fits with
  >2 GiB headroom (auto-extended).
- The unit boots via shape env (same contract as the other units);
  no profile json exists for the 3090 build, so the sweep never
  touches run.sh.

Result: results/ninfer-qwen4-sweep-2026-12-07.json + .log
"""

import json
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).parent
sys.path.insert(0, str(ROOT))
import bench  # noqa: E402

RESULTS = ROOT / "results"
RESULTS.mkdir(exist_ok=True)
OUT_JSON = RESULTS / "ninfer-qwen4-sweep-2026-12-07.json"
LOG = RESULTS / "ninfer-qwen4-sweep-2026-12-07.log"
SHAPE_DIR = Path("/var/lib/ninfer")
PORT = 8092
UNIT = "ninfer-qwen4"
MID = "qwen4-35b-a3b"
CONCS = [1, 2, 4]
CTXS = [16384, 32768, 65536, 131072]
REPS = 2

MODEL_ID = "test"
PROMPT_CACHE = {}


def log(msg):
    line = f"[{time.strftime('%H:%M:%S')}] {msg}"
    print(line, flush=True)
    with LOG.open("a") as f:
        f.write(line + "\n")


def sh(cmd, **kw):
    return subprocess.run(cmd, shell=isinstance(cmd, str),
                          capture_output=True, text=True, **kw)


def vram_total_used_mib():
    r = sh(["nvidia-smi", "--id=GPU-a4e36250-873d-62c5-912e-fde18d238a6c",
            "--query-gpu=memory.used", "--format=csv,noheader,nounits"])
    try:
        return int(r.stdout.strip().splitlines()[0])
    except (IndexError, ValueError):
        return 24576


def gpu_idle():
    return vram_total_used_mib() < 1500


def stop_unit():
    sh(["systemctl", "--no-ask-password", "stop", UNIT])
    for _ in range(45):  # expert teardown is slow; up to 90 s
        time.sleep(2)
        if gpu_idle():
            break
    else:
        log(f"WARN: VRAM not idle 90 s after stop "
            f"({vram_total_used_mib()} MiB); sleeping 60 more")
        time.sleep(60)


def write_shape(conc, ctx):
    (SHAPE_DIR / f"shape-{UNIT}.env").write_text(
        f"NINFER_CONCURRENCY={conc}\n"
        f"NINFER_CONTEXT={ctx}\n"
        f"NINFER_KV_CAPACITY={ctx}\n"
        f"NINFER_DEVICE_STATE_SLOTS={conc}\n")


def clear_shape():
    (SHAPE_DIR / f"shape-{UNIT}.env").unlink(missing_ok=True)


def healthy(deadline=900):
    """Load is minutes-long (25 GB artifact + expert residency); 15 min
    gate. Failed-fast check included."""
    global MODEL_ID
    end = time.time() + deadline
    while time.time() < end:
        if sh(["systemctl", "is-failed", "--quiet", UNIT]).returncode == 0:
            return False
        r = sh(["curl", "-s", "-m", "5", f"http://127.0.0.1:{PORT}/v1/models"])
        if r.returncode != 0 or not r.stdout.strip():
            time.sleep(5)
            continue
        try:
            MODEL_ID = json.loads(r.stdout)["data"][0]["id"]
        except (KeyError, IndexError, ValueError):
            time.sleep(5)
            continue
        r2 = sh(["curl", "-s", "-m", "60", f"http://127.0.0.1:{PORT}/v1/chat/completions",
                 "-d", json.dumps({"model": MODEL_ID,
                                   "messages": [{"role": "user", "content": "hi"}],
                                   "max_tokens": 1})])
        if r2.returncode == 0 and '"choices"' in r2.stdout:
            return True
        time.sleep(5)
    return False


def measure_tps(conc, ctx_tokens):
    from concurrent.futures import ThreadPoolExecutor
    prompts = PROMPT_CACHE.get(ctx_tokens)
    if not prompts:
        prompts = [bench.corpus_prompt(ctx_tokens, i) for i in range(8)]
        PROMPT_CACHE[ctx_tokens] = prompts
    with ThreadPoolExecutor(max_workers=conc) as pool:
        lanes = list(pool.map(
            lambda p: bench.sse_chat(PORT, MODEL_ID, p, 256), prompts[:conc]))
    per_agent = [ln["decode_tps"] for ln in lanes if ln and ln.get("decode_tps")]
    agg = sum(ln.get("decode_tps") or 0 for ln in lanes)
    return (statistics.median(per_agent) if per_agent else 0.0, agg)


def probe(conc, ctx_tokens):
    vals = []
    for _ in range(REPS):
        tps, _agg = measure_tps(conc, ctx_tokens)
        vals.append(tps)
        time.sleep(2)
    return round(statistics.median(vals), 1)


def main():
    only_ctx = [int(a) for a in sys.argv[1:] if not a.startswith("--")] or None
    results = {}
    if OUT_JSON.exists():
        results = json.loads(OUT_JSON.read_text())
    results.setdefault(MID, {})

    log("sweep: stopping engines before start")
    for unit in ("ninfer-qwen4", "ninfer-df2", "ninfer-df2-turbo",
                 "ninfer-df2-abliterated", "ninfer-df2-coder390",
                 "bonsai2", "bonsai2-abliterated",
                 "ninfer-inkling", "ninfer-inkling-abliterated"):
        sh(["systemctl", "--no-ask-password", "stop", unit])
        time.sleep(3)
    while not gpu_idle():
        time.sleep(5)

    try:
        for ctx in CTXS:
            if only_ctx and ctx not in only_ctx:
                continue
            if str(ctx) in results[MID]:
                log(f"{ctx}: cached, skip")
                continue
            cell = None
            for conc in CONCS:
                stop_unit()
                write_shape(conc, ctx)
                sh(["systemctl", "--no-ask-password", "start", UNIT])
                if healthy():
                    time.sleep(2)
                    tps = probe(conc, ctx)
                    if tps <= 0:
                        log(f"{ctx}: C{conc} started but probe failed")
                        stop_unit()
                        break
                    peak = vram_total_used_mib()
                    log(f"{ctx}: C{conc} OK tps={tps} peak={peak}MiB")
                    cell = {"conc": conc, "tps": tps, "peak_mib": peak}
                else:
                    log(f"{ctx}: C{conc} FAILED (OOM/refusal)")
                    stop_unit()
                    break
            results[MID][str(ctx)] = cell
            OUT_JSON.write_text(json.dumps(results, indent=2))
    finally:
        clear_shape()
        saved = ""
        try:
            saved = (SHAPE_DIR / "active-model").read_text().strip()
        except OSError:
            pass
        log(f"sweep: restoring persisted model: {saved or 'none (turbo default)'}")
        # The system rebuild after the sweep re-activates via the CLI;
        # here just leave VRAM clean. Do NOT auto-start another engine —
        # the config switch decides.
    log("sweep complete")


if __name__ == "__main__":
    main()
