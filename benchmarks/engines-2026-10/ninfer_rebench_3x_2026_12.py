#!/usr/bin/env python3
"""Re-benchmark all 20 NInfer entries across concurrency x context.

For each (entry, ctx, conc) cell that fits on the RTX 3090, measures decode
throughput 3 times and computes {mid}±{dist} where:
  mid  = (max(runs) + min(runs)) / 2
  dist = (max(runs) - min(runs)) / 2
Using the single Unicode character '±' (U+00B1).
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import signal
import statistics
import subprocess
import sys
import time

ROOT = Path("/home/ayin/projs/nixconf/benchmarks/engines-2026-10")
sys.path.insert(0, str(ROOT))
import bench  # noqa: E402

RESULTS = ROOT / "results" / "rebench-3x-2026-12"
RESULTS.mkdir(parents=True, exist_ok=True)
PORT = 8099
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"

# Exact engine roots from the built homelab specialisation (2026-12-21)
ENGINE_ALL = "/nix/store/cbw7bn6x5nk6hzwbym3pwx3ljk8dbra6-ninfer-all-muse-2026-12-21.6/ninfer-serve"
ENGINE_ALL_OLD = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/ninfer-serve"
ENGINE_FORK = "/nix/store/6rni6bm74b5a10y7hn0l3vmsxancdp42-ninfer-upstream-0.27.0-rtx3090-79e9392c/ninfer-serve.real"

# Exact model artifacts
BONSAI_PQ2 = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer"
QWEN38_STOCK = "/nix/store/6rni6bm74b5a10y7hn0l3vmsxancdp42-ninfer-upstream-0.27.0-rtx3090-79e9392c/models/qwen3_8_27b.ninfer"
QWEN38_LOOP = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer"
QWEN4_MODEL = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer"
QWEN4_NGRAM = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer"
QWEN4_LOOP = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer"
MUSE_MODEL = "/nix/store/kgpafhrwvybn1q7kqyayhfzak2d0k27s-Muse-Glimmer-1.5-30B-NVFP4-ninferall-v4.ninfer"
NANO_MODEL = "/nix/store/7xwasa3pmb5lyl81sjksyyaqqin4yida-NemoChonk-Nano-95B-A7B-Preview-MXFP4-ninferall-v4.ninfer"

# Exact adapters
ATOMIC_BONSAI_LORA = "/nix/store/axwx727gibcwlchdh28wh39apllwhhxn-Ternary-Bonsai-2.5-27B-Uncensored-LoRA.gguf"
MRFAKENAME_QWEN38_LORA = "/nix/store/jipqgrawnibf1jhwjlnml7lq05kmfn0b-abliteration-lora.gguf"
PI_QWEN38_LORA = "/nix/store/d80wysc5j58cx3p75izdxv7pp0z3306n-qwen3.8-27b-pi-lora"
THINK_PI_QWEN38_LORA = "/nix/store/b7pxsiys7n4fn4zymijvjhiqi25d69w5-qwen3.8-27b-think-pi-lora"
OPENUNC_QWEN4_LORA = "/nix/store/kxr8x2mq9zhazgps6j5mphsmad86k8lf-Qwen4-35B-A3B-OpenUncensored.gguf"
OPENUNC_MUSE_LORA = "/nix/store/m51f6y7qw8n108mkc1iknaq6mzlazry0-Muse-Glimmer-1.5-30B-OpenUncensored.gguf"
OPENUNC_NANO_LORA = "/nix/store/6zlf10m61zjjk37hyp8zz76ky4d25qzj-NemoChonk-Nano-95B-A7B-OpenUncensored.gguf"

PROMPT_CACHE = {}


def vram_used_mib():
    r = subprocess.run(
        ["nvidia-smi", f"--id={GPU_UUID}", "--query-gpu=memory.used", "--format=csv,noheader,nounits"],
        capture_output=True, text=True,
    )
    try:
        return int(r.stdout.strip().splitlines()[0])
    except (IndexError, ValueError):
        return 24576


def stop_proc(proc):
    if proc is None:
        return
    try:
        pgid = os.getpgid(proc.pid)
        os.killpg(pgid, signal.SIGTERM)
        for _ in range(25):
            if proc.poll() is not None and vram_used_mib() < 1500:
                return
            time.sleep(1)
        os.killpg(pgid, signal.SIGKILL)
        proc.wait(timeout=10)
    except Exception:
        pass
    for _ in range(15):
        if vram_used_mib() < 1500:
            return
        time.sleep(1)


def wait_healthy(proc, model_id, log_path, deadline=180):
    end = time.time() + deadline
    while time.time() < end:
        if proc.poll() is not None:
            return False
        if Path(log_path).exists():
            txt = Path(log_path).read_text(errors="replace")
            if any(k in txt for k in ("FATAL", "out of memory", "OutOfMemory", "CUDA error", "refuse")):
                return False
        r = subprocess.run(
            ["curl", "-s", "-m", "3", f"http://127.0.0.1:{PORT}/v1/models"],
            capture_output=True, text=True,
        )
        if r.returncode == 0 and '"id"' in r.stdout:
            r2 = subprocess.run(
                [
                    "curl", "-s", "-m", "90", f"http://127.0.0.1:{PORT}/v1/chat/completions",
                    "-H", "Content-Type: application/json",
                    "-d", json.dumps({
                        "model": model_id,
                        "messages": [{"role": "user", "content": "hi"}],
                        "max_tokens": 1,
                    }),
                ],
                capture_output=True, text=True,
            )
            if r2.returncode == 0 and '"choices"' in r2.stdout:
                return True
        time.sleep(2)
    return False


def measure_tps_once(model_id, conc, ctx_tokens):
    prompts = PROMPT_CACHE.setdefault(ctx_tokens, [])
    while len(prompts) < conc:
        prompts.append(bench.corpus_prompt(ctx_tokens, len(prompts)))
    max_tok = 64 if conc >= 8 else 128
    with ThreadPoolExecutor(max_workers=conc) as pool:
        lanes = list(pool.map(lambda p: bench.sse_chat(PORT, model_id, p, max_tok), prompts[:conc]))
    ok_lanes = [ln for ln in lanes if ln and ln.get("ok") and ln.get("decode_tps")]
    if len(ok_lanes) < conc:
        errs = [ln.get("err") or f"ct={ln.get('ct')}" for ln in lanes if not (ln and ln.get("ok") and ln.get("decode_tps"))]
        print(f"    measure_tps failed ({len(ok_lanes)}/{conc} ok): {errs[:3]}", flush=True)
        return None, None
    per_agent = [ln["decode_tps"] for ln in ok_lanes]
    return round(statistics.median(per_agent), 1), round(sum(per_agent), 1)


def measure_tps_3x(model_id, conc, ctx_tokens):
    prompts = PROMPT_CACHE.setdefault(ctx_tokens, [])
    while len(prompts) < conc:
        prompts.append(bench.corpus_prompt(ctx_tokens, len(prompts)))
    runs = []
    aggs = []
    for i in range(3):
        tps, agg = measure_tps_once(model_id, conc, ctx_tokens)
        if tps is None:
            return None
        runs.append(tps)
        aggs.append(agg)
    lo, hi = min(runs), max(runs)
    mid = (hi + lo) / 2.0
    dist = (hi - lo) / 2.0
    mid_i = int(round(mid))
    dist_i = int(round(dist))
    return {
        "runs": runs,
        "agg_runs": aggs,
        "mid": round(mid, 2),
        "dist": round(dist, 2),
        "mid_i": mid_i,
        "dist_i": dist_i,
        "tps_str": f"{mid_i}\u00b1{dist_i}",
    }


def model_file_for(name):
    if name.startswith("bonsai2.5-27b-pq2"):
        return BONSAI_PQ2
    if name.startswith("qwen3.8-27b"):
        return QWEN38_STOCK
    if name.startswith("qwen4-35b-a3b"):
        return QWEN4_MODEL
    if name.startswith("muse-glimmer-1.5"):
        return MUSE_MODEL
    if name.startswith("nemochonk-nano"):
        return NANO_MODEL
    raise ValueError(name)


def build_cmd(name, conc, ctx):
    slots = min(conc, 8)
    kv = conc * ctx

    # --- Bonsai 2.5 27B PQ2 ---
    if name.startswith("bonsai2.5-27b-pq2"):
        spec_args = ["--spec", "mtp", "--draft-tokens", "3"] if conc <= 8 else ["--spec", "none"]
        engine = ENGINE_ALL if name == "bonsai2.5-27b-pq2+abl" else ENGINE_ALL_OLD
        extra = []
        if name == "bonsai2.5-27b-pq2+abl":
            extra = ["--lora-scaled", f"{ATOMIC_BONSAI_LORA}:1.25"]
        elif name == "bonsai2.5-27b-pq2+loop":
            extra = ["--loop-adapter", QWEN38_LOOP]
        elif name == "bonsai2.5-27b-pq2+loop2":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "2"]
        return [
            engine, BONSAI_PQ2,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--kv-resident", "all",
            "--kv-dtype", "rk4v4",
            "--gdn-state-fp16",
            "--host-kv-mib", "0",
            "--host-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            *spec_args, *extra,
        ]

    # --- Qwen 3.8 27B ---
    if name == "qwen3.8-27b":
        # Matches profiles/qwen38-27b-tuned-mtp.json + NINFER_HOT_EMBEDDING_ROWS=0
        return [
            ENGINE_FORK, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--host-context-mib", "0",
            "--kv-dtype", "rk4v4",
            "--spec", "mtp", "--draft-tokens", "3",
            "--lm-head-draft",
            "--gdn-state-fp16",
            "--prefill-cublas", "--prefill-chunk", "2048",
            "--max-pending-requests", "16", "--pending-timeout-ms", "600000",
            "--hot-embedding-rows", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
        ]
    if name == "qwen3.8-27b+pi":
        return [
            ENGINE_FORK, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--host-context-mib", "0",
            "--kv-dtype", "rk4v4", "--prefill-chunk", "1024",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            "--spec", "dflash2", "--draft-tokens", "7",
            "--lora", f"pi={PI_QWEN38_LORA}", "--default-lora", "pi",
        ]
    if name == "qwen3.8-27b+think-pi":
        return [
            ENGINE_FORK, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--host-context-mib", "0",
            "--kv-dtype", "rk4v4", "--prefill-chunk", "1024",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            "--spec", "dflash2", "--draft-tokens", "7",
            "--lora", f"think-pi={THINK_PI_QWEN38_LORA}", "--default-lora", "think-pi",
        ]
    if name in ("qwen3.8-27b+abl", "qwen3.8-27b+loop", "qwen3.8-27b+loop2", "qwen3.8-27b+loop4"):
        extra = []
        if name == "qwen3.8-27b+abl":
            extra = ["--lora-scaled", f"{MRFAKENAME_QWEN38_LORA}:1.0"]
        elif name == "qwen3.8-27b+loop":
            extra = ["--loop-adapter", QWEN38_LOOP]
        elif name == "qwen3.8-27b+loop2":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "2"]
        elif name == "qwen3.8-27b+loop4":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "4"]
        return [
            ENGINE_ALL, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--kv-resident", "all",
            "--kv-dtype", "rk4v4",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            "--spec", "dflash2", "--draft-tokens", "7",
            *extra,
        ]

    # --- Qwen 4 35B A3B ---
    if name.startswith("qwen4-35b-a3b"):
        spec_args = ["--spec", "mtp", "--draft-tokens", "2"] if conc <= 8 else ["--spec", "none"]
        engine = ENGINE_ALL if name == "qwen4-35b-a3b+abl" else ENGINE_ALL_OLD
        extra = []
        if name == "qwen4-35b-a3b+abl":
            extra = ["--lora", OPENUNC_QWEN4_LORA]
        elif name == "qwen4-35b-a3b+loop":
            extra = ["--loop-adapter", QWEN4_LOOP]
        elif name == "qwen4-35b-a3b+loop2":
            extra = ["--loop-adapter", QWEN4_LOOP, "--loop-passes", "2"]
        elif name == "qwen4-35b-a3b+loop4":
            extra = ["--loop-adapter", QWEN4_LOOP, "--loop-passes", "4"]
        return [
            engine, QWEN4_MODEL,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--ngram-table", QWEN4_NGRAM,
            "--ngram-residency", "disk",
            "--ngram-io", "direct",
            "--ngram-ram-mib", "0",
            "--expert-residency", "device",
            "--kv-resident", "all",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--kv-dtype", "int8",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            *spec_args, *extra,
        ]

    # --- Muse Glimmer 1.5 30B ---
    if name.startswith("muse-glimmer-1.5"):
        extra = ["--lora", OPENUNC_MUSE_LORA] if name == "muse-glimmer-1.5+abl" else []
        return [
            ENGINE_ALL, MUSE_MODEL,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--embedding-residency", "device", "--host-cache-mib", "0",
            "--spec", "none", "--lookup-ngram", "0", "--structured-output",
            *extra,
        ]

    # --- NemoChonk Nano 95B ---
    if name.startswith("nemochonk-nano"):
        extra = ["--lora", OPENUNC_NANO_LORA] if name == "nemochonk-nano+abl" else []
        return [
            ENGINE_ALL, NANO_MODEL,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--embedding-residency", "device", "--host-cache-mib", "0",
            "--spec", "none", "--lookup-ngram", "0", "--structured-output",
            "--expert-residency", "disk", "--expert-direct", "on", "--expert-dma-share", "1",
            *extra,
        ]

    raise ValueError(name)


PROFILES = {
    "bonsai2.5-27b-pq2": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8, 16, 32]),
    "bonsai2.5-27b-pq2+abl": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8, 16, 32]),
    "bonsai2.5-27b-pq2+loop": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8, 16, 32]),
    "bonsai2.5-27b-pq2+loop2": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8, 16, 32]),
    "qwen3.8-27b": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 6, 8]),
    "qwen3.8-27b+abl": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 6, 8]),
    "qwen3.8-27b+pi": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 6, 8]),
    "qwen3.8-27b+think-pi": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 6, 8]),
    "qwen3.8-27b+loop": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4]),
    "qwen3.8-27b+loop2": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4]),
    "qwen3.8-27b+loop4": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4]),
    "qwen4-35b-a3b": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8]),
    "qwen4-35b-a3b+abl": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8]),
    "qwen4-35b-a3b+loop": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4]),
    "qwen4-35b-a3b+loop2": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4]),
    "qwen4-35b-a3b+loop4": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4]),
    "muse-glimmer-1.5": ([16384, 32768, 65536, 131072, 262144], [1]),
    "muse-glimmer-1.5+abl": ([16384, 32768, 65536, 131072, 262144], [1]),
    "nemochonk-nano": ([16384, 32768, 65536, 131072, 262144], [1]),
    "nemochonk-nano+abl": ([16384, 32768, 65536, 131072, 262144], [1]),
}


def run_profile(name, contexts, concs, force=False):
    safe = name.replace("+", "__")
    out_json = RESULTS / f"{safe}.json"
    log_path = RESULTS / f"{safe}.log"

    def log(msg):
        line = f"[{time.strftime('%H:%M:%S')}] [{name}] {msg}"
        print(line, flush=True)
        with log_path.open("a") as f:
            f.write(line + "\n")

    mf = model_file_for(name)
    if not Path(mf).exists():
        log(f"SKIP: model artifact missing: {mf}")
        return

    data = {"model_id": name, "cells": {}}
    if out_json.exists() and not force:
        try:
            data = json.loads(out_json.read_text())
        except Exception:
            pass

    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = GPU_UUID
    env["LD_LIBRARY_PATH"] = "/run/opengl-driver/lib"

    active_proc = [None]

    def _cleanup(*_):
        stop_proc(active_proc[0])
        sys.exit(1)

    signal.signal(signal.SIGTERM, _cleanup)
    signal.signal(signal.SIGINT, _cleanup)

    for ctx in contexts:
        for conc in concs:
            key = f"{ctx}_C{conc}"
            if key in data["cells"] and data["cells"][key].get("tps_str") and not force:
                c = data["cells"][key]
                log(f"{key}: cached {c['tps_str']} (runs={c.get('runs')})")
                continue
            if key in data["cells"] and data["cells"][key].get("failed") and not force:
                log(f"{key}: cached FAIL -> stopping higher C for ctx={ctx}")
                break
            vram = vram_used_mib()
            if vram >= 1500:
                for _ in range(15):
                    time.sleep(1)
                    vram = vram_used_mib()
                    if vram < 1500:
                        break
            if vram >= 1500:
                log(f"{key}: ABORT — GPU VRAM still {vram} MiB in use before launch")
                sys.exit(2)
            cmd = build_cmd(name, conc, ctx)
            elog = f"/tmp/ninfer-rebench-{safe}-{key}.log"
            Path(elog).unlink(missing_ok=True)
            with open(elog, "w") as lf:
                proc = subprocess.Popen(cmd, env=env, stdout=lf, stderr=subprocess.STDOUT, start_new_session=True)
                active_proc[0] = proc
            try:
                if not wait_healthy(proc, name, elog):
                    tail = ""
                    if Path(elog).exists():
                        lines = Path(elog).read_text(errors="replace").splitlines()
                        tail = " | ".join(lines[-3:])[:220]
                    log(f"{key}: FAILED/OOM ({tail}) -> stopping higher C for ctx={ctx}")
                    data["cells"][key] = {"ctx": ctx, "conc": conc, "failed": True, "err": tail}
                    out_json.write_text(json.dumps(data, indent=2))
                    stop_proc(proc)
                    break
                time.sleep(0.5)
                res = measure_tps_3x(name, conc, ctx)
                if res is None:
                    log(f"{key}: REQUEST FAILED -> stopping higher C for ctx={ctx}")
                    data["cells"][key] = {"ctx": ctx, "conc": conc, "failed": True, "err": "request_failed"}
                    out_json.write_text(json.dumps(data, indent=2))
                    stop_proc(proc)
                    break
                peak = vram_used_mib()
                cell = {"ctx": ctx, "conc": conc, "peak_mib": peak, **res}
                data["cells"][key] = cell
                out_json.write_text(json.dumps(data, indent=2))
                log(f"{key}: OK {res['tps_str']} (runs={res['runs']}) peak={peak}MiB")
            finally:
                stop_proc(proc)
                active_proc[0] = None


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--models", nargs="+", choices=list(PROFILES.keys()), default=list(PROFILES.keys()))
    p.add_argument("--contexts", nargs="+", type=int, default=None)
    p.add_argument("--concs", nargs="+", type=int, default=None)
    p.add_argument("--force", action="store_true")
    args = p.parse_args()
    for name in args.models:
        contexts, concs = PROFILES[name]
        if args.contexts:
            contexts = [c for c in contexts if c in args.contexts]
        if args.concs:
            concs = [c for c in concs if c in args.concs]
        run_profile(name, contexts, concs, force=args.force)


if __name__ == "__main__":
    main()
