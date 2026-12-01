# Inference engine benchmark — RTX 3090 (TB4 eGPU, SM86, 24 GB)

_Generated 2026-10-16 · harness: `benchmarks/engines-2026-10/` · metric: **per-agent decode tok/s** (chars/4.1 streaming proxy, engine-validated 2026-10-08) · greedy, 256 max tokens · GPU-resident weights/KV only (no CPU offload)._

## Summary

Sweep screened 27 engine configurations across two model families on one RTX 3090 (TB4 eGPU): screening (fresh + 16k, C1–C8) then a long ladder (32k–256k, C1/C4/C8) for survivors. Metric is per-agent decode tok/s: what one agent observes while N agents stream concurrently on the same engine. Cells that overflowed the 15 GiB host or deadlocked the engine are ledgered, not averaged in. Peak VRAM per cell is reported beside each table.


Per-engine sections below pair each engine's configuration with its result table: per-agent decode tok/s (rows = context, cols = C1–C8) and peak VRAM MiB per cell. `—` = not measured or overflow (see ledger).

### Throughput surfaces

Z = per-agent decode tok/s (up = faster), X = context, Y = parallelism k. One surface per engine; measured cells are dotted, gaps are unmeasured/overflowed.

![surf3d_bonsai2-27b](engines-2026-10/results/surf3d_bonsai2-27b.png)
![surf3d_qwen3.6-35b-a3b](engines-2026-10/results/surf3d_qwen3.6-35b-a3b.png)
![surf3d_qwen3.8-27b](engines-2026-10/results/surf3d_qwen3.8-27b.png)

## NTDuck fork 0.21.0 — bonsai2-27b shape ladder (2026-11-30)

The NTDuck fork (`github.com/NTDuck/ninfer-3090`, `fork-0.21.0-rtx3090-d4acf226`, GDN
record-capacity-64 patch — commit `c830b1c9`) replaced ashalliants 0.15.0/0.17.2 as the
host engine generation on 2026-11-28 (see nixconf ninfer module header). C>8 lanes are
live for the first time on this card; MTP spec enabled (`--spec mtp`, per-C draft-token
clamp `max(1, min(3, 128/C - 1))`, `NINFER_DEVICE_STATE_SLOTS` per C).

Full conc×ctx ladder for `Ternary-Bonsai-2-27B` (per-agent decode tok/s / peak VRAM MiB;
greedy; engine-only + ~150 MiB desktop; unit caps MemoryHigh=10G/MemoryMax=12G):

| ctx | C48 | C32 | C24 | C16 | C12 | C8 | C7 | C6 | C5 | C4 | C3 | C2 | C1 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 16k | 140.8/16330 | 204.1/13862 | 206.7/12458 | 210.7/11074 | 217.2/10388 | 204.4/9706 | 204.4/9536 | 210.4/9364 | 204.5/9196 | 204.5/9026 | 204.6/8856 | 204.6/8688 | 222.6/8520 |
| 32k | 131.0/16628 | 168.1/14158 | 168.2/12756 | 169.2/11372 | 168.3/10686 | 168.0/10004 | 169.1/9834 | 169.0/9660 | 168.4/9492 | 169.0/9322 | 170.2/9152 | 169.3/8984 | 169.5/8816 |
| 65k | 113.6/17222 | 141.1/14754 | 143.2/13352 | 141.8/11966 | 144.1/11280 | 139.5/10598 | 136.0/10428 | 135.3/10256 | 136.1/10088 | 135.5/9918 | 134.9/9748 | 140.7/9580 | 135.2/9412 |
| 131k | 93.7/18412 | 114.8/15944 | 114.9/14542 | 115.2/13156 | 113.3/12470 | 114.8/11788 | 116.5/11618 | 114.7/11446 | 113.2/11278 | 116.4/11110 | 119.4/10940 | 116.4/10770 | 116.6/10602 |
| 262k | — | 82.0/18324 | 82.2/16922 | 84.6/15538 | 84.0/14850 | 83.8/14168 | 83.1/13998 | 83.2/13826 | 83.2/13658 | 81.4/13490 | 84.0/13320 | 80.6/13150 | 83.7/12982 |

