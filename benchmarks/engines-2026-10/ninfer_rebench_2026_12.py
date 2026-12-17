#!/usr/bin/env python3
"""Unified NInfer re-benchmark runner (Dec 2026):
- Bonsai 2 / 2.5 on wavecut/ninfer-all (concurrency 1..64, VRAM + SSD only)
- Qwen3.8-27B (incl. QAD) on ashalliants/ninfer-3090 (concurrency 1..8, VRAM only)
- Qwen4-35B-A3B on wavecut/ninfer-all (concurrency 1..64, VRAM + SSD n-gram only)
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
PORT = 8092
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"

ALL_ENGINE = "/tmp/ninfer-all-2026-12-16.6/ninfer-serve"
FORK_PKG = "/tmp/ninfer-3090-pkg"
BONSAI_DIR = "/tmp/bench-models/bonsai"
QWEN38_DIR = "/tmp/bench-models/qwen38"
QWEN4_DIR = "/tmp/bench-models/qwen4"

BONSAI_ADAPTER = f"{BONSAI_DIR}/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer"
QWEN4_NGRAM = "/nix/store/6k43043w3g9r5p64p2i148c32q0p2q9p-Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer"
QWEN4_ADAPTER = "/nix/store/4g05w4m86m5q0h3k1z9r4x2l2823v3b6-Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer"

PROMPT_CACHE = {}


def resolve_store_glob(pattern):
    matches = sorted(Path("/nix/store").glob(pattern))
    return str(matches[0]) if matches else None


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
        for _ in range(30):
            if proc.poll() is not None and vram_used_mib() < 1500:
                return
            time.sleep(1)
        os.killpg(pgid, signal.SIGKILL)
        proc.wait(timeout=10)
    except ProcessLookupError:
        pass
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
        if r.returncode == 0 and r.stdout.strip():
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
        time.sleep(3)
    return False


def measure_tps(model_id, conc, ctx_tokens):
    prompts = PROMPT_CACHE.setdefault(ctx_tokens, [])
    while len(prompts) < conc:
        prompts.append(bench.corpus_prompt(ctx_tokens, len(prompts)))
    with ThreadPoolExecutor(max_workers=conc) as pool:
        lanes = list(pool.map(lambda p: bench.sse_chat(PORT, model_id, p, 64 if conc >= 8 else 128), prompts[:conc]))
    ok_lanes = [ln for ln in lanes if ln and ln.get("ok") and ln.get("decode_tps")]
    if len(ok_lanes) < conc:
        errs = [ln.get("err") or f"ct={ln.get('ct')}" for ln in lanes if not (ln and ln.get("ok") and ln.get("decode_tps"))]
        print(f"    measure_tps failed ({len(ok_lanes)}/{conc} ok): {errs[:3]}", flush=True)
        return None, None
    per_agent = [ln["decode_tps"] for ln in ok_lanes]
    agg = sum(per_agent)
    return round(statistics.median(per_agent), 1), round(agg, 1)


def build_cmd(cfg, conc, ctx):
    family = cfg["family"]
    model_id = cfg["model_id"]
    if family == "bonsai-all":
        spec = cfg.get("spec", "mtp") if conc <= 8 else "none"
        draft = cfg.get("draft_tokens", 3)
        spec_args = ["--spec", spec, "--draft-tokens", str(draft)] if spec != "none" else ["--spec", "none"]
        adapter_args = ["--loop-adapter", cfg["adapter"]] if cfg.get("adapter") else []
        return [
            ALL_ENGINE, cfg["model"],
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", model_id,
            "--kv-dtype", cfg.get("kv_dtype", "rk4v4"),
            "--gdn-state-fp16",
            "--host-kv-mib", "0",
            "--host-state-slots", "0",
            "--max-concurrency", str(conc),
            "--max-context", str(ctx),
            "--kv-capacity", str(conc * ctx),
            "--device-state-slots", str(min(conc, 8)),
            *spec_args,
            *adapter_args,
        ]
    elif family == "qwen4-all":
        spec = "mtp" if conc <= 8 else "none"
        spec_args = ["--spec", "mtp", "--draft-tokens", "2"] if spec != "none" else ["--spec", "none"]
        adapter_args = ["--loop-adapter", cfg["adapter"]] if cfg.get("adapter") else []
        ngram = cfg["ngram"]
        return [
            ALL_ENGINE, cfg["model"],
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", model_id,
            "--ngram-table", ngram,
            "--ngram-residency", "disk",
            "--ngram-io", "direct",
            "--ngram-ram-mib", "0",
            "--expert-residency", "device",
            "--kv-resident", "all",
            "--host-kv-mib", "0",
            "--host-state-slots", "0",
            "--kv-dtype", "int8",
            "--max-concurrency", str(conc),
            "--max-context", str(ctx),
            "--kv-capacity", str(conc * ctx),
            "--device-state-slots", str(min(conc, 8)),
            *spec_args,
            *adapter_args,
        ]
    elif family == "qwen38-3090":
        # Run ninfer-serve directly or via profile flags; clamp --host-context-mib 0
        extra = cfg.get("extra_args", [])
        return [
            f"{FORK_PKG}/bin/ninfer-serve", cfg["model"],
            "--host", "127.0.0.1", "--port", str(PORT),
            "--model-id", model_id,
            "--host-context-mib", "0",
            "--max-concurrency", str(conc),
            "--max-context", str(ctx),
            "--kv-capacity", str(conc * ctx),
            "--device-state-slots", str(conc),
            *extra,
        ]
    raise ValueError(f"Unknown family: {family}")


def run_model(name, cfg, contexts, concs, reps_low=1, reps_high=1):
    out_json = RESULTS / f"{name}.json"
    log_path = RESULTS / f"{name}.log"

    def log(msg):
        line = f"[{time.strftime('%H:%M:%S')}] [{name}] {msg}"
        print(line, flush=True)
        with log_path.open("a") as f:
            f.write(line + "\n")

    data = {"model_id": cfg["model_id"], "family": cfg["family"], "cells": {}}
    if out_json.exists():
        try:
            data = json.loads(out_json.read_text())
        except Exception:
            pass

    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = GPU_UUID
    env["LD_LIBRARY_PATH"] = "/run/opengl-driver/lib"

    subprocess.run(["pkill", "-9", "-f", f"ninfer-serve.*--port {PORT}"], capture_output=True)
    time.sleep(1)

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
            cmd = build_cmd(cfg, conc, ctx)
            elog = f"/tmp/ninfer-bench-{name}-{key}.log"
            Path(elog).unlink(missing_ok=True)
            with open(elog, "w") as lf:
                proc = subprocess.Popen(
                    cmd, env=env, stdout=lf, stderr=subprocess.STDOUT,
                    start_new_session=True,
                )
                active_proc[0] = proc
            try:
                if not wait_healthy(proc, cfg["model_id"], elog):
                    log(f"{key}: FAILED/OOM (stopping higher C for ctx={ctx})")
                    stop_proc(proc)
                    break
                time.sleep(1)
                reps = reps_high if conc >= 16 else reps_low
                vals, aggs = [], []
                failed = False
                for _ in range(reps):
                    tps, agg = measure_tps(cfg["model_id"], conc, ctx)
                    if tps is None:
                        failed = True
                        break
                    vals.append(tps)
                    aggs.append(agg)
                    time.sleep(1)
                if failed:
                    log(f"{key}: REQUEST FAILED (stopping higher C for ctx={ctx})")
                    stop_proc(proc)
                    break
                peak = vram_used_mib()
                cell = {
                    "ctx": ctx,
                    "conc": conc,
                    "tps": round(statistics.median(vals), 1),
                    "agg_tps": round(statistics.median(aggs), 1),
                    "peak_mib": peak,
                }
                data["cells"][key] = cell
                out_json.write_text(json.dumps(data, indent=2))
                log(f"{key}: OK tps={cell['tps']} agg={cell['agg_tps']} peak={peak}MiB")
            finally:
                stop_proc(proc)


def get_registry():
    q4_ngram = resolve_store_glob("*Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer")
    q4_adapter = resolve_store_glob("*Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer")
    q4_iq3xxs = resolve_store_glob("*Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer")
    bonsai2_heretic = resolve_store_glob("*Ternary-Bonsai-2-27B-Heretic-ninfer.ninfer")
    qwen38_stock = resolve_store_glob("*qwen3_8_27b.ninfer")
    qwen38_turbo = resolve_store_glob("*qwen38_turbo_sm86-v3.ninfer")
    qwen38_abl = "/nix/store/bl01zwxxdscz232ihpbcqgsxn0rzsknh-huihui_abl_qwen3_8_27b.ninfer"
    qwen38_coder = "/nix/store/s9nxfh94rgzv0axmk7yzmz740gz0d3xb-coder390_qwen3_8_27b.ninfer"

    return {
        # Bonsai 2 / 2.5 (ninfer-all)
        "bonsai2-27b": {
            "family": "bonsai-all",
            "model_id": "bonsai2-27b",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2-27B-ninfer-v3.ninfer",
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2-27b-looped": {
            "family": "bonsai-all",
            "model_id": "bonsai2-27b-looped",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2-27B-ninfer-v3.ninfer",
            "adapter": BONSAI_ADAPTER,
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2-27b-abliterated": {
            "family": "bonsai-all",
            "model_id": "bonsai2-27b-abliterated",
            "model": bonsai2_heretic,
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2.5-27b": {
            "family": "bonsai-all",
            "model_id": "bonsai2.5-27b",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2.5-27B-PTQ1_0-ninfer-v3.ninfer",
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2.5-27b-looped": {
            "family": "bonsai-all",
            "model_id": "bonsai2.5-27b-looped",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2.5-27B-PTQ1_0-ninfer-v3.ninfer",
            "adapter": BONSAI_ADAPTER,
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2.5-27b-pq2": {
            "family": "bonsai-all",
            "model_id": "bonsai2.5-27b-pq2",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer",
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2.5-27b-pq2-looped": {
            "family": "bonsai-all",
            "model_id": "bonsai2.5-27b-pq2-looped",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer",
            "adapter": BONSAI_ADAPTER,
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        "bonsai2.5-27b-pq2-abliterated": {
            "family": "bonsai-all",
            "model_id": "bonsai2.5-27b-pq2-abliterated",
            "model": f"{BONSAI_DIR}/Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PQ2_0-ninfer-v3.ninfer",
            "spec": "mtp", "draft_tokens": 3, "kv_dtype": "rk4v4",
        },
        # Qwen3.8-27B (ninfer-3090)
        "qwen3.8-27b": {
            "family": "qwen38-3090",
            "model_id": "qwen3.8-27b",
            "model": qwen38_stock,
            "extra_args": ["--spec", "mtp", "--draft-tokens", "3", "--kv-dtype", "rk4v4", "--prefill-chunk", "1024"],
        },
        "qwen3.8-27b-abliterated": {
            "family": "qwen38-3090",
            "model_id": "qwen3.8-27b-abliterated",
            "model": qwen38_abl,
            "extra_args": ["--spec", "mtp", "--draft-tokens", "3", "--kv-dtype", "rk4v4", "--prefill-chunk", "1024"],
        },
        "qwen3.8-27b-coder390": {
            "family": "qwen38-3090",
            "model_id": "qwen3.8-27b-coder390",
            "model": qwen38_coder,
            "extra_args": ["--spec", "dflash2", "--draft-tokens", "7", "--kv-dtype", "rk4v4", "--prefill-chunk", "1024"],
        },
        "qwen3.8-27b-turbo": {
            "family": "qwen38-3090",
            "model_id": "qwen3.8-27b-turbo",
            "model": qwen38_turbo,
            "extra_args": ["--spec", "mtp", "--draft-tokens", "3", "--kv-dtype", "rk4v4", "--prefill-chunk", "1024"],
        },
        "qwen3.8-27b-qad": {
            "family": "qwen38-3090",
            "model_id": "qwen3.8-27b-qad",
            "model": f"{QWEN38_DIR}/qwen3_8_27b_nvfp4_qad.ninfer",
            "extra_args": ["--spec", "mtp", "--draft-tokens", "3", "--kv-dtype", "rk4v4", "--prefill-chunk", "1024"],
        },
        # Qwen4-35B-A3B (ninfer-all)
        "qwen4-35b-a3b-gsq-q3k": {
            "family": "qwen4-all",
            "model_id": "qwen4-35b-a3b-gsq-q3k",
            "model": f"{QWEN4_DIR}/Qwen4-35B-A3B-GSQ-RCO-Q3_K-ninfer-v3.ninfer",
            "ngram": q4_ngram,
        },
        "qwen4-35b-a3b-gsq-q3k-looped": {
            "family": "qwen4-all",
            "model_id": "qwen4-35b-a3b-gsq-q3k-looped",
            "model": f"{QWEN4_DIR}/Qwen4-35B-A3B-GSQ-RCO-Q3_K-ninfer-v3.ninfer",
            "ngram": q4_ngram,
            "adapter": q4_adapter,
        },
        "qwen4-35b-a3b-ud-iq4xs": {
            "family": "qwen4-all",
            "model_id": "qwen4-35b-a3b-ud-iq4xs",
            "model": f"{QWEN4_DIR}/Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer",
            "ngram": q4_ngram,
        },
        "qwen4-35b-a3b-ud-iq4xs-looped": {
            "family": "qwen4-all",
            "model_id": "qwen4-35b-a3b-ud-iq4xs-looped",
            "model": f"{QWEN4_DIR}/Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer",
            "ngram": q4_ngram,
            "adapter": q4_adapter,
        },
        "qwen4-35b-a3b-iq3xxs-uncensored": {
            "family": "qwen4-all",
            "model_id": "qwen4-35b-a3b-iq3xxs-uncensored",
            "model": q4_iq3xxs,
            "ngram": q4_ngram,
        },
        "qwen4-35b-a3b-iq3xxs-uncensored-looped": {
            "family": "qwen4-all",
            "model_id": "qwen4-35b-a3b-iq3xxs-uncensored-looped",
            "model": q4_iq3xxs,
            "ngram": q4_ngram,
            "adapter": q4_adapter,
        },
    }


def main():
    reg = get_registry()
    p = argparse.ArgumentParser()
    p.add_argument("--models", nargs="+", choices=list(reg.keys()), required=True)
    args = p.parse_args()
    contexts = [16384, 32768, 65536, 131072, 262144]
    for m in args.models:
        cfg = reg[m]
        concs = [1, 2, 4, 6, 8] if cfg["family"] == "qwen38-3090" else [1, 2, 4, 8, 16, 32, 64]
        run_model(m, cfg, contexts, concs)


if __name__ == "__main__":
    main()
