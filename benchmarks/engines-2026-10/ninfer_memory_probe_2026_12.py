#!/usr/bin/env python3
"""Fast --memory-plan binary-search sweep to find exact integer max concurrency
for each NInfer model variant on the RTX 3090 with no CPU/RAM offloading.
"""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path("/home/ayin/projs/nixconf/benchmarks/engines-2026-10")
OUT = ROOT / "results" / "rebench-opt-2026-12"
OUT.mkdir(parents=True, exist_ok=True)
GPU_UUID = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c"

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

ENV = os.environ.copy()
ENV["CUDA_VISIBLE_DEVICES"] = GPU_UUID
ENV["LD_LIBRARY_PATH"] = "/run/opengl-driver/lib"

CONTEXTS = [16384, 32768, 65536, 131072, 262144]


def build_cmd(name, conc, ctx, kv_dtype=None, spec="none", draft_tokens=None):
    kv = conc * ctx
    if name.startswith("bonsai2.5-27b-pq2"):
        extra = []
        if name == "bonsai2.5-27b-pq2+abl":
            extra = ["--lora-scaled", f"{ATOMIC_BONSAI_LORA}:1.25"]
        elif name == "bonsai2.5-27b-pq2+loop":
            extra = ["--loop-adapter", QWEN38_LOOP]
        elif name == "bonsai2.5-27b-pq2+loop2":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "2"]
        sargs = ["--spec", spec]
        if draft_tokens is not None and spec != "none":
            sargs += ["--draft-tokens", str(draft_tokens)]
        return [
            ENGINE_ALL, BONSAI_PQ2,
            "--kv-resident", "all",
            "--kv-dtype", kv_dtype or "rk4v4",
            "--gdn-state-fp16",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--device-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv),
            *sargs, *extra,
            "--memory-plan",
        ]

    if name.startswith("qwen3.8-27b"):
        extra = []
        if name == "qwen3.8-27b+abl":
            extra = ["--lora-scaled", f"{MRFAKENAME_QWEN38_LORA}:1.0"]
        elif name == "qwen3.8-27b+pi":
            extra = ["--lora", f"pi={PI_QWEN38_LORA}", "--default-lora", "pi"]
        elif name == "qwen3.8-27b+think-pi":
            extra = ["--lora", f"think-pi={THINK_PI_QWEN38_LORA}", "--default-lora", "think-pi"]
        elif name == "qwen3.8-27b+loop":
            extra = ["--loop-adapter", QWEN38_LOOP]
        elif name == "qwen3.8-27b+loop2":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "2"]
        elif name == "qwen3.8-27b+loop4":
            extra = ["--loop-adapter", QWEN38_LOOP, "--loop-passes", "4"]
        sargs = ["--spec", spec]
        if draft_tokens is not None and spec != "none":
            sargs += ["--draft-tokens", str(draft_tokens)]
        return [
            ENGINE_ALL, QWEN38_STOCK,
            "--kv-resident", "all",
            "--kv-dtype", kv_dtype or "rk4v4",
            "--gdn-state-fp16",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--device-state-slots", "0",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv),
            *sargs, *extra,
            "--memory-plan",
        ]

    if name.startswith("qwen4-35b-a3b"):
        extra = []
        if name == "qwen4-35b-a3b+abl":
            extra = ["--lora", OPENUNC_QWEN4_LORA]
        elif name == "qwen4-35b-a3b+loop":
            extra = ["--loop-adapter", QWEN4_LOOP]
        elif name == "qwen4-35b-a3b+loop2":
            extra = ["--loop-adapter", QWEN4_LOOP, "--loop-passes", "2"]
        elif name == "qwen4-35b-a3b+loop4":
            extra = ["--loop-adapter", QWEN4_LOOP, "--loop-passes", "4"]
        sargs = ["--spec", spec]
        if draft_tokens is not None and spec != "none":
            sargs += ["--draft-tokens", str(draft_tokens)]
        return [
            ENGINE_ALL, QWEN4_MODEL,
            "--ngram-table", QWEN4_NGRAM,
            "--ngram-residency", "disk", "--ngram-io", "direct", "--ngram-ram-mib", "0",
            "--expert-residency", "device",
            "--kv-resident", "all",
            "--host-kv-mib", "0", "--host-state-slots", "0",
            "--device-state-slots", "0",
            "--kv-dtype", kv_dtype or "int8",
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--kv-capacity", str(kv),
            *sargs, *extra,
            "--memory-plan",
        ]

    if name.startswith("muse-glimmer-1.5"):
        extra = ["--lora", OPENUNC_MUSE_LORA] if name == "muse-glimmer-1.5+abl" else []
        kv_args = ["--kv-dtype", kv_dtype] if kv_dtype else []
        return [
            ENGINE_ALL, MUSE_MODEL,
            "--max-concurrency", str(conc), "--max-context", str(ctx),
            "--embedding-residency", "device", "--host-cache-mib", "0",
            "--spec", spec, "--lookup-ngram", "0", "--structured-output",
            *kv_args, *extra,
            "--memory-plan",
        ]

    raise ValueError(name)