Failed cells: **C64 refused/OOM-killed at every ctx** (16k = systemd-oomd kill at the 12G
MemoryMax; larger ctx = engine refusals); **C48 refused at 262k** (peak would exceed the
12G cap). 327k not measured for bonsai2 (inkling-only column in the CLI matrix).

Frontier: 16k peak C1 222.6 (C12 217.2 at 10.4 GiB is the practical multi-agent pick);
32k flat ~169 (C3 170.2 peak); 65k C12 144.1; 131k C3 119.4; 262k C16 84.6. Per-agent
throughput is nearly C-invariant up to the KV-pressure knee (~C24 at 16k, ~C32 at 32k),
then decays ~20-45% to the max measured C.

Raw data: `engines-2026-10/results/ninfer-fork-shape-sweep.json` (+ `.log`);
harness: `engines-2026-10/ninfer_fork_shape_sweep.py`.

## NTDuck fork 0.21.0 — 8-model granular sweep (2026-12-01)

Re-benchmark on the repaired fork `fork-0.21.0-rtx3090-a9e541485` (fork series
re-rebased onto upstream `ff334f836`, rev-pinned in nixconf flake.nix). Harness:
`engines-2026-10/ninfer_granular_sweep.py` — per model, binary-searched max
healthy C at each ctx (16k…262k, plus 320k for the inkling pair), metric
per-agent decode tok/s, median of 2 reps, greedy 256-token streams, engine
alone on the 3090 (VRAM drained between cells). Raw data:
`engines-2026-10/results/ninfer-granular-sweep-2026-11-30.json` (+ `.log`).

Key changes vs the 2026-11-30 d4acf226-era ladder:

- **C8 is the dense ceiling.** Upstream #671 (`af6f92d44`, pulled in by the
  11-30 re-rebase) refuses `--max-concurrency` >8 on dense qwen3_5 models
  ("above 8 is for mixture-of-experts") and clamps GDN replay
  `record_capacity` to `min(C, 8)`. The 2026-11-30 C48..C12 bonsai2 ladder
  ran on the `c830b1c9` one-off record-capacity-64 build and is unreachable
  on every current engine; bonsai2's shapes are re-pinned at C8.
- **dflash2 dense models can't fit 262k.** qwen3.8-27b and
  qwen3.8-27b-coder390 lose 262144 entirely — CONFIRMED by the qwen
  2026-12-01 rebench: every C1–C32 attempt fails (C1 "started but probe
  failed" / OOM-refusal; the DFlash2 runtime reservation + KV at 262k
  exceeds the card).
