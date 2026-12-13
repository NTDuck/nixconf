#!/usr/bin/env python3
"""Unified Qwen4-35B-A3B NInfer benchmark runner (RTX 3090 24 GiB, 15.4 GiB RAM).

Supports both ashalliants/ninfer-3090 (v0.25.0) and iamwavecut/ninfer-all
(2026-12-13.2) variants using the same systemd transient-unit protocol as
ninfer_qwen4_iq4xs_rebench.py.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import time

ROOT = Path("/home/ayin/projs/nixconf/benchmarks/engines-2026-10")
sys.path.insert(0, str(ROOT))
import bench  # noqa: E402

RESULTS = ROOT / "results"
RESULTS.mkdir(exist_ok=True)
PORT = 8092
UNIT = "ninfer-qwen4-sw"
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
BOOT_SH = "/tmp/qwen4-bench-boot.sh"

ALL_ROOT = "/tmp/ninfer-all"
FORK_ROOT = "/tmp/ninfer-3090"

VARIANTS = {
    "iq4xs-v025": {
        "family": "fork",
        "engine": f"{FORK_ROOT}/ninfer-serve.real",
        "model": f"{FORK_ROOT}/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer",
        "ngram": f"{FORK_ROOT}/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram",
        "model_id": "qwen4-35b-a3b",
        "ladder": {16384: [1, 2, 4, 6, 8], 32768: [1, 2, 4, 6], 65536: [1, 2, 4], 131072: [1]},
    },
    "iq3s": {
        "family": "all",
        "engine": f"{ALL_ROOT}/ninfer-serve",
        "model": f"{ALL_ROOT}/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-ninfer-v3.ninfer",
        "ngram": f"{ALL_ROOT}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer",
        "model_id": "qwen4-35b-a3b-iq3s",
        "ladder": {16384: [1, 2, 4, 6, 8], 32768: [1, 2, 4, 6, 8], 65536: [1, 2, 4, 6], 131072: [1, 2]},
    },
    "iq2s": {
        "family": "all",
        "engine": f"{ALL_ROOT}/ninfer-serve",
        "model": f"{ALL_ROOT}/models/Qwen4-35B-A3B-GSQ-RCO-IQ2_S-ninfer-v3.ninfer",
        "ngram": f"{ALL_ROOT}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer",
        "model_id": "qwen4-35b-a3b-iq2s",
        "ladder": {16384: [1, 2, 4, 8], 32768: [1, 2, 4, 8], 65536: [1, 2, 4, 8], 131072: [1, 2, 4]},
    },
    "iq3xxs-uncensored": {
        "family": "all",
        "engine": f"{ALL_ROOT}/ninfer-serve",
        "model": f"{ALL_ROOT}/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer",
        "ngram": f"{ALL_ROOT}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer",
        "model_id": "qwen4-35b-a3b-iq3xxs-uncensored",
        "ladder": {16384: [1, 2, 4, 6, 8], 32768: [1, 2, 4, 6, 8], 65536: [1, 2, 4, 6], 131072: [1, 2]},
    },
    "looped": {
        "family": "all",
        "engine": f"{ALL_ROOT}/ninfer-serve",
        "model": f"{ALL_ROOT}/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer",
        "ngram": f"{ALL_ROOT}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer",
        "adapter": f"{ALL_ROOT}/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer",
        "model_id": "qwen4-35b-a3b-looped",
        "ladder": {16384: [1, 2, 4, 6], 32768: [1, 2, 4], 65536: [1, 2, 4], 131072: [1, 2]},
    },
}

PROMPT_CACHE = {}


def sh(cmd):
    return subprocess.run(cmd, shell=isinstance(cmd, str), capture_output=True, text=True)


def vram_used_mib():
    r = sh(["nvidia-smi", f"--id={GPU_UUID}", "--query-gpu=memory.used", "--format=csv,noheader,nounits"])
    try:
        return int(r.stdout.strip().splitlines()[0])
    except (IndexError, ValueError):
        return 24576


def ram_available_mib():
    for line in Path("/proc/meminfo").read_text().splitlines():
        if line.startswith("MemAvailable:"):
            return int(line.split()[1]) // 1024
    return 1 << 30


def evict_file_cache(paths):
    for f in paths:
        try:
            fd = os.open(f, os.O_RDONLY)
            try:
                os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
            finally:
                os.close(fd)
        except OSError:
            pass


def write_boot_sh(cfg, conc, ctx):
    if cfg["family"] == "fork":
        args = (
            f"--model-id {cfg['model_id']} "
            f"--ngram-volume {cfg['ngram']} --ngram-ram-mib 0 "
            f"--max-concurrency {conc} --max-context {ctx} --kv-capacity {ctx} "
            f"--device-state-slots {conc} --kv-dtype int8 --prefill-chunk 1024 "
            f"--spec mtp --draft-tokens 2 --mtp-joint-acceptance "
            f"--gdn-async-commit --shared-expert-stream --gdn-head-map "
            f"--moe-precast-input --prefill-cpu-share 0.4 --partial-ram-residency "
            f"--ram-headroom-mib 0 --vram-headroom-mib 0"
        )
    else:
        adapter = f"--loop-adapter {cfg['adapter']} " if cfg.get("adapter") else ""
        spec = cfg.get("spec", "mtp")
        args = (
            f"--model-id {cfg['model_id']} "
            f"--ngram-table {cfg['ngram']} --ngram-residency disk --ngram-io direct "
            f"--ngram-ram-mib 0 --expert-residency device --kv-resident all "
            f"--host-kv-mib 0 --kv-dtype int8 --max-concurrency {conc} "
            f"--max-context {ctx} --kv-capacity {ctx} --device-state-slots {conc} "
            f"--spec {spec} --draft-tokens 2 {adapter}"
        )
    body = (
        f"#!/usr/bin/env bash\n"
        f"export CUDA_VISIBLE_DEVICES={GPU_UUID}\n"
        f"export LD_LIBRARY_PATH=/run/opengl-driver/lib\n"
        f"exec {cfg['engine']} {cfg['model']} --host 127.0.0.1 --port {PORT} {args}\n"
    )
    Path(BOOT_SH).write_text(body)
    Path(BOOT_SH).chmod(0o755)


def stop_unit():
    sh(f"systemctl stop {UNIT}.service")
    for _ in range(45):
        time.sleep(2)
        if vram_used_mib() < 1500:
            return
    time.sleep(30)


def healthy(model_id, engine_log, deadline=180):
    end = time.time() + deadline
    while time.time() < end:
        if sh(["systemctl", "is-failed", "--quiet", UNIT]).returncode == 0:
            return False
        if Path(engine_log).exists() and sh(["grep", "-q", "-E", "FATAL|out of memory|usage:", engine_log]).returncode == 0:
            return False
        r = sh(["curl", "-s", "-m", "5", f"http://127.0.0.1:{PORT}/v1/models"])
        if r.returncode != 0 or not r.stdout.strip():
            time.sleep(4)
            continue
        r2 = sh([
            "curl", "-s", "-m", "60", f"http://127.0.0.1:{PORT}/v1/chat/completions",
            "-d", json.dumps({"model": model_id, "messages": [{"role": "user", "content": "hi"}], "max_tokens": 1}),
        ])
        if r2.returncode == 0 and '"choices"' in r2.stdout:
            return True
        time.sleep(4)
    return False


def measure_tps(model_id, conc, ctx_tokens):
    prompts = PROMPT_CACHE.setdefault(ctx_tokens, [bench.corpus_prompt(ctx_tokens, i) for i in range(8)])
    with ThreadPoolExecutor(max_workers=conc) as pool:
        lanes = list(pool.map(lambda p: bench.sse_chat(PORT, model_id, p, 256), prompts[:conc]))
    per_agent = [ln["decode_tps"] for ln in lanes if ln and ln.get("decode_tps")]
    agg = sum(ln.get("decode_tps") or 0 for ln in lanes)
    return (round(statistics.median(per_agent), 1) if per_agent else 0.0, round(agg, 1))


def run_variant(name, quick=False, reps=2):
    cfg = VARIANTS[name]
    out_json = RESULTS / f"ninfer-qwen4-{name}-2026-12-13.json"
    log_path = RESULTS / f"ninfer-qwen4-{name}-2026-12-13.log"

    def log(msg):
        line = f"[{time.strftime('%H:%M:%S')}] [{name}] {msg}"
        print(line, flush=True)
        with log_path.open("a") as f:
            f.write(line + "\n")

    results = {"variant": name, "family": cfg["family"], "model": Path(cfg["model"]).name, cfg["model_id"]: {}}
    if out_json.exists():
        try:
            results[cfg["model_id"]].update(json.loads(out_json.read_text()).get(cfg["model_id"], {}))
        except Exception:
            pass

    ladder = {16384: [1, 8], 65536: [1, 4], 131072: [1]} if quick else cfg["ladder"]
    log("starting sweep")
    sh("systemctl stop ninfer-qwen4.service")
    for _ in range(45):
        if vram_used_mib() < 1500:
            break
        time.sleep(2)

    try:
        for ctx, concs in ladder.items():
            for conc in concs:
                key = f"{ctx}_C{conc}"
                done = results[cfg["model_id"]].get(key)
                if done and done.get("tps") is not None:
                    log(f"{key}: already measured")
                    continue
                stop_unit()
                if ram_available_mib() < 4300:
                    evict_file_cache([cfg["model"], cfg["ngram"]])
                    time.sleep(2)
                write_boot_sh(cfg, conc, ctx)
                engine_log = f"/tmp/qwen4-bench-{os.getpid()}-{name}-{ctx}-C{conc}.log"
                r = sh(
                    f"systemd-run --system --collect --unit={UNIT} -p User=ayin "
                    f"-p LimitMEMLOCK=infinity -p MemoryHigh=14G -p MemoryMax=15G -p Restart=no "
                    f"-p StandardOutput=append:{engine_log} -p StandardError=append:{engine_log} "
                    f"/run/current-system/sw/bin/bash {BOOT_SH}"
                )
                if r.returncode != 0 or not healthy(cfg["model_id"], engine_log):
                    log(f"{key}: FAILED/OOM")
                    stop_unit()
                    break
                time.sleep(2)
                vals, aggs = [], []
                for _ in range(reps):
                    tps, agg = measure_tps(cfg["model_id"], conc, ctx)
                    vals.append(tps)
                    aggs.append(agg)
                    time.sleep(2)
                peak = vram_used_mib()
                cell = {"conc": conc, "ctx": ctx, "tps": round(statistics.median(vals), 1),
                        "agg_tps": round(statistics.median(aggs), 1), "peak_mib": peak}
                results[cfg["model_id"]][key] = cell
                out_json.write_text(json.dumps(results, indent=2))
                log(f"{key}: OK tps={cell['tps']} agg={cell['agg_tps']} peak={peak}MiB")
                stop_unit()
    finally:
        stop_unit()
        sh("systemctl start ninfer-qwen4.service")
    out_json.write_text(json.dumps(results, indent=2))
    log("sweep complete")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--variant", nargs="+", choices=list(VARIANTS.keys()), default=["iq4xs-v025"])
    p.add_argument("--custom-name", help="Benchmark /tmp/bench-model.ninfer under this name")
    p.add_argument("--spec", default="mtp", help="Speculative decoding mode for --custom-name")
    p.add_argument("--quick", action="store_true")
    p.add_argument("--reps", type=int, default=2)
    args = p.parse_args()
    if args.custom_name:
        VARIANTS[args.custom_name] = {
            "family": "all",
            "engine": f"{ALL_ROOT}/ninfer-serve",
            "model": "/tmp/bench-model.ninfer",
            "ngram": f"{ALL_ROOT}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer",
            "model_id": args.custom_name,
            "spec": args.spec,
            "ladder": {16384: [1, 2, 4, 6, 8], 32768: [1, 2, 4, 6, 8], 65536: [1, 2, 4, 6], 131072: [1, 2]},
        }
        run_variant(args.custom_name, quick=args.quick, reps=args.reps)
        return
    for v in args.variant:
        run_variant(v, quick=args.quick, reps=args.reps)


if __name__ == "__main__":
    main()
