#!/usr/bin/env python3
"""ninfer fork (NTDuck/ninfer-3090, concurrency-64) per-model
max-concurrency x context sweep (2026-11-28).

Same method and resource-safety contract as ninfer_shape_sweep.py
(2026-11-11/13), rerun on the fork engine the nixconf units now serve:
the fork raises kMaximumConcurrency 8->64 in the qwen3_5 runtime (which
also loads ternary bonsai2), so the C ladder extends above 8. Draft
windows self-clamp at high C (cuBLAS prefill-width gate,
kCublasPrefillMinTokens=129), so C>8 shapes run narrower draft K;
throughput is measured, not assumed.

Resource-safety contract (user directive, 2026-11-12):
- ONE engine start at a time; never parallel loads (15 GiB RAM box).
- Run under systemd-run (survives agent terminals); nice/ionice.
- Between shapes: stop the unit, sleep, only then start the next
  (VRAM must fully drain before the next weight load).

Method per (model, ctx):
  for C in 64..1 (ladder below):
    write /var/lib/ninfer/shape-<unit>.env (NINFER_CONCURRENCY/CONTEXT/
    KV_CAPACITY/HOST_STATE_SLOTS), restart <unit>
    wait healthy (curl /v1/models + 1-token chat, 240s); on timeout ->
    OOM/refusal -> stop unit, next lower C.
    healthy -> probe: REPS measured reps at C lanes via bench.sse_chat
    (per-agent decode tps = median of lane medians); record; stop; break.
Result: results/ninfer-fork-shape-sweep.json + .log (fresh file; the
2026-11-13 legacy-engine results stay in ninfer-shape-sweep.json for
before/after comparison).
"""

import json
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).parent
sys.path.insert(0, str(ROOT))
import bench  # noqa: E402  (sse_chat, vram_used_mib)

RESULTS = ROOT / "results"
RESULTS.mkdir(exist_ok=True)
OUT_JSON = RESULTS / "ninfer-fork-shape-sweep.json"
LOG = RESULTS / "ninfer-fork-shape-sweep.log"
SHAPE_DIR = Path("/var/lib/ninfer")
PORT = 8092

# (model-id, unit, spec). The integration rewires the SAME unit names
# onto the fork engine, so one column suffices; spec only matters for
# reporting.
MODELS = [
    ("qwen3.8-27b", "ninfer-df2", "dflash2"),
    ("qwen3.8-27b-turbo", "ninfer-df2-turbo", "mtp"),
    ("qwen3.8-27b-abliterated", "ninfer-df2-abliterated", "mtp"),
    ("qwen3.8-27b-coder390", "ninfer-df2-coder390", "dflash2"),
    ("bonsai2-27b", "bonsai2", "mtp"),
    ("bonsai2-27b-abliterated", "bonsai2-abliterated", "mtp"),
]
CTXS = [16384, 32768, 65536, 131072, 262144]
# Ladder: >8 first (the fork's whole point), then the legacy range.
# Draft windows clamp with 129/C, so fine steps where the clamp moves
# (16->24->32->48) and the full legacy ladder below 8 for comparability.
CONCS = [64, 48, 32, 24, 16, 12, 8, 7, 6, 5, 4, 3, 2, 1]
REPS = 2  # measured reps per (ctx, C); median-of-lane-medians per rep
MODEL_ID = "test"  # set by healthy() from /v1/models
PROMPT_CACHE = {}  # ctx_tokens -> [prompts for max(CONCS) lanes]


def log(msg):
    line = f"[{time.strftime('%H:%M:%S')}] {msg}"
    print(line, flush=True)
    with LOG.open("a") as f:
        f.write(line + "\n")


def sh(cmd, **kw):
    return subprocess.run(cmd, shell=isinstance(cmd, str),
                          capture_output=True, text=True, **kw)


def stop_unit(unit):
    sh(["systemctl", "--no-ask-password", "stop", unit])
    time.sleep(12)  # VRAM must fully drain before the next weight load
                    # (8-17 GiB release observed ~6-9 s on this card)


