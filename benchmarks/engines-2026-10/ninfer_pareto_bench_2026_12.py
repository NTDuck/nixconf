#!/usr/bin/env python3
"""Live 3x Pareto-frontier benchmark runner for optimized NInfer presets.

Verifies:
- No silent host spill ('pinned host memory') or shared-pool fallback ('do not fit')
- Distinct salted prompts per concurrent lane (bench.corpus_prompt)
- 3 reps -> mid±dist for both per-agent decode tok/s and aggregate decode tok/s
- Records peak VRAM, mean TTFT, and full reproducible launch command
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

RESULTS = ROOT / "results" / "rebench-opt-2026-12"
RESULTS.mkdir(parents=True, exist_ok=True)
PORT = 8099
GPU_3090 = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
GPU_3060 = "GPU-a81782bc-e6d4-e015-445a-d413a0e94529"

ENGINE_ALL = "/nix/store/cbw7bn6x5nk6hzwbym3pwx3ljk8dbra6-ninfer-all-muse-2026-12-21.6/ninfer-serve"
ENGINE_FORK = "/nix/store/6rni6bm74b5a10y7hn0l3vmsxancdp42-ninfer-upstream-0.27.0-rtx3090-79e9392c/ninfer-serve.real"

BONSAI_PQ2 = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer"
QWEN38_STOCK = "/nix/store/6rni6bm74b5a10y7hn0l3vmsxancdp42-ninfer-upstream-0.27.0-rtx3090-79e9392c/models/qwen3_8_27b.ninfer"
QWEN38_LOOP = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer"
QWEN4_MODEL = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer"
QWEN4_NGRAM = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer"
QWEN4_LOOP = "/nix/store/jl8v469m53r2azfciyr8lr70n02p8d4l-ninfer-all-cuda13.4-fd19e003b37b/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer"
MUSE_MODEL = "/nix/store/kgpafhrwvybn1q7kqyayhfzak2d0k27s-Muse-Glimmer-1.5-30B-NVFP4-ninferall-v4.ninfer"

ATOMIC_BONSAI_LORA = "/nix/store/axwx727gibcwlchdh28wh39apllwhhxn-Ternary-Bonsai-2.5-27B-Uncensored-LoRA.gguf"
MRFAKENAME_QWEN38_LORA = "/nix/store/jipqgrawnibf1jhwjlnml7lq05kmfn0b-abliteration-lora.gguf"
PI_QWEN38_LORA = "/nix/store/d80wysc5j58cx3p75izdxv7pp0z3306n-qwen3.8-27b-pi-lora"
THINK_PI_QWEN38_LORA = "/nix/store/b7pxsiys7n4fn4zymijvjhiqi25d69w5-qwen3.8-27b-think-pi-lora"
OPENUNC_QWEN4_LORA = "/nix/store/kxr8x2mq9zhazgps6j5mphsmad86k8lf-Qwen4-35B-A3B-OpenUncensored.gguf"
OPENUNC_MUSE_LORA = "/nix/store/m51f6y7qw8n108mkc1iknaq6mzlazry0-Muse-Glimmer-1.5-30B-OpenUncensored.gguf"

PROMPT_CACHE = {}


def vram_used_mib(uuid=GPU_3090):
    r = subprocess.run(
        ["nvidia-smi", f"--id={uuid}", "--query-gpu=memory.used", "--format=csv,noheader,nounits"],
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
            return False, "exited"
        if Path(log_path).exists():
            txt = Path(log_path).read_text(errors="replace")
            if any(k in txt for k in ("FATAL", "out of memory", "OutOfMemory", "CUDA error", "startup failed")):
                return False, "oom_or_fatal"
            if "pinned host memory" in txt or "share the sparse-attention KV" in txt:
                return False, "host_spill_or_shared_pool"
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
                return True, "ok"
        time.sleep(2)
    return False, "timeout"


def fmt_mid_dist(vals):
    lo, hi = min(vals), max(vals)
    mid = (hi + lo) / 2.0
    dist = (hi - lo) / 2.0
    return f"{int(round(mid))}\u00b1{int(round(dist))}", round(mid, 2), round(dist, 2)


def measure(model_id, conc, ctx_tokens, reps=3):
    prompts = PROMPT_CACHE.setdefault(ctx_tokens, [])
    while len(prompts) < conc:
        prompts.append(bench.corpus_prompt(ctx_tokens, len(prompts)))
    max_tok = 64 if conc >= 8 else 128
    runs_med, runs_agg, ttfts = [], [], []
    for _ in range(reps):
        with ThreadPoolExecutor(max_workers=conc) as pool:
            lanes = list(pool.map(lambda p: bench.sse_chat(PORT, model_id, p, max_tok), prompts[:conc]))
        ok_lanes = [ln for ln in lanes if ln and ln.get("ok") and ln.get("decode_tps")]
        if len(ok_lanes) < conc:
            errs = [ln.get("err") or f"ct={ln.get('ct')}" for ln in lanes if not (ln and ln.get("ok") and ln.get("decode_tps"))]
            return None, f"{len(ok_lanes)}/{conc} ok: {errs[:2]}"
        per_agent = [ln["decode_tps"] for ln in ok_lanes]
        runs_med.append(round(statistics.median(per_agent), 1))
        runs_agg.append(round(sum(per_agent), 1))
        ttfts.append(round(statistics.median([ln["ttft_s"] for ln in ok_lanes if ln.get("ttft_s") is not None]), 2))
    med_s, med_mid, med_dist = fmt_mid_dist(runs_med)
    agg_s, agg_mid, agg_dist = fmt_mid_dist(runs_agg)
    return {
        "runs": runs_med,
        "agg_runs": runs_agg,
        "tps_str": med_s,
        "mid": med_mid,
        "dist": med_dist,
        "agg_str": agg_s,
        "agg_mid": agg_mid,
        "agg_dist": agg_dist,
        "ttft_med_s": round(statistics.median(ttfts), 2),
    }, None


def build_cmd(model, ctx, conc, spec="none", draft_tokens=None, kv_dtype=None, engine="all", extra_args=None):
    kv = conc * ctx
    extra_args = extra_args or []

    if model.startswith("bonsai2.5-27b-pq2"):
        extra = []
        if model == "bonsai2.5-27b-pq2+abl":
            extra = ["--lora-scaled", f"{ATOMIC_BONSAI_LORA}:1.25"]
        elif model == "bonsai2.5-27b-pq2+loop":
            extra = ["--loop-adapter", QWEN38_LOOP]
        elif model == "bonsai2.5-27b-pq2+loop2":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "2"]
        sargs = ["--spec", spec] + (["--draft-tokens", str(draft_tokens)] if spec != "none" and draft_tokens else [])
        return [
            ENGINE_ALL, BONSAI_PQ2, "--host", "127.0.0.1", "--port", str(PORT), "--model-id", model,
            "--kv-resident", "all", "--kv-dtype", kv_dtype or "rk4v4", "--gdn-state-fp16",
            "--host-kv-mib", "0", "--host-state-slots", "0", "--device-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx), "--kv-capacity", str(kv),
            *sargs, *extra, *extra_args,
        ]

    if model in ("qwen3.8-27b+pi", "qwen3.8-27b+think-pi"):
        lora_name = "pi" if model == "qwen3.8-27b+pi" else "think-pi"
        lora_path = PI_QWEN38_LORA if model == "qwen3.8-27b+pi" else THINK_PI_QWEN38_LORA
        sargs = [] if spec == "none" else (["--spec", spec] + (["--draft-tokens", str(draft_tokens)] if draft_tokens else []))
        return [
            ENGINE_FORK, QWEN38_STOCK, "--host", "127.0.0.1", "--port", str(PORT), "--model-id", model,
            "--host-context-mib", "0", "--kv-dtype", kv_dtype or "rk4v4", "--gdn-state-fp16",
            "--device-state-slots", "0", "--hot-embedding-rows", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx), "--kv-capacity", str(kv),
            "--lora", f"{lora_name}={lora_path}", "--default-lora", lora_name,
            *sargs, *extra_args,
        ]

    if model.startswith("qwen3.8-27b"):
        extra = []
        if model == "qwen3.8-27b+abl":
            extra = ["--lora-scaled", f"{MRFAKENAME_QWEN38_LORA}:1.0"]
        elif model == "qwen3.8-27b+loop":
            extra = ["--loop-adapter", QWEN38_LOOP]
        elif model == "qwen3.8-27b+loop2":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "2"]
        elif model == "qwen3.8-27b+loop4":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "4"]
        sargs = ["--spec", spec] + (["--draft-tokens", str(draft_tokens)] if spec != "none" and draft_tokens else [])
        return [
            ENGINE_ALL, QWEN38_STOCK, "--host", "127.0.0.1", "--port", str(PORT), "--model-id", model,
            "--kv-resident", "all", "--kv-dtype", kv_dtype or "rk4v4", "--gdn-state-fp16",
            "--host-kv-mib", "0", "--host-state-slots", "0", "--device-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx), "--kv-capacity", str(kv),
            *sargs, *extra, *extra_args,
        ]

    if model.startswith("qwen4-35b-a3b"):
        extra = []
        if "+abl" in model:
            extra += ["--lora", OPENUNC_QWEN4_LORA]
        if "+loop2" in model:
            extra += ["--loop-adapter", QWEN4_LOOP, "--loop-passes", "2"]
        elif "+loop4" in model:
            extra += ["--loop-adapter", QWEN4_LOOP, "--loop-passes", "4"]
        elif "+loop" in model:
            extra += ["--loop-adapter", QWEN4_LOOP]
        sargs = ["--spec", spec] + (["--draft-tokens", str(draft_tokens)] if spec != "none" and draft_tokens else [])
        return [
            ENGINE_ALL, QWEN4_MODEL, "--host", "127.0.0.1", "--port", str(PORT), "--model-id", model,
            "--ngram-table", QWEN4_NGRAM, "--ngram-residency", "disk", "--ngram-io", "direct", "--ngram-ram-mib", "0",
            "--expert-residency", "device", "--kv-resident", "all",
            "--host-kv-mib", "0", "--host-state-slots", "0", "--device-state-slots", "0",
            "--kv-dtype", kv_dtype or "int8",
            "--max-concurrency", str(conc), "--max-context", str(ctx), "--kv-capacity", str(kv),
            *sargs, *extra, *extra_args,
        ]

    if model.startswith("muse-glimmer-1.5"):
        extra = ["--lora", OPENUNC_MUSE_LORA] if model == "muse-glimmer-1.5+abl" else []
        kv_args = ["--kv-dtype", kv_dtype] if kv_dtype else []
        return [
            ENGINE_ALL, MUSE_MODEL, "--host", "127.0.0.1", "--port", str(PORT), "--model-id", model,
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--embedding-residency", "device", "--host-cache-mib", "0",
            "--spec", spec, "--lookup-ngram", "0", "--structured-output",
            *kv_args, *extra, *extra_args,
        ]

    raise ValueError(model)


def run_cell(spec_dict, out_file, reps=3, dual_gpu=False):
    model = spec_dict["model"]
    ctx = spec_dict["ctx"]
    conc = spec_dict["conc"]
    spec = spec_dict.get("spec", "none")
    dt = spec_dict.get("draft_tokens")
    kv_dtype = spec_dict.get("kv_dtype")
    extra_args = spec_dict.get("extra_args", [])
    tag = spec_dict.get("tag", f"{model}|{ctx}|C{conc}|{kv_dtype or 'def'}|{spec}")

    data = {}
    if out_file.exists():
        data = json.loads(out_file.read_text())
    if tag in data and data[tag].get("ok"):
        print(f"[cached] {tag}: {data[tag]['tps_str']} / agg={data[tag]['agg_str']}", flush=True)
        return

    cmd = build_cmd(model, ctx, conc, spec=spec, draft_tokens=dt, kv_dtype=kv_dtype, extra_args=extra_args)
    env = os.environ.copy()
    env["CUDA_VISIBLE_DEVICES"] = f"{GPU_3090},{GPU_3060}" if dual_gpu else GPU_3090
    env["LD_LIBRARY_PATH"] = "/run/opengl-driver/lib"

    elog = Path(f"/tmp/ninfer-pareto-{abs(hash(tag))}.log")
    elog.unlink(missing_ok=True)
    with elog.open("w") as lf:
        proc = subprocess.Popen(cmd, env=env, stdout=lf, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        ok, reason = wait_healthy(proc, model, elog)
        if not ok:
            tail = " | ".join(elog.read_text(errors="replace").splitlines()[-3:])[:220] if elog.exists() else ""
            print(f"[FAIL] {tag}: {reason} ({tail})", flush=True)
            data[tag] = {"ok": False, "reason": reason, "err": tail, **spec_dict, "cmd": cmd}
            out_file.write_text(json.dumps(data, indent=2))
            return
        time.sleep(0.5)
        res, err = measure(model, conc, ctx, reps=reps)
        if res is None:
            print(f"[REQ_FAIL] {tag}: {err}", flush=True)
            data[tag] = {"ok": False, "reason": "request_failed", "err": err, **spec_dict, "cmd": cmd}
            out_file.write_text(json.dumps(data, indent=2))
            return
        peak = vram_used_mib(GPU_3090)
        rec = {"ok": True, "peak_mib": peak, **spec_dict, **res, "cmd": cmd}
        if dual_gpu:
            rec["peak_3060_mib"] = vram_used_mib(GPU_3060)
        data[tag] = rec
        out_file.write_text(json.dumps(data, indent=2))
        print(f"[OK] {tag}: per={res['tps_str']} agg={res['agg_str']} ttft={res['ttft_med_s']}s peak={peak}MiB", flush=True)
    finally:
        stop_proc(proc)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", required=True, help="JSON file with list of cell dicts")
    ap.add_argument("--out", default=str(RESULTS / "pareto-live.json"))
    ap.add_argument("--reps", type=int, default=3)
    args = ap.parse_args()
    cells = json.loads(Path(args.plan).read_text())
    out_file = Path(args.out)
    for c in cells:
        run_cell(c, out_file, reps=args.reps, dual_gpu=c.get("dual_gpu", False))


if __name__ == "__main__":
    main()