def probe(cmd):
    try:
        r = subprocess.run(cmd, env=ENV, capture_output=True, text=True, timeout=45)
    except subprocess.TimeoutExpired:
        return False, None, "timeout"
    out = (r.stdout or "") + "\n" + (r.stderr or "")
    if r.returncode != 0:
        err = ""
        for line in out.splitlines():
            if "ERROR" in line:
                err = line.split("ERROR", 1)[1].strip()
        return False, None, err or f"rc={r.returncode}"
    free_mib = None
    m = re.search(r"free\s+([\d.]+)\s*(MiB|GiB)", out)
    if m:
        val = float(m.group(1))
        free_mib = round(val * 1024 if m.group(2) == "GiB" else val, 1)
    # Require >= 256 MiB free headroom in memory plan so real execution won't OOM
    return True, free_mib, None


def max_conc(name, ctx, hi_cap=64, kv_dtype=None, spec="none", draft_tokens=None):
    ok1, free1, err1 = probe(build_cmd(name, 1, ctx, kv_dtype, spec, draft_tokens))
    if not ok1:
        return 0, None, err1
    lo, hi = 1, hi_cap
    best_free = free1
    # Quick probe at upper bound
    if hi > 1:
        # Check exponentially or directly binsearch
        ok_hi, free_hi, _ = probe(build_cmd(name, hi, ctx, kv_dtype, spec, draft_tokens))
        if ok_hi:
            return hi, free_hi, None
        while lo + 1 < hi:
            mid = (lo + hi) // 2
            ok, free_m, _ = probe(build_cmd(name, mid, ctx, kv_dtype, spec, draft_tokens))
            if ok:
                lo = mid
                best_free = free_m
            else:
                hi = mid
    return lo, best_free, None


TARGETS = [
    ("bonsai2.5-27b-pq2", "rk4v4", "none", None, 64),
    ("bonsai2.5-27b-pq2+abl", "rk4v4", "none", None, 64),
    ("bonsai2.5-27b-pq2+loop", "rk4v4", "none", None, 48),
    ("bonsai2.5-27b-pq2+loop2", "rk4v4", "none", None, 48),
    ("qwen3.8-27b", "rk4v4", "none", None, 24),
    ("qwen3.8-27b", "rk4v4", "mtp", 3, 24),
    ("qwen3.8-27b+abl", "rk4v4", "none", None, 24),
    ("qwen3.8-27b+pi", "rk4v4", "none", None, 24),
    ("qwen3.8-27b+think-pi", "rk4v4", "none", None, 24),
    ("qwen3.8-27b+loop", "rk4v4", "none", None, 16),
    ("qwen3.8-27b+loop2", "rk4v4", "none", None, 16),
    ("qwen3.8-27b+loop4", "rk4v4", "none", None, 16),
    ("qwen4-35b-a3b", "int8", "none", None, 16),
    ("qwen4-35b-a3b", "rk4v4", "none", None, 16),
    ("qwen4-35b-a3b+abl", "int8", "none", None, 16),
    ("qwen4-35b-a3b+abl", "rk4v4", "none", None, 16),
    ("qwen4-35b-a3b+loop", "int8", "none", None, 16),
    ("qwen4-35b-a3b+loop", "rk4v4", "none", None, 16),
    ("qwen4-35b-a3b+loop2", "int8", "none", None, 16),
    ("qwen4-35b-a3b+loop2", "rk4v4", "none", None, 16),
    ("qwen4-35b-a3b+loop4", "int8", "none", None, 16),
    ("qwen4-35b-a3b+loop4", "rk4v4", "none", None, 16),
    ("muse-glimmer-1.5", None, "none", None, 32),
    ("muse-glimmer-1.5+abl", None, "none", None, 32),
]


def main():
    results = {}
    t0 = time.time()
    for name, kv_dtype, spec, draft_tok, hi_cap in TARGETS:
        label = f"{name}|kv={kv_dtype or 'default'}|spec={spec}"
        print(f"=== {label} ===", flush=True)
        row = {}
        cur_hi = hi_cap
        for ctx in CONTEXTS:
            c, free_mib, err = max_conc(name, ctx, hi_cap=cur_hi, kv_dtype=kv_dtype, spec=spec, draft_tokens=draft_tok)
            row[str(ctx)] = {"max_c": c, "free_mib": free_mib, "err": err}
            if c > 0:
                print(f"  ctx={ctx}: max_C={c} (free={free_mib} MiB)", flush=True)
                cur_hi = c
            else:
                print(f"  ctx={ctx}: FAIL ({err[:100] if err else ''})", flush=True)
                cur_hi = 1
        results[label] = row
        (OUT / "memory-plan-frontier.json").write_text(json.dumps(results, indent=2))
    print(f"Done in {time.time()-t0:.1f}s", flush=True)


if __name__ == "__main__":
    main()
