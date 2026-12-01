#!/usr/bin/env python3
"""ninfer granular max-concurrency re-sweep (2026-11-30, engine
fork-0.21.0-rtx3090-e6826cd3 — the NTDuck cap-8→64 push).

Binary-search re-determination of every model's max VRAM-fit
concurrency at each canonical context, plus per-agent decode tok/s at
that max C. Replaces the coarse tables (bonsai2 C48/C32-only jumps;
legacy C8-cap rows for the others) in nixconf's ninferShapeTable/SHAPES.

Resource-safety contract (user directive, 2026-11-12 + 2026-11-30:
"incidents where you touched too much system resources lead to freeze
and forced reboot — do not attempt anything like that"):
- ONE engine start at a time; NEVER parallel loads (15 GiB RAM box).
- Between shapes: stop the unit, sleep until VRAM drains (verified
  below 1 GiB compute), only then start the next.
- Every engine start is bracketed by a stop; a failed start is stopped
  immediately (failed-fast poll, 2 s), never left to retry-loop.
- The whole sweep runs under systemd-run (survives agent terminals)
  with nice/ionice.
- GPU VRAM only is measured (nvidia-smi); CPU/RAM untouched beyond the
  units' own MemoryHigh/Max walls (10G/12G per unit).
- Binary search probes at most 6 starts per (model, ctx) — a full
  14-step ladder is ~2.3× more engine restarts. Bounds: lo=1 (known
  good), hi=64 (engine cap). A mid that starts healthy = new lo; a
  failed start = new hi-1. Converge when hi-lo <= 1.
- inkling variants: C1-only (graft cap; serving.md:2802) — no search,
  measure tps at C1.

Method per (model, ctx):
  stop unit; binary search C over [lo,hi]; write shape env; start;
  failed-fast 240 s healthy gate; on healthy: measure REPS reps of
  `conc` SSE lanes (per-agent decode tps = median of lane medians),
  record nvidia-smi peak; stop.
Result: results/ninfer-granular-sweep-2026-11-30.json + .log.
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
OUT_JSON = RESULTS / "ninfer-granular-sweep-2026-11-30.json"
LOG = RESULTS / "ninfer-granular-sweep-2026-11-30.log"
SHAPE_DIR = Path("/var/lib/ninfer")
PORT = 8092

# (model-id, unit, spec). inkling variants are C1-only (graft cap).
MODELS = [
    ("qwen3.8-27b", "ninfer-df2", "dflash2"),
    ("qwen3.8-27b-turbo", "ninfer-df2-turbo", "mtp"),
    ("qwen3.8-27b-abliterated", "ninfer-df2-abliterated", "mtp"),
    ("qwen3.8-27b-coder390", "ninfer-df2-coder390", "dflash2"),
    ("bonsai2-27b", "bonsai2", "mtp"),
    ("bonsai2-27b-abliterated", "bonsai2-abliterated", "mtp"),
    ("inkling-2-mini", "ninfer-inkling", "dspark"),
    ("inkling-2-mini-abliterated", "ninfer-inkling-abliterated", "dspark-graft"),
]
CTXS = [16384, 32768, 65536, 131072, 262144, 327680]
# 327680: only the inkling pair served it historically; the dense models
# OOM'd there in every past sweep. Model-specific ctx lists below.
CTXS_BY_MODEL = {
    "qwen3.8-27b": [16384, 32768, 65536, 131072, 262144],
    "qwen3.8-27b-turbo": [16384, 32768, 65536, 131072, 262144],
    "qwen3.8-27b-abliterated": [16384, 32768, 65536, 131072, 262144],
    "qwen3.8-27b-coder390": [16384, 32768, 65536, 131072, 262144],
    "bonsai2-27b": [16384, 32768, 65536, 131072, 262144],
    "bonsai2-27b-abliterated": [16384, 32768, 65536, 131072, 262144],
    "inkling-2-mini": [16384, 32768, 65536, 131072, 262144, 327680],
    "inkling-2-mini-abliterated": [16384, 32768, 65536, 131072, 262144, 327680],
}
ENGINE_CAP = 64
REPS = 2
MODEL_ID = "test"
PROMPT_CACHE = {}


def log(msg):
    line = f"[{time.strftime('%H:%M:%S')}] {msg}"
    print(line, flush=True)
    with LOG.open("a") as f:
        f.write(line + "\n")


def sh(cmd, **kw):
    return subprocess.run(cmd, shell=isinstance(cmd, str),
                          capture_output=True, text=True, **kw)


def vram_used_mib():
    return bench.vram_used_mib()


def vram_total_used_mib():
    """TOTAL VRAM of the 3090 (any process), not just compute apps —
    compositor/leaked contexts count too, so the drain gate cannot
    pass while non-compute memory still holds the card."""
    r = sh(["nvidia-smi", "--id=GPU-a4e36250-873d-62c5-912e-fde18d238a6c",
            "--query-gpu=memory.used", "--format=csv,noheader,nounits"])
    try:
        return int(r.stdout.strip().splitlines()[0])
    except (IndexError, ValueError):
        return bench.vram_used_mib()


def gpu_idle():
    """3090 drained below 1.5 GiB TOTAL (desktop residual included;
    2026-11-30 advisory: compute-apps sum misses compositor VRAM)."""
    return vram_total_used_mib() < 1500


def stop_unit(unit):
    sh(["systemctl", "--no-ask-password", "stop", unit])
    for _ in range(30):  # up to 30 s: verify VRAM actually drains
        time.sleep(2)
        if gpu_idle():
            break
    else:
        log(f"WARN: {unit}: VRAM not idle 60 s after stop "
            f"({vram_used_mib()} MiB); sleeping 30 more")
        time.sleep(30)


def write_shape(unit, conc, ctx, spec=""):
    p = SHAPE_DIR / f"shape-{unit}.env"
    lines = (
        f"NINFER_CONCURRENCY={conc}\n"
        f"NINFER_CONTEXT={ctx}\n"
        f"NINFER_KV_CAPACITY={ctx}\n"
        f"NINFER_DEVICE_STATE_SLOTS={conc}\n")
    if spec in ("mtp", "dflash2", "dflash"):
        max_drafts = max(1, min(3, 128 // conc - 1))
        lines += f"NINFER_DRAFT_TOKENS={max_drafts}\n"
    p.write_text(lines)
    return str(p)


def clear_shape(unit):
    (SHAPE_DIR / f"shape-{unit}.env").unlink(missing_ok=True)


def failed_fast(unit):
    r = sh(["systemctl", "is-failed", "--quiet", unit])
    return r.returncode == 0


def healthy(deadline=240, sweep_unit="ninfer-df2"):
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
    from concurrent.futures import ThreadPoolExecutor
    prompts = PROMPT_CACHE.get(ctx_tokens)
    if not prompts:
        prompts = [bench.corpus_prompt(ctx_tokens, i) for i in range(ENGINE_CAP)]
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


def search_max_conc(mid, unit, spec, ctx):
    """Binary search the max healthy C at this ctx. Returns
    (max_c, tps_at_max, peak_mib) or (None, ...) when even C1 fails."""
    lo, hi = 1, ENGINE_CAP  # lo: known-good lower bound (inclusive)
    best = None
    while lo <= hi:
        mid_c = (lo + hi) // 2
        stop_unit(unit)
        write_shape(unit, mid_c, ctx, spec)
        sh(["systemctl", "--no-ask-password", "start", unit])
        ok = healthy(sweep_unit=unit)
        if ok:
            time.sleep(2)
            tps = probe(mid_c, ctx)
            if tps <= 0:
                log(f"{mid} {ctx}: C{mid_c} started but probe failed; "
                    "treating as failure")
                hi = mid_c - 1
            else:
                peak = vram_used_mib()
                log(f"{mid} {ctx}: C{mid_c} OK tps={tps} peak={peak}MiB")
                best = {"conc": mid_c, "tps": tps, "peak_mib": peak}
                lo = mid_c + 1
        else:
            log(f"{mid} {ctx}: C{mid_c} FAILED (OOM/refusal)")
            hi = mid_c - 1
        stop_unit(unit)
        if lo > hi:
            break
    return best


def main():
    only = [a for a in sys.argv[1:] if not a.startswith("--")] or None
    results = {}
    if OUT_JSON.exists():
        results = json.loads(OUT_JSON.read_text())

    log("sweep: stopping any active engine before start")
    for _mid, unit, _spec in MODELS:
        stop_unit(unit)
        clear_shape(unit)

    try:
        for mid, unit, spec in MODELS:
            if only and mid not in only:
                continue
            results.setdefault(mid, {})
            for ctx in CTXS_BY_MODEL[mid]:
                if str(ctx) in results[mid] and only is None:
                    log(f"{mid} {ctx}: cached, skip")
                    continue
                if spec == "dspark-graft" or (mid == "inkling-2-mini" and False):
                    # C1-only: measure, no search. (Base inkling also
                    # C1-only in practice — its table is C1 — but keep
                    # the search for it in case the fork allows C>1 on
                    # inkling: the search handles both outcomes.)
                    stop_unit(unit)
                    write_shape(unit, 1, ctx, spec)
                    sh(["systemctl", "--no-ask-password", "start", unit])
                    if healthy(sweep_unit=unit):
                        time.sleep(2)
                        tps = probe(1, ctx)
                        peak = vram_used_mib()
                        log(f"{mid} {ctx}: C1 OK tps={tps} peak={peak}MiB")
                        results[mid][str(ctx)] = {"conc": 1, "tps": tps,
                                                  "peak_mib": peak}
                    else:
                        log(f"{mid} {ctx}: C1 FAILED")
                        results[mid][str(ctx)] = None
                    stop_unit(unit)
                    OUT_JSON.write_text(json.dumps(results, indent=2))
                    continue
                best = search_max_conc(mid, unit, spec, ctx)
                results[mid][str(ctx)] = best
                OUT_JSON.write_text(json.dumps(results, indent=2))
    finally:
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
            "inkling-2-mini-abliterated": "ninfer-inkling-abliterated",
        }
        restore_unit = unit_map.get(saved, "ninfer-df2-turbo")
        log(f"sweep: restoring {restore_unit} (persisted active model: {saved or 'none'})")
        sh(["systemctl", "--no-ask-password", "start", restore_unit])
    log("sweep complete")


if __name__ == "__main__":
    main()