- **inkling pair is dark on this engine generation.** Both variants failed
  every cell: base inkling boots C1 but every probe prompt 400s
  ("context length exceeded" — the CUDA-13.4 `982ad2afa080` build rejects
  prompt sizes the 2026-11-23.8 engine accepted; per-seq KV+checkpoint
  footprint roughly doubled: C1x320k needs 21,958 MiB vs ~10.4 GiB then);
  the abliterated graft can't even boot (`graft 'abliterated': cannot open
  …/inkling-2-mini-abliterated.json` — the fork engine needs the re-grafted
  adapter). Reconversion with the fork converter is queued post-session.

Per-agent decode tok/s at the max measured C per ctx (fresh tps; peaks in
`results/ninfer-granular-sweep-2026-11-30.json`):

| model | 16k | 32k | 65k | 131k | 262k |
|---|---|---|---|---|---|
| qwen3.8-27b (dflash2) | 6:124 | 6:114 | 4:110 | 3:91 | — |
| qwen3.8-27b-turbo (mtp) | 8:142 | 8:128 | 8:103 | 8:93 | 5:74 |
| qwen3.8-27b-abliterated (mtp) | 8:118 | 8:111 | 8:101 | 8:90 | 8:71 |
| qwen3.8-27b-coder390 (dflash2) | 6:154 | 6:123 | 4:112 | 3:101 | — |
| bonsai2-27b (mtp) | 8:214 | 8:171 | 8:144 | 8:115 | 8:76 |
| bonsai2-27b-abliterated (mtp) | 8:198 | 8:163 | 8:144 | 8:111 | 8:81 |
| inkling-2-mini (dspark) | — | — | — | — | — (—) |
| inkling-2-mini-abliterated (dspark-graft) | — | — | — | — | — |

(qwen3.8-27b cells are the 2026-12-01 rebench finals — run 23:55→02:19,
ladder identical to the first pass (C6@16k/32k, C4@65k, C3@131k), 262k
dead even at C1; tps 126.2→124.4 / 113.7→114.3 / 108.0→109.9 / 93.3→91.1
on the second pass's reps. coder390 cells are first-pass values; the
rebench re-ran qwen3.8-27b only and confirmed the shared dense ladder.
Final numbers live in nixconf SHAPES.)

Frontier: bonsai2-27b dominates at every ctx (16k 214 t/s @C8, 262k 76 t/s
@C8); turbo is the dense qwen leader at 16k/32k (142/128 @C8); dflash2 wins
nothing on this engine (its 6-lane cap and bigger reservation lose to the
MTP lane's 8).

## bonsai2-27b

### `ninfer-all-b2`

- **Artifact:** `Ternary-Bonsai-2-27B-ninfer-v3.ninfer` (ghcr.io/iamwavecut/ninfer-all, sm86)
- **Flags:** `--kv-dtype rk4v4 --spec dflash2 --draft-tokens 5 --no-prefix-reuse`, ctx/kv 262144

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 267.5 | 194.0 | 111.2 | 61.8 | 12116 |
| 16k | 204.7 | 100.3 | 63.9 | 40.1 | 12116 |
| 32k | 225.8 | — | 199.8 | 210.9 | 11950 |
| 64k | 197.9 | — | 42.7 | 24.6 | 15310 |

### `prism-ptq10`

- **Artifact:** `Ternary-Bonsai-2-27B-PTQ1_0.gguf` (prism llama.cpp)
- **Flags:** PTQ1_0, flash-attn, ctx 32768, np 4

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 61.7 | 36.5 | 20.1 | 20.2 | 8690 |
| 16k | 0.0 | — | — | — | 8678 |
| 32k | 0.0 | — | — | — | 8780 |
| 64k | 0.0 | — | — | — | 8780 |
| 128k | 0.0 | — | — | — | 8780 |
| 256k | 0.0 | — | — | — | 8780 |

### `q27-t3-mtp`

- **Artifact:** `bonsai2-27b-t3-mtp-slim.q27` (q27 v0.14.4)
- **Flags:** spec=mtp draft 3, slots 8

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 120.5 | 69.3 | 40.6 | 21.6 | 23028 |
| 16k | 86.7 | 47.6 | 25.9 | 13.6 | 23422 |
| 32k | 68.6 | — | 18.5 | 9.9 | 23310 |
| 64k | 54.6 | — | 12.6 | — | 23040 |
| 128k | 34.1 | — | — | — | 22902 |
| 256k | 20.8 | — | — | — | 24327 |

### `q27-t3-solo`

- **Artifact:** `bonsai2-27b-t3-mtp-slim.q27` (q27 v0.14.4)
- **Flags:** w8 stack 2.3 GiB, spec-off, ctx 262144, slots 1

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 118.5 | 119.5 | 115.4 | 115.7 | 22754 |
| 16k | 85.0 | 82.2 | 88.1 | 88.1 | 22727 |
| 32k | 70.6 | — | 71.8 | 71.0 | 22520 |
| 64k | 53.2 | — | 53.6 | — | 22520 |
| 128k | 33.5 | — | — | — | 22520 |
| 256k | 18.2 | — | — | — | 22520 |

## qwen3.8-27b

### `ashalliants-016-df2-128k-c2`

- **Artifact:** —
- **Flags:** —

| context | C2 | peak VRAM (MiB) |
|---|---|---|
| 128k | 119.4 | 23392 |

### `ashalliants-016-df2-65k-c4`

- **Artifact:** —
- **Flags:** —

| context | C4 | peak VRAM (MiB) |
|---|---|---|
| fresh | 67.7 | 23023 |
| 16k | 67.3 | 22960 |
| 64k | 125.0 | 23198 |

### `ashalliants-df2`

- **Artifact:** `qwen3_8_27b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=dflash2, ctx 262144, rk4v4 KV, host KV clamped 2048 MiB via shim, FALLBACK=off

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 154.5 | 160.3 | 162.0 | 158.3 | 21296 |
| 16k | 150.3 | 141.3 | 144.6 | 143.8 | 20702 |