def write_shape(unit, conc, ctx, spec=""):
    p = SHAPE_DIR / f"shape-{unit}.env"
    # NINFER_DEVICE_STATE_SLOTS (2026-11-28): 0.16.0 renamed the old
    # NINFER_HOST_STATE_SLOTS; the fork's run.sh passthrough list carries
    # DEVICE_STATE_SLOTS -> --device-state-slots.
    lines = (
        f"NINFER_CONCURRENCY={conc}\n"
        f"NINFER_CONTEXT={ctx}\n"
        f"NINFER_KV_CAPACITY={ctx}\n"
        f"NINFER_DEVICE_STATE_SLOTS={conc}\n")
    # Speculative draft window clamps with the cuBLAS prefill round
    # width: max_drafts = (kCublasPrefillMinTokens-1)/C - 1 = 128/C - 1
    # (startup.cpp:1143 mtp, :1167 dflash2). The unit's static
    # NINFER_DRAFT_TOKENS=3 (mtp) / 7 (dflash2 K) exceeds it at C>32 /
    # C>16, and the refusal is structural, not a fit failure. Clamp the
    # env override to min(128/C-1, 3): never above the profile window
    # (K>15 is refused outright, and low-C cells must measure the
    # profile's K, not an unmeasured wider one).
    if spec in ("mtp", "dflash2", "dflash"):
        max_drafts = max(1, min(3, 128 // conc - 1))
        lines += f"NINFER_DRAFT_TOKENS={max_drafts}\n"
    p.write_text(lines)
    return str(p)


def clear_shape(unit):
    (SHAPE_DIR / f"shape-{unit}.env").unlink(missing_ok=True)


def start_unit(unit):
    sh(["systemctl", "--no-ask-password", "start", unit])


def failed_fast(unit):
    """True when the unit already exited with failure (startup refusal:
    OOM/GDN cap/shape error). Without this every refusal would burn the
    full 240 s healthy() deadline (one FATAL line arrives in ~2 s)."""
    r = sh(["systemctl", "is-failed", "--quiet", unit])
    return r.returncode == 0


def healthy(deadline=240, sweep_unit="ninfer-df2"):
    # Readiness = a 1-token chat completion returning 200 (weights can
    # still be loading when /v1/models returns 200 with 503-on-chat).
    global MODEL_ID
    end = time.time() + deadline
    while time.time() < end:
        if failed_fast(sweep_unit):
            return False
        r = sh(["curl", "-s", "-m", "5", f"http://127.0.0.1:{PORT}/v1/models"])
        if r.returncode != 0 or not r.stdout.strip():
            time.sleep(4)
            continue
        try:
            MODEL_ID = json.loads(r.stdout)["data"][0]["id"]
        except (KeyError, IndexError, ValueError):
            time.sleep(4)
            continue
        r2 = sh(["curl", "-s", "-m", "30", f"http://127.0.0.1:{PORT}/v1/chat/completions",
                 "-d", json.dumps({"model": MODEL_ID,
                                   "messages": [{"role": "user", "content": "hi"}],
                                   "max_tokens": 1})])
        if r2.returncode == 0 and '"choices"' in r2.stdout:
            return True
        time.sleep(4)
    return False


def measure_tps(conc, ctx_tokens):
    """One rep: `conc` concurrent SSE lanes (ThreadPoolExecutor);
    per-lane decode tps from bench.sse_chat; returns (median lane
    tps, aggregate tps). Prompts cached per ctx at the ladder's max
    width so every C draws from the same pool."""
    from concurrent.futures import ThreadPoolExecutor
    prompts = PROMPT_CACHE.get(ctx_tokens)
    if not prompts:
        prompts = [bench.corpus_prompt(ctx_tokens, i) for i in range(max(CONCS))]
        PROMPT_CACHE[ctx_tokens] = prompts
    with ThreadPoolExecutor(max_workers=conc) as pool:
        lanes = list(pool.map(
            lambda p: bench.sse_chat(PORT, MODEL_ID, p, 256), prompts[:conc]))
    per_agent = []
    for ln in lanes:
        if ln and ln.get("decode_tps"):
            per_agent.append(ln["decode_tps"])
    agg = sum(ln.get("decode_tps") or 0 for ln in lanes)
    return (statistics.median(per_agent) if per_agent else 0.0, agg)


def probe(conc, ctx):
    vals = []
    for _ in range(REPS):
        tps, _agg = measure_tps(conc, ctx)
        vals.append(tps)
        time.sleep(2)
    return round(statistics.median(vals), 1)


def main():
    only = sys.argv[1:] or None
    # --ladder: sweep every C in CONCS that starts healthy at each ctx
    # (full knee of the aggregate-throughput curve), not just the max
    # working C. Default stays the legacy descending-max behavior
    # (first working C wins, ladder below it).
    ladder = "--ladder" in sys.argv
    only = [a for a in (only or []) if not a.startswith("--")] or None
    results = {}
    if OUT_JSON.exists():
        results = json.loads(OUT_JSON.read_text())

    log("sweep: stopping any active engine before start")
    for _mid, unit, _spec in MODELS:
        stop_unit(unit)
        clear_shape(unit)  # stale pre-integration shapes

    try:
        for mid, unit, spec in MODELS:
            if only and mid not in only:
                continue
            results.setdefault(mid, {})
            for ctx in CTXS:
                if str(ctx) in results[mid] and only is None:
                    log(f"{mid} {ctx}: cached, skip")
                    continue
                found = None
                cells = []
                for c in CONCS:
                    if not ladder and found is not None:
                        break
                    clear_shape(unit)
                    write_shape(unit, c, ctx, spec)
                    stop_unit(unit)  # clean slate (VRAM drain)
                    start_unit(unit)
                    if not healthy(sweep_unit=unit):
                        log(f"{mid} {ctx}: C{c} FAILED to start (OOM/refusal)")
                        stop_unit(unit)
                        continue
                    time.sleep(2)
                    tps = probe(c, ctx)
                    if tps <= 0:
                        log(f"{mid} {ctx}: C{c} started but probe failed; treating as failure")
                        stop_unit(unit)
                        continue
                    peak = bench.vram_used_mib()
                    log(f"{mid} {ctx}: C{c} OK tps={tps} peak={peak}MiB")
                    cell = {"conc": c, "tps": tps, "peak_mib": peak}
                    cells.append(cell)
                    if found is None:
                        found = cell
                    stop_unit(unit)
                if ladder and cells:
                    results[mid][str(ctx)] = cells
                elif found:
                    results[mid][str(ctx)] = found
                else:
                    log(f"{mid} {ctx}: NO concurrency works; recording null")
                    results[mid][str(ctx)] = None
                OUT_JSON.write_text(json.dumps(results, indent=2))
    finally:
        # restore: clear every shape file, restart the persisted model
        # (ninfer-restore's contract: active-model pointer, falling back
        # to the boot-default turbo when nothing is persisted).
        for _mid, unit, _spec in MODELS:
            clear_shape(unit)
        saved = ""
        try:
            saved = (SHAPE_DIR / "active-model").read_text().strip()
        except OSError:
            pass
        unit_map = {
            "qwen3.8-27b": "ninfer-df2",
            "qwen3.8-27b-turbo": "ninfer-df2-turbo",
            "qwen3.8-27b-abliterated": "ninfer-df2-abliterated",
            "qwen3.8-27b-coder390": "ninfer-df2-coder390",
            "bonsai2-27b": "bonsai2",
            "bonsai2-27b-abliterated": "bonsai2-abliterated",
            "inkling-2-mini": "ninfer-inkling",
        }
        restore_unit = unit_map.get(saved, "ninfer-df2-turbo")
        log(f"sweep: restoring {restore_unit} (persisted active model: {saved or 'none'})")
        sh(["systemctl", "--no-ask-password", "start", restore_unit])
    log("sweep complete")


if __name__ == "__main__":
    main()
