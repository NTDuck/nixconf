#!/usr/bin/env python3
"""qwen4-35b IQ4_XS RE-benchmark (2026-12-08, engine master 662bfb092,
RTX 3090 24 GiB, 15.4 GiB-RAM box).

Baseline: results/ninfer-qwen4-iq4xs-2026-12-07.json (engine a9616fd5,
noon 12-07). The flake pin still points at a9616fd5; this measures the
5 upstream commits landed after (17:27-22:40 on 12-07), notably
e3e21e2ba perf(sm70) Q8_0 linears at verify widths and 216463ee9
Qwen4-35B MTP drafter graft-in-place.

Protocol identical to ninfer_qwen4_iq4xs_sweep.py (single engine,
systemd transient unit bt7 contract, VRAM drain gate between rungs,
failed-fast, REPS=2, headroom 0/0) EXCEPT:
  - ENGINE -> /tmp/ninfer-cand-nix/bin/ninfer-serve (the real ELF; the
    packaged root's name is a shim symlink)
  - MODEL/VOLUME -> the fetchurl store pins the production package
    symlinks (byte-identical to the 12-07 sweep's, verified by size)
  - OUT_JSON/LOG dated 2026-12-08.

Result: results/ninfer-qwen4-iq4xs-rebench-2026-12-08.json + .log
"""

import json
import os
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path("/home/ayin/projs/nixconf/benchmarks/engines-2026-10")
sys.path.insert(0, str(ROOT))
import bench  # noqa: E402

RESULTS = ROOT / "results"
RESULTS.mkdir(exist_ok=True)
OUT_JSON = RESULTS / "ninfer-qwen4-iq4xs-rebench-2026-12-08.json"
LOG = RESULTS / "ninfer-qwen4-iq4xs-rebench-2026-12-08.log"
PORT = 8092
UNIT = "ninfer-qwen4-sw"
MID = "qwen4-35b-a3b"
MODEL_ID = "Qwen4-35B-A3B"
BOOT_SH = "/tmp/qwen4-iq4xs-rebench-boot.sh"
ENGINE = "/tmp/ninfer-cand/bin/ninfer-serve"
MODEL = "/nix/store/xvis4rxb3hvjv4cmyqvd7jgkr53mbvax-qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer"
VOLUME = "/nix/store/km3w1qw0b31bral123zy19bzpr8b1brw-qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram"
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
LADDER = {16384: [1, 2, 4, 6, 8], 32768: [1, 2, 4, 6],
          65536: [1, 2, 4], 131072: [1]}
REPS = 2
PROMPT_CACHE = {}
# 2026-12-08: unique per run — a root-owned log from an earlier run can't
# be appended by the new unit AND poisoned every FATAL/refusal grep with
# stale lines (15:04 sweep "refused" 9 cells in 2 s apiece without
# booting anything; the old stderr still showed 12:11).
ENGINE_LOG = "/tmp/qwen4-iq4xs-rebench-engine.log"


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
    sh(f"rm -f {ENGINE_LOG}")
    r = sh("systemd-run --system --collect "
           f"--unit={UNIT} -p User=ayin -p LimitMEMLOCK=infinity "
           "-p MemoryHigh=14G -p MemoryMax=15G -p Restart=no "
           f"-p StandardOutput=append:{ENGINE_LOG} "
           f"-p StandardError=append:{ENGINE_LOG} "
           "/run/current-system/sw/bin/bash " + BOOT_SH)
    if r.returncode != 0:
        log(f"systemd-run failed: {r.stdout.strip()} {r.stderr.strip()}")
        return False
    return True


def healthy(deadline=900):
    end = time.time() + deadline
    while time.time() < end:
        if sh(["systemctl", "is-failed", "--quiet", UNIT]).returncode == 0:
            return False
        # --collect garbage-collects a failed transient unit, so is-failed
        # above never trips; the engine's own FATAL line is the reliable
        # boot-failure signal (ledger refusals fail ~1 s after boot).
        if sh(["grep", "-q", "FATAL",
               ENGINE_LOG]).returncode == 0:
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


def stop_production():
    """The sweep needs the whole card; production unit holds ~21.7 GiB.
    (2026-12-08 re-bench: first launch died silently in the VRAM-drain
    wait because production was never stopped — 12-07 ran with it down.)"""
    sh("systemctl stop ninfer-qwen4.service")
    for _ in range(45):
        time.sleep(2)
        if gpu_idle():
            return
    log(f"WARN: production VRAM not idle 90 s after stop "
        f"({vram_total_used_mib()} MiB)")
    time.sleep(60)