### `ashalliants-df2-128k`

- **Artifact:** —
- **Flags:** —

| context | C1 | C2 | C4 | peak VRAM (MiB) |
|---|---|---|---|---|
| 128k | 111.3 | 117.9 | 114.3 | 23434 |

### `ashalliants-df2-256k`

- **Artifact:** `qwen3_8_27b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=dflash2, ctx 262144, rk4v4 KV, conc 1, host KV shim 2048 MiB, FALLBACK=off

| context | C1 | peak VRAM (MiB) |
|---|---|---|
| 256k | 99.5 | 23374 |

### `ashalliants-df2-32k`

- **Artifact:** `qwen3_8_27b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=dflash2, ctx 32768, rk4v4 KV, conc 8, host KV shim 2048 MiB, FALLBACK=off

| context | C1 | C2 | C4 | C6 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| 32k | 135.7 | 132.5 | 139.8 | 138.8 | 20870 |

### `ashalliants-df2-65k`

- **Artifact:** `qwen3_8_27b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=dflash2, ctx 65536, rk4v4 KV, conc 6, host KV shim 2048 MiB, FALLBACK=off

| context | C1 | C2 | C4 | peak VRAM (MiB) |
|---|---|---|---|---|
| 64k | 140.2 | 121.2 | 133.6 | 21472 |

### `ashalliants-df2-65k-c6`

- **Artifact:** —
- **Flags:** —

| context | C6 | peak VRAM (MiB) |
|---|---|---|
| 64k | 128.2 | 23920 |

### `ashalliants-mtp`

- **Artifact:** `qwen3_8_27b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=mtp, ctx 262144, host KV shim 2048 MiB

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 117.5 | 113.5 | 109.3 | 105.1 | 22776 |
| 16k | 117.7 | 86.6 | 83.7 | 115.7 | 22786 |

### `ashalliants-mtp-128k`

- **Artifact:** —
- **Flags:** —

| context | C2 | C4 | peak VRAM (MiB) |
|---|---|---|---|
| 128k | 85.1 | 85.1 | 24094 |

### `ashalliants-mtp-65k-c6`

- **Artifact:** —
- **Flags:** —

| context | C6 | peak VRAM (MiB) |
|---|---|---|
| 64k | 98.1 | 23236 |

### `ashalliants-mtp-65k-c8`

- **Artifact:** —
- **Flags:** —

| context | C4 | peak VRAM (MiB) |
|---|---|---|
| 64k | 98.8 | 23568 |

### `buun-qwen`

