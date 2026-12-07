#!/usr/bin/env python3
"""qwen4-35b IQ4_XS re-benchmark (2026-12-07, engine a9616fd5 master,
RTX 3090 24 GiB, 15.4 GiB-RAM box).

Artifact swap vs the morning's Q4_K_XL sweep
(ninfer_qwen4_16k_sweep.py): UD-IQ4_XS (19.5 GiB) keeps every routed
expert's FRAMES in VRAM at decode (97.4% resident per the model card),
so decode never reads an expert from host RAM; the engine still needs
--partial-ram-residency (its Run-it line requires it on <64 GB hosts:
~2 GiB pinned expert slots + 4 GiB prefix cache instead of the full
16 GiB pin). The n-gram (engram) volume stays disk-streamed
(--ngram-ram-mib 0). Hypothesis to measure: more concurrency AND more
context now fit on the card.

Ladder (resource-safety contract unchanged from the 16k sweep: ONE
engine, systemd transient unit bt7 contract, VRAM drain gate between
rungs, failed-fast):
  16k:  C1 C2 C4 C6 C8          (C8 = upstream MoE ceiling)
  32k:  C1 C2 C4 C6             (stop at first refusal)
  65k:  C1 C2 C4                (stop at first refusal)
 131k:  C1                       (long-context probe)
Engine flags mirror the reworked production unit EXCEPT headroom
(--ram-headroom-mib 0 / --vram-headroom-mib 0: benchmark rig, Steam
closed, desktop idle; production keeps 1024/1024).

Result: results/ninfer-qwen4-iq4xs-2026-12-07.json + .log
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
OUT_JSON = RESULTS / "ninfer-qwen4-iq4xs-2026-12-07.json"
LOG = RESULTS / "ninfer-qwen4-iq4xs-2026-12-07.log"
PORT = 8092
UNIT = "ninfer-qwen4-sw"
MID = "qwen4-35b-a3b"
MODEL_ID = "Qwen4-35B-A3B"
BOOT_SH = "/tmp/qwen4-iq4xs-boot.sh"    # edited per rung (conc/ctx)
ENGINE = "/tmp/ninfer-engine-a9616fd5/bin/ninfer-serve"
MODEL = "/nix/store/xvis4rxb3hvjv4cmyqvd7jgkr53mbvax-qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer"
VOLUME = "/nix/store/km3w1qw0b31bral123zy19bzpr8b1brw-qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram"
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
LADDER = {16384: [1, 2, 4, 6, 8], 32768: [1, 2, 4, 6],
          65536: [1, 2, 4], 131072: [1]}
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


def write_boot_sh(conc, ctx):
    body = f"""#!/usr/bin/env bash
export CUDA_VISIBLE_DEVICES={GPU_UUID}
export LD_LIBRARY_PATH=/run/opengl-driver/lib
exec {ENGINE} {MODEL} \\
  --host 127.0.0.1 --port {PORT} \\
  --ngram-volume {VOLUME} \\
  --ngram-ram-mib 0 \\
  --max-concurrency {conc} --max-context {ctx} --kv-capacity {ctx} \\
  --device-state-slots {conc} \\
  --kv-dtype int8 --prefill-chunk 1024 \\
  --spec mtp --draft-tokens 2 --mtp-joint-acceptance \\
  --gdn-async-commit --shared-expert-stream --gdn-head-map \\
  --moe-precast-input --prefill-cpu-share 0.4 \\
  --partial-ram-residency \\
  --ram-headroom-mib 0 --vram-headroom-mib 0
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
    sh("rm -f /tmp/qwen4-iq4xs.log")
    r = sh("systemd-run --system --collect "
           f"--unit={UNIT} -p User=ayin -p LimitMEMLOCK=infinity "
           "-p MemoryHigh=14G -p MemoryMax=15G -p Restart=no "
           "-p StandardOutput=append:/tmp/qwen4-iq4xs.log "
           "-p StandardError=append:/tmp/qwen4-iq4xs.log "
           "/run/current-system/sw/bin/bash " + BOOT_SH)
    if r.returncode != 0:
        log(f"systemd-run failed: {r.stdout.strip()} {r.stderr.strip()}")
        return False
    return True


def healthy(deadline=900):
    """First rung reads the artifact cold; later rungs reuse page cache
    but still verify end-to-end serving."""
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
        log(f"{ctx} C{conc}: FAILED (ledger/OOM/refusal)")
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
    log(f"{ctx} C{conc}: OK tps={cell['tps']} agg={cell['agg_tps']} "
        f"peak={peak}MiB")
    stop_unit()
    return cell


def main():
    results = {"box_ram_gib": 15.4,
               "engine": "a9616fd5150d721798de31cfc49bae1abc5225d9",
               "artifact": "UD-IQ4_XS", "ram_headroom_mib": 0,
               "vram_headroom_mib": 0,
               "note": "IQ4_XS: experts VRAM-resident, n-gram disk-streamed; "
                       "ladder extended to C8@16k + 65k/131k probes", MID: {}}
    log("sweep: start (single engine at a time)")
    try:
        for ctx, concs in LADDER.items():
            for conc in concs:
                cell = rung(conc, ctx)
                if cell:
                    results[MID][f"{ctx}_C{conc}"] = cell
                    OUT_JSON.write_text(json.dumps(results, indent=2))
                else:
                    # failed-fast WITHIN a ctx: higher C only pins more;
                    # drop to the next ctx down the ladder.
                    break
            # A ctx that refused even C1 means larger ctxs are dead too.
            if ctx == 16384 and not results[MID]:
                log("16k C1 failed — aborting sweep")
                break
    finally:
        stop_unit()
    OUT_JSON.write_text(json.dumps(results, indent=2))
    log("sweep complete")


if __name__ == "__main__":
    main()