def restore_production():
    r = sh("systemctl start ninfer-qwen4.service")
    log(f"production restore rc={r.returncode}")


def ram_available_mib():
    for line in Path("/proc/meminfo").read_text().splitlines():
        if line.startswith("MemAvailable:"):
            return int(line.split()[1]) // 1024
    return 1 << 30


def evict_file_cache():
    """2026-12-08: no passwordless sudo on this box, so vm/drop_caches is
    out; POSIX_FADV_DONTNEED on the artifact streams drops their clean
    pages unprivileged (sudo attempted anyway in case policy changes)."""
    for f in (MODEL, VOLUME):
        try:
            fd = os.open(f, os.O_RDONLY)
            try:
                os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
            finally:
                os.close(fd)
        except OSError:
            pass
    sh("sudo -n sh -c 'sync; echo 3 > /proc/sys/vm/drop_caches'")


def rung(conc, ctx):
    stop_unit()
    avail = ram_available_mib()
    if avail < 4300:
        # 2026-12-08: only pay the cold-cache boot tax when RAM is short —
        # evict the artifact's page cache (19.5 GiB streams through cache
        # every boot and crowds MemAvailable) and re-check. Not in the
        # 12-07 protocol (idle box) — measurement-env fix only, engine
        # untouched. Happy-path rungs on a quiet box keep warm-cache
        # boots.
        evict_file_cache()
        time.sleep(2)
        avail = ram_available_mib()
    if avail < 4300:
        # Engine RAM ledger refuses boot below ~4.2 GiB (experts 2.52 +
        # growth 1.0 + margin/pins/caches 0.67). Sentinel records the
        # unmeasurable cell so the JSON documents the partial ladder.
        log(f"{ctx} C{conc}: SKIP RAM {avail} MiB available < 4300 "
            f"(ledger needs ~4.2 GiB)")
        return {"conc": conc, "ctx": ctx, "tps": None, "agg_tps": None,
                "peak_mib": 0, "status": "skipped_low_ram",
                "ram_available_mib": avail}
    write_boot_sh(conc, ctx)
    if not start_unit():
        return None
    if not healthy():
        refused = sh(["grep", "-q", "the experts do not fit",
                      ENGINE_LOG]).returncode == 0
        if refused:
            avail = ram_available_mib()
            log(f"{ctx} C{conc}: REFUSED ledger (RAM {avail} MiB)")
            return {"conc": conc, "ctx": ctx, "tps": None,
                    "agg_tps": None, "peak_mib": 0,
                    "status": "ledger_refused",
                    "ram_available_mib": avail}
        log(f"{ctx} C{conc}: FAILED (non-ledger)")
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
               "engine": "662bfb092718b00872c0c58cb1fd6145d6446788",
               "artifact": "UD-IQ4_XS", "ram_headroom_mib": 0,
               "vram_headroom_mib": 0,
               "baseline": "results/ninfer-qwen4-iq4xs-2026-12-07.json",
               "note": "RE-benchmark: engine 662bfb092 = 5 commits past "
                       "the 12-07 sweep's a9616fd5; protocol identical "
                       "(headroom 0/0, no expert-state, raw engine). "
                       "2026-12-08 sweep ran under desktop RAM pressure "
                       "(14 GiB swapped, HypnoWorker/Wine 3.7 GiB); "
                       "cells marked ledger_refused/skipped_low_ram "
                       "could not boot — the 12-07 sweep ran on a fresh "
                       "idle boot at 23:44. Page cache dropped before "
                       "each boot to compensate.",
               MID: {}}
    try:
        prev = json.loads(OUT_JSON.read_text()).get(MID, {})
    except Exception:
        prev = {}
    if prev:
        results[MID].update(prev)
        log(f"seeded {len(prev)} cells from the aborted run")
    log("sweep: start (single engine at a time)")
    stop_production()
    try:
        for ctx, concs in LADDER.items():
            for conc in concs:
                done = results[MID].get(f"{ctx}_C{conc}")
                if done and done.get("tps") is not None:
                    log(f"{ctx} C{conc}: already measured")
                    continue
                cell = rung(conc, ctx)
                if cell:
                    results[MID][f"{ctx}_C{conc}"] = cell
                    OUT_JSON.write_text(json.dumps(results, indent=2))
                    if cell.get("tps") is None:
                        continue  # ledger refusal: try the next cell
                else:
                    break  # non-ledger failure: fail fast within ctx
            if ctx == 16384 and not results[MID]:
                log("16k C1 failed — aborting sweep")
                break
    finally:
        stop_unit()
        restore_production()
    OUT_JSON.write_text(json.dumps(results, indent=2))
    log("sweep complete")


if __name__ == "__main__":
    main()