- **Artifact:** `Qwen3.8-27B-UD-IQ4_XS.gguf` (buun-llama-cpp b9637)
- **Flags:** TCQ KV `turbo2_tcq`, `-c 524288 -np 8` (per-slot 65536), flash-attn

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 43.1 | 35.9 | 25.2 | 15.2 | 19978 |
| 16k | 34.1 | 17.4 | 8.1 | 3.8 | 19986 |
| 32k | 28.7 | — | 4.8 | 2.1 | 19986 |
| 64k | 21.8 | — | 2.8 | 0.0 | 19984 |

### `davidau-fable`

- **Artifact:** `DavidAU-TurboFCFusion-Qwen3.8-27B-Q4_K_M.gguf` (prism llama.cpp CUDA)
- **Flags:** `-ngl 99 -fa on -c 262144 -np 8 -ctk q5_1 -ctv q4_0` (per-slot 32768)

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 29.6 | 4.3 | 1.6 | 0.7 | 23722 |
| 16k | 0.0 | — | — | — | 23720 |
| 32k | 0.0 | — | — | — | 23718 |
| 64k | 0.0 | — | — | — | 23710 |
| 128k | 0.0 | — | — | — | 23710 |
| 256k | 0.0 | — | — | — | 23710 |

### `fable5`

- **Artifact:** `Qwen3.8-27B-LoRA-IQ4_XS-MTP.gguf` (prism llama.cpp CUDA)
- **Flags:** `-ngl 99 -fa on -c 262144 -np 8 -ctk q5_1 -ctv q4_0` (per-slot 32768)

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 28.6 | 4.3 | 1.6 | 0.7 | 20934 |
| 16k | 0.0 | — | — | — | 20930 |
| 32k | 0.0 | — | — | — | 20930 |
| 64k | 0.0 | — | — | — | 20920 |
| 128k | 0.0 | — | — | — | 20920 |
| 256k | 0.0 | — | — | — | 20920 |

### `gguf-q4xs`

- **Artifact:** `Qwen3.8-27B-UD-IQ4_XS.gguf` (prism llama.cpp CUDA)
- **Flags:** q8_0 KV, `-c 262144 -np 8` (per-slot 32768), flash-attn

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 45.5 | 38.5 | 27.8 | 16.6 | 26410 |
| 16k | 41.4 | 23.9 | 12.1 | 5.8 | 26414 |
| 32k | 37.9 | — | 8.4 | 3.9 | 24360 |

### `humanlike`

- **Artifact:** `Humanlike-Qwen3.8-27B-IQ4_XS.gguf` (prism llama.cpp CUDA)
- **Flags:** `-ngl 99 -fa on -c 262144 -np 8 -ctk q5_1 -ctv q4_0` (per-slot 32768)

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 34.1 | 4.5 | 1.6 | 0.7 | 20944 |
| 16k | 0.0 | — | — | — | 20942 |
| 32k | 0.0 | — | — | — | 20940 |
| 64k | 0.0 | — | — | — | 20932 |
| 128k | 0.0 | — | — | — | 20932 |
| 256k | 0.0 | — | — | — | 20932 |

### `ninfer-061`

- **Artifact:** `/var/lib/ninfer/qwen3_8_27b.ninfer` (ninfer 0.6.1)
- **Flags:** ctx 65536, kv int8, spec=mtp draft 3

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 70.9 | 49.2 | 24.6 | 22.9 | 22630 |
| 16k | 67.5 | 30.8 | 31.2 | 30.1 | 22692 |
| 32k | 68.8 | — | 68.1 | 63.5 | 22734 |
| 64k | 66.2 | — | 66.3 | 61.2 | 22734 |
| 128k | 0.0 | — | — | — | 22732 |
| 256k | 0.0 | — | — | — | 22732 |

### `thinkingcap`

- **Artifact:** `ThinkingCap-Qwen3.8-27B-Q4_K_M.gguf` (prism llama.cpp CUDA)
- **Flags:** `-ngl 99 -fa on -c 262144 -np 8 -ctk q5_1 -ctv q4_0` (per-slot 32768)

