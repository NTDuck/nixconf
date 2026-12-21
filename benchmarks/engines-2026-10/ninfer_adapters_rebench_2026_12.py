#!/usr/bin/env python3
"""Re-benchmark the 4 new NInfer adapter profiles (Dec 2026):
- bonsai2.5-27b-pq2-abl (ninfer-all-muse + AtomicChat LoRA :1.25)
- qwen3.8-27b-abl       (ninfer-all-muse + mrfakename Rank-1 LoRA :1.0, dflash2)
- qwen3.8-27b-pi        (ninfer-3090     + Harness Hub Pi PEFT, dflash2)
- qwen3.8-27b-loop      (ninfer-all-muse + WaveCut Loop adapter, dflash2)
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

RESULTS = ROOT / "results" / "rebench-2026-12"
RESULTS.mkdir(parents=True, exist_ok=True)
PORT = 8099
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"

NINFER_MUSE = "/nix/store/62whl979mcscpcpjlh0234mg1p5m04sv-ninfer-all-muse-2026-12-20.4/ninfer-serve"
NINFER_3090 = "/nix/store/d5g272kgqag0jh1dws210rr38ps4lr58-ninfer-upstream-0.27.0-rtx3090-79e9392c/ninfer-serve.real"

BONSAI_PQ2 = "/nix/store/bbfx2pcrrp80mvbb3d5y3rdm1pvczfl8-Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer"
QWEN38_STOCK = "/nix/store/pr9wq9bhaifr9x4gfa4scsirxqfa11f7-qwen3_8_27b.ninfer"
QWEN38_LOOP = "/nix/store/pkxfy0n32dzgdikp42ia3lm11ad0jg3c-Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer"

ATOMIC_LORA = "/tmp/ninfer-adapters/atomic/Ternary-Bonsai-2.5-27B-Uncensored-LoRA.gguf"
MRFAKENAME_LORA = "/tmp/ninfer-adapters/mrfakename/abliteration-lora.gguf"
PI_LORA_DIR = "/tmp/ninfer-adapters/pi"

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


def wait_healthy(proc, model_id, log_path, deadline=150):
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
                    "curl", "-s", "-m", "60", f"http://127.0.0.1:{PORT}/v1/chat/completions",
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


def measure_tps(model_id, conc, ctx_tokens):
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


def build_cmd(name, conc, ctx):
    slots = min(conc, 8)
    kv = conc * ctx
    if name == "bonsai2.5-27b-pq2-abl":
        spec_args = ["--spec", "mtp", "--draft-tokens", "3"] if conc <= 8 else ["--spec", "none"]
        return [
            NINFER_MUSE, BONSAI_PQ2,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--kv-resident", "all",
            "--kv-dtype", "rk4v4", "--gdn-state-fp16",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            *spec_args,
            "--lora-scaled", f"{ATOMIC_LORA}:1.25",
        ]
    if name == "qwen3.8-27b-abl":
        return [
            NINFER_MUSE, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--kv-resident", "all",
            "--kv-dtype", "rk4v4",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            "--spec", "dflash2", "--draft-tokens", "7",
            "--lora-scaled", f"{MRFAKENAME_LORA}:1.0",
        ]
    if name == "qwen3.8-27b-pi":
        return [
            NINFER_3090, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--host-context-mib", "0",
            "--kv-dtype", "rk4v4", "--prefill-chunk", "1024",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            "--spec", "dflash2", "--draft-tokens", "7",
            "--lora", f"pi={PI_LORA_DIR}", "--default-lora", "pi",
        ]
    if name == "qwen3.8-27b-loop":
        return [
            NINFER_MUSE, QWEN38_STOCK,
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", name,
            "--kv-resident", "all",
            "--kv-dtype", "rk4v4",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv), "--device-state-slots", str(slots),
            "--spec", "dflash2", "--draft-tokens", "7",
            "--loop-adapter", QWEN38_LOOP,
        ]
    raise ValueError(name)


def run_profile(name, contexts, concs):
    out_json = RESULTS / f"adapters-{name}.json"
    log_path = RESULTS / f"adapters-{name}.log"

    def log(msg):
        line = f"[{time.strftime('%H:%M:%S')}] [{name}] {msg}"
        print(line, flush=True)
        with log_path.open("a") as f:
            f.write(line + "\n")

    data = {"model_id": name, "cells": {}}
    if out_json.exists():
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
            if key in data["cells"] and data["cells"][key].get("tps") is not None:
                log(f"{key}: cached tps={data['cells'][key]['tps']}")
                continue
            cmd = build_cmd(name, conc, ctx)
            elog = f"/tmp/ninfer-bench-{name}-{key}.log"
            Path(elog).unlink(missing_ok=True)
            with open(elog, "w") as lf:
                proc = subprocess.Popen(cmd, env=env, stdout=lf, stderr=subprocess.STDOUT, start_new_session=True)
                active_proc[0] = proc
            try:
                if not wait_healthy(proc, name, elog):
                    tail = ""
                    if Path(elog).exists():
                        lines = Path(elog).read_text(errors="replace").splitlines()
                        tail = " | ".join(lines[-2:])[:180]
                    log(f"{key}: FAILED/OOM ({tail}) -> stopping higher C for ctx={ctx}")
                    stop_proc(proc)
                    break
                time.sleep(0.5)
                tps, agg = measure_tps(name, conc, ctx)
                if tps is None:
                    log(f"{key}: REQUEST FAILED -> stopping higher C for ctx={ctx}")
                    stop_proc(proc)
                    break
                peak = vram_used_mib()
                cell = {"ctx": ctx, "conc": conc, "tps": tps, "agg_tps": agg, "peak_mib": peak}
                data["cells"][key] = cell
                out_json.write_text(json.dumps(data, indent=2))
                log(f"{key}: OK tps={tps} agg={agg} peak={peak}MiB")
            finally:
                stop_proc(proc)


PROFILES = {
    "bonsai2.5-27b-pq2-abl": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 8, 16, 32]),
    "qwen3.8-27b-abl": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 6, 8]),
    "qwen3.8-27b-pi": ([16384, 32768, 65536, 131072, 262144], [1, 2, 4, 6, 8]),
    "qwen3.8-27b-loop": ([16384, 32768, 65536, 131072], [1, 2, 4]),
}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--models", nargs="+", choices=list(PROFILES.keys()), default=list(PROFILES.keys()))
    args = p.parse_args()
    for name in args.models:
        contexts, concs = PROFILES[name]
        run_profile(name, contexts, concs)


if __name__ == "__main__":
    main()
