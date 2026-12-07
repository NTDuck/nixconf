#!/usr/bin/env python3
"""qwen4-35b 16k concurrency ladder + 32k fit probe (2026-12-07,
engine v0.24.0-rtx3090-687dc24a, THIS 15.4 GiB-RAM box).

Adapted from ninfer_qwen4_sweep.py after the boot-test findings:
- 32k refuses on RAM ledger (banks 5.44G + margin vs available) with
  Steam closed; 16k fits with --ram-headroom-mib 0. So the ctx ladder
  is: 16k (ladder C1..C4) + a single 32k C1 fit probe (expected
  refusal -> recorded as null, not retried).
- Engine boots via systemd transient unit (bt7 contract: User=ayin,
  LimitMEMLOCK=infinity, MemoryHigh=14G, MemoryMax=15G) — NOT direct
  exec (prlimit EPERM) and NOT the production unit (not installed).
- Resource-safety contract unchanged: ONE engine at a time, failed-fast,
  VRAM drain gate between rungs, systemd-run wrapper.

Result: results/ninfer-qwen4-16k-2026-12-07.json + .log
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
OUT_JSON = RESULTS / "ninfer-qwen4-16k-2026-12-07.json"
LOG = RESULTS / "ninfer-qwen4-16k-2026-12-07.log"
PORT = 8092
UNIT = "ninfer-qwen4-sw"
MID = "qwen4-35b-a3b"
MODEL_ID = "Qwen4-35B-A3B"
BOOT_SH = "/tmp/qwen4-boot.sh"          # edited per rung (conc/ctx/headroom)
ENGINE = "/tmp/ninfer-engine-v0.24.0/bin/ninfer-serve"
MODEL = "/nix/store/b7r80ifjsxn5qg0n3i77v0ymbmdwsh7j-qwen4-35b-a3b-ud-q4_k_xl-mtp.ninfer"
VOLUME = "/nix/store/j7n8ycm2ddjhk8bv3bdhfccqdq5mj4ph-qwen4-35b-a3b-ud-q4_k_xl-mtp.ninfer.ngram"
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
CONCS = [1, 2, 4]
REPS = 2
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
    r = sh(["nvidia-smi", "--id=" + GPU_UUID,
            "--query-gpu=memory.used", "--format=csv,noheader,nounits"])
    try:
        return int(r.stdout.strip().splitlines()[0])
    except (IndexError, ValueError):
        return 24576


def gpu_idle():
    return vram_total_used_mib() < 1500


def write_boot_sh(conc, ctx, headroom=0):
    body = f"""#!/usr/bin/env bash
export CUDA_VISIBLE_DEVICES={GPU_UUID}
export LD_LIBRARY_PATH=/run/opengl-driver/lib
exec {ENGINE} {MODEL} \\
  --host 127.0.0.1 --port {PORT} \\
  --ngram-volume {VOLUME} \\
  --partial-ram-residency \\
  --max-concurrency {conc} --max-context {ctx} --kv-capacity {ctx} \\
  --device-state-slots {conc} \\
  --kv-dtype int8 --prefill-chunk 1024 \\
  --spec mtp --draft-tokens 2 --mtp-joint-acceptance \\
  --gdn-async-commit --shared-expert-stream --gdn-head-map \\
  --moe-precast-input --prefill-cpu-share 0.4 --ram-headroom-mib {headroom}
"""
    Path(BOOT_SH).write_text(body)
    Path(BOOT_SH).chmod(0o755)


def stop_unit():
    sh(f"systemctl stop {UNIT}.service")
    for _ in range(45):
        time.sleep(2)
        if gpu_idle():
            return
    log(f"WARN: VRAM not idle 90 s after stop ({vram_total_used_mib()} MiB)")
    time.sleep(60)


def start_unit():
    sh(f"rm -f /tmp/qwen4-sw.log")
    r = sh("systemd-run --system --collect "
           f"--unit={UNIT} -p User=ayin -p LimitMEMLOCK=infinity "
           "-p MemoryHigh=14G -p MemoryMax=15G -p Restart=no "
           "-p StandardOutput=append:/tmp/qwen4-sw.log "
           f"-p StandardError=append:/tmp/qwen4-sw.log "
           "/run/current-system/sw/bin/bash " + BOOT_SH)
    if r.returncode != 0:
        log(f"systemd-run failed: {r.stdout.strip()} {r.stderr.strip()}")
        return False
    return True


def healthy(deadline=900):
    """Load is minutes-long on first rung (artifact read + expert
    residency); later rungs reuse page cache but still verify."""
    end = time.time() + deadline
    while time.time() < end:
        if sh(["systemctl", "is-failed", "--quiet", UNIT]).returncode == 0:
            return False
        r = sh(["curl", "-s", "-m", "5", f"http://127.0.0.1:{PORT}/v1/models"])
        if r.returncode != 0 or not r.stdout.strip():
            time.sleep(5)
            continue
        r2 = sh(["curl", "-s", "-m", "60",
                 f"http://127.0.0.1:{PORT}/v1/chat/completions",
                 "-d", json.dumps({"model": MODEL_ID,
                                   "messages": [{"role": "user",
                                                 "content": "hi"}],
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
    return (round(statistics.median(per_agent), 1) if per_agent else 0.0,
            round(agg, 1))


def rung(conc, ctx):
    stop_unit()
    write_boot_sh(conc, ctx)
    if not start_unit():
        return None
    if not healthy():
        log(f"16k C{conc}: FAILED (ledger/OOM/refusal)")
        stop_unit()
        return None
    time.sleep(2)
    vals, aggs = [], []
    for _ in range(REPS):
        tps, agg = measure_tps(conc, ctx)
        vals.append(tps)
        aggs.append(agg)
        time.sleep(2)
    peak = vram_total_used_mib()
    cell = {"conc": conc, "ctx": ctx,
            "tps": round(statistics.median(vals), 1),
            "agg_tps": round(statistics.median(aggs), 1),
            "peak_mib": peak}
    log(f"16k C{conc}: OK tps={cell['tps']} agg={cell['agg_tps']} peak={peak}MiB")
    stop_unit()
    return cell


def main():
    results = {"box_ram_gib": 15.4, "engine": "v0.24.0-rtx3090-687dc24a",
               "ram_headroom_mib": 0, "note": "16k ladder; 32k+ probed, "
               "ledger-refused on the 15 GiB box", MID: {}}
    log("sweep: start (single engine at a time)")
    try:
        for conc in CONCS:
            cell = rung(conc, 16384)
            if cell:
                results[MID][f"16384_C{conc}"] = cell
                OUT_JSON.write_text(json.dumps(results, indent=2))
            else:
                break  # failed-fast: higher C only pins more RAM
        # honest 32k fit probe (C1)
        stop_unit()
        write_boot_sh(1, 32768)
        if start_unit() and healthy(deadline=180):
            time.sleep(2)
            tps, agg = measure_tps(1, 32768)
            results[MID]["32768"] = {"conc": 1, "tps": tps, "agg_tps": agg,
                                     "peak_mib": vram_total_used_mib()}
            log(f"32k C1: OK tps={tps}")
            stop_unit()
        else:
            results[MID]["32768"] = None
            log("32k C1: refused (RAM ledger) — recorded null; ctx ladder "
                "stops here on this box")
            stop_unit()
    finally:
        stop_unit()
        # restore boot script to the 16k C1 champion for the materialization
        write_boot_sh(1, 16384)
    OUT_JSON.write_text(json.dumps(results, indent=2))
    log("sweep complete")


if __name__ == "__main__":
    main()