| context | C1 | C2 | C4 | C8 | peak VRAM (MiB) |
|---|---|---|---|---|---|
| fresh | 31.1 | 4.4 | 1.6 | 0.7 | 22930 |
| 16k | 0.0 | — | — | — | 22938 |
| 32k | 0.0 | — | — | — | 22928 |
| 64k | 0.0 | — | — | — | 22904 |
| 128k | 0.0 | — | — | — | 22904 |
| 256k | 0.0 | — | — | — | 22904 |

## qwen3.6-35b-a3b

### `ashalliants-35b-mtp`

- **Artifact:** `qwen3_6_35b_a3b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=mtp, ctx 65536, rk4v4 KV, conc 3, host KV shim 2048 MiB, FALLBACK=off

| context | C1 | C2 | C3 | peak VRAM (MiB) |
|---|---|---|---|---|
| fresh | 341.5 | 338.4 | 335.7 | 21916 |
| 16k | 378.5 | 294.8 | 267.0 | 21916 |
| 32k | 333.7 | 277.0 | 248.8 | 21916 |
| 64k | 324.7 | 333.9 | 314.1 | 21916 |

### `ashalliants-35b-mtp-128k`

- **Artifact:** `qwen3_6_35b_a3b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=mtp, ctx 131072, rk4v4 KV, conc 2, host KV shim 2048 MiB, FALLBACK=off

| context | C1 | C2 | peak VRAM (MiB) |
|---|---|---|---|
| 128k | 269.3 | 266.8 | 22226 |

### `ashalliants-35b-mtp-256k`

- **Artifact:** `qwen3_6_35b_a3b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=mtp, ctx 262144, rk4v4 KV, conc 1, host KV shim 2048 MiB, FALLBACK=off

| context | C1 | peak VRAM (MiB) |
|---|---|---|
| 256k | 214.7 | 22922 |

### `ashalliants-35b-mtp-c4`

- **Artifact:** `qwen3_6_35b_a3b.ninfer` (ashalliants 0.15.0)
- **Flags:** spec=mtp, ctx 32768, rk4v4 KV, conc 4, host KV shim 2048 MiB, FALLBACK=off

| context | C4 | peak VRAM (MiB) |
|---|---|---|
| fresh | 326.4 | 21796 |
| 16k | 361.8 | 21796 |
| 32k | 339.4 | 21796 |

## Lane comparability

`swift-uncensored` runs the **mtp lane** (spec=mtp), not the tuned dflash2 profile of `ashalliants-df2`: the converted artifact is the 1124-object flavor — full MTP draft weights but no dflash2 draft weights (0 of the baseline's 56 dflash2-bound weights, 1.11 GiB) — so the dflash2 profile is structurally impossible and the engine rejects it. The apples-to-apples comparison is therefore **swift-uncensored vs `ashalliants-mtp`** (same binary, spec, and profile; abliterated weights are the only variable). Do not rank swift-uncensored against `ashalliants-df2`.

The 2026-10-10/11 variant arms (`swift15`, `huihui-abl`, `obliterated`) ran on the same **mtp lane** with `NINFER_MODEL` overrides of the same 0.15.0 binary, all achieving 20/20 cells: they are directly comparable to `ashalliants-mtp`/`swift-uncensored` and to each other — not to `ashalliants-df2`. The four GGUF-only arms (`thinkingcap`, `davidau-fable`, `humanlike`, `fable5`) ran on prism llama.cpp CUDA with `q5_1/q4_0` KV cache (fitting the 24 GB card); with `-c 262144 -np 8`, each slot gets 32k context, measuring fresh C1–C8 cells while deep contexts exceed single-slot bounds. `coder390` carried publisher tokenizer drift (resolved via stock resources), but its dequantized BF16 DFlash2 draft (20.44 GiB artifact) plus the 0.15.0 DFlash2 runtime reservation (6.01 GiB) exceeds the 24 GiB card capacity by 1.05 GiB; dropping vision is rejected by the engine config.
## Overflowed cells (retried once 2026-10-09; permanent rejections kept)

| engine | ctx | conc | reason |
|---|---|---|---|
| ashalliants-df2-32k | 32768 | C8 | Engine runtime reservation exceeds 3090 VRAM headroom (>6.77 GiB) |

## Per-model frontiers

### bonsai2-27b

| context | C1 | C2 | C4 | C8 |
|---|---|---|---|---|
| fresh | `ninfer-all-b2` 267.5 | `ninfer-all-b2` 194.0 | `q27-t3-solo` 115.4 | `q27-t3-solo` 115.7 |
| 16k | `ninfer-all-b2` 204.7 | `ninfer-all-b2` 100.3 | `q27-t3-solo` 88.1 | `q27-t3-solo` 88.1 |
| 32k | `ninfer-all-b2` 225.8 | — | `ninfer-all-b2` 199.8 | `ninfer-all-b2` 210.9 |
| 64k | `ninfer-all-b2` 197.9 | — | `q27-t3-solo` 53.6 | `ninfer-all-b2` 24.6 |
| 128k | `q27-t3-mtp` 34.1 | — | — | — |
| 256k | `q27-t3-mtp` 20.8 | — | — | — |

### qwen3.8-27b

| context | C1 | C2 | C4 | C6 | C8 |
|---|---|---|---|---|---|
| fresh | `ashalliants-df2` 154.5 | `ashalliants-df2` 160.3 | `ashalliants-df2` 162.0 | — | `ashalliants-df2` 158.3 |
| 16k | `ashalliants-df2` 150.3 | `ashalliants-df2` 141.3 | `ashalliants-df2` 144.6 | — | `ashalliants-df2` 143.8 |
| 32k | `ashalliants-df2-32k` 135.7 | `ashalliants-df2-32k` 132.5 | `ashalliants-df2-32k` 139.8 | `ashalliants-df2-32k` 138.8 | `ninfer-061` 63.5 |
| 64k | `ashalliants-df2-65k` 140.2 | `ashalliants-df2-65k` 121.2 | `ashalliants-df2-65k` 133.6 | `ashalliants-df2-65k-c6` 128.2 | `ninfer-061` 61.2 |
| 128k | `ashalliants-df2-128k` 111.3 | `ashalliants-016-df2-128k-c2` 119.4 | `ashalliants-df2-128k` 114.3 | — | — |
| 256k | `ashalliants-df2-256k` 99.5 | — | — | — | — |

### qwen3.6-35b-a3b

| context | C1 | C2 | C3 | C4 |
|---|---|---|---|---|
| fresh | `ashalliants-35b-mtp` 341.5 | `ashalliants-35b-mtp` 338.4 | `ashalliants-35b-mtp` 335.7 | `ashalliants-35b-mtp-c4` 326.4 |
| 16k | `ashalliants-35b-mtp` 378.5 | `ashalliants-35b-mtp` 294.8 | `ashalliants-35b-mtp` 267.0 | `ashalliants-35b-mtp-c4` 361.8 |
| 32k | `ashalliants-35b-mtp` 333.7 | `ashalliants-35b-mtp` 277.0 | `ashalliants-35b-mtp` 248.8 | `ashalliants-35b-mtp-c4` 339.4 |
| 64k | `ashalliants-35b-mtp` 324.7 | `ashalliants-35b-mtp` 333.9 | `ashalliants-35b-mtp` 314.1 | — |
| 128k | `ashalliants-35b-mtp-128k` 269.3 | `ashalliants-35b-mtp-128k` 266.8 | — | — |
| 256k | `ashalliants-35b-mtp-256k` 214.7 | — | — | — |

## Winner

- **bonsai2-27b**: peak `ninfer-all-b2` 267.5 tok/s per-agent; at high parallelism×deep ctx — C4 × 64k: `q27-t3-solo` 53.6 tok/s vs `ninfer-all-b2` 42.7.
- **qwen3.8-27b**: peak `ashalliants-df2` 162.0 tok/s per-agent; at high parallelism×deep ctx — C4 × 128k: `ashalliants-df2-128k` 114.3 tok/s vs `ashalliants-mtp-128k` 85.1.
- **qwen3.6-35b-a3b**: peak `ashalliants-35b-mtp` 378.5 tok/s per-agent; at high parallelism×deep ctx — C4 × 32k: only `ashalliants-35b-mtp-c4` measured (339.4 tok/s).

qwen3.8-27b variants on the ashalliants engine (shared mtp lane) — per-agent decode tok/s (Z = tok/s up = faster, X = context, Y = parallelism k):

![winner surface](engines-2026-10/results/surf3d_winner.png)

## Reproduce

```bash
cd benchmarks/engines-2026-10
python3 run_sweep.py --stage screening            # fresh+16K, C1-C8
python3 run_sweep.py --stage long                 # survivors, 32K-256K
.venv/bin/python analyze.py                       # CSV + 3D surfaces
.venv/bin/python report.py                        # this file
```

## CPU-only host: HP ProBook 450 G3 (2026-11-08)

i7-6500U (Skylake, 2C/4T, AVX2+FMA, no AVX-512), 7.7 GiB RAM, powersave governor @2.5 GHz.
`llama.cpp` = nixpkgs `llama-cpp` (BLAS/netlib backend, b64739e). `bitnet.cpp` = source build
at `~/src/BitNet` on the ProBook (x86 TL2 OFF, i2_s), model converted via
`convert-hf-to-gguf-bitnet.py --outtype i2_s` (uses the model's own `weight_scale`; the
setup_env f32→llama-quantize route produced garbage output — its C `quantize_i2_s` packs
linearly while the GEMM kernel expects the 128-block interleaved layout, and it re-derives
scale as first-nonzero-abs instead of the trained one).

Metric: `llama-bench`, pp128 / tg64 tok/s, greedy, single request.

| model | engine | t1 pp/tg | t2 pp/tg | t4 pp/tg |
|---|---|---|---|---|
| BitNet-b1.58-2B-4T (i2_s, 1.10 GiB) | bitnet.cpp | 23.4 / 8.1 | 46.4 / 14.3 | 51.3 / 17.5 |
| Qwen3-1.7B Q4_K_M (1.19 GiB) | llama.cpp | 15.6 / 1.0 | 21.3 / 2.0 | 22.9 / 2.1 |
| LFM2-1.2B Q4_K_M (695 MiB) | llama.cpp | 31.3 / 1.7 | 38.4 / 3.3 | 39.7 / 3.4 |

BitNet i2_s decode is ~8x faster than Qwen3-1.7B Q4_K_M at equal footprint on this CPU
(packed 2-bit ternary weights → ~4x less memory bandwidth per weight plus the BitNet LUT
kernels). LFM2 prefill beats BitNet's at t1 (conv-state arch), but BitNet dominates tg.

Setup notes (ProBook):
- BitNet build needs `nix shell nixpkgs#cmake clang gnumake` + `~/venv-bitnet` (torch needs
  `stdenv.cc.cc.lib` on `LD_LIBRARY_PATH`); UI assets must be pre-extracted into
  `3rdparty/llama.cpp/tools/ui/dist` — the HF-bucket build-time download fails offline and
  the pinned submodule's `llama-ui-embed` additionally requires a `loading.html` that no
  bucket version ships (synthesize a minimal one).
- `llama-cli -no-cnv` is gone in this submodule: use `llama-completion --jinja`.
- nixpkgs llama.cpp ships the netlib reference BLAS; `LD_PRELOAD`ing OpenBLAS did not
  change tg (decode is bandwidth-bound, not GEMM-bound at this size).
