# ninfer (RTX 3090 engines) — Qwen3.8-27B + Ternary Bonsai 2 27B on the
# ashalliants/ninfer-3090 upstream + Inkling-2-Mini on ninfer-all 2026-12-05.2
# (the looped inkling2_loop architecture exists only in the ninfer-all
# line, release 2026-11-21.3)
#
# 2026-12-03 UPSTREAM SWAP (user directive: "use ashalliant's ninfer-3090
# instead of NTDuck's"): flake input repointed NTDuck/ninfer-3090 ->
# ashalliants/ninfer-3090 v0.22.0-rtx3090 (3229fcfe). The fork was
# 0-behind/7-ahead of upstream and its only delta (35B-A3B
# kMaximumConcurrency 8->64) serves no unit here — every unit pins C4/C8,
# within upstream's 27B 1-8 limit. Pre-swap parity checks: all six units
# set NINFER_SPEC explicitly (dflash2 x2, mtp x4 — upstream's tuned
# dflash2 default is locked out); run.sh/download-model.sh/profiles/
# byte-identical between 3229fcfe and master beed6429; env passthrough
# contract unchanged (NINFER_MODEL override after key validation,
# NINFER_HOT_EMBEDDING_ROWS/NINFER_MODEL_ID/NINFER_DEVICE_STATE_SLOTS in
# the passthrough lists; the hostkv shim still clamps the tuned profile's
# --host-context-mib 8192 to 0). Shapes/SWEEPS below were measured on
# a9e541485 — fork base ff334f836 is 28 commits before 3229fcfe, so tps/
# peak numbers are advisory until a re-sweep (perf commits in between
# touched context-cache, grammar compile and ternary paths).
#
# 2026-11-28 ENGINE SWAP: the ashalliant v0.15.0/v0.17.2 release-tarball
# engines were replaced by the NTDuck/ninfer-3090 fork (upstream
# v0.21.0 + max-concurrency 8->64 in the qwen3_5 runtime; also serves
# ternary bonsai2 via the same runtime), rev d4acf226b2fbf05e757b6934
# 382acbeb81f7fd94, user directive, flake input `ninfer-3090`. The six
# non-inkling units now run the fork's run.sh + profiles from one
# engine root (ninferRootFork); the inkling unit stays on ninferRootAll
# byte-identical. The SHAPES array + ninferShapeTable rows below carry
# the 2026-11-30/12-01 fork granular sweep (engine
# fork-0.21.0-rtx3090-a9e541485, after the d4acf226→a9e541485 re-rebase
# picked up upstream #671's dense C>8 refusal); all Qwen units run
# one champion shape each (defaults 4x65536 dense / 8x65536 MTP).
# DFlash2 server, added 2026-10-09 from the engines-2026-10 benchmark:
# the Qwen-arm winner on BOTH criteria — peak 162.7 tok/s per-agent
# (fresh C1) and high-parallelism x deep-ctx (C6x65k 769.4 agg tok/s,
# 128.2 per-lane) — vs resident ninfer-061 (Don-Chad v0.6.1, MTP3 int8:
# 68.8 peak, best agg 168.7 at C8x32k, 3-7x slower overall).
#
# 2026-10-12 UPDATE: switched from C8x16k (1073.1 agg tok/s, but capped
# at 16k context) to C6x65k (769.4 agg tok/s, full 65k context). The
# C8x65k config OOMs (7.98 GiB runtime > 6.78 GiB available on 24 GiB
# card with 17 GiB weights). C6x65k fits and provides 3.6x more
# throughput than the previous C4x65k winner (214.5 agg tok/s).
#
#
# 2026-10-15 EVALUATION: v0.16.0 was benchmarked against v0.15.0 on the 3090.
# The v0.16.0 context cache engine rewrite (#214) increases per-lane runtime
# reservation: C6x65k OOMs (8.57 GiB > 6.78 GiB available), C8x16k OOMs (8.22 GiB),
# and C4x128k OOMs (7.59 GiB). v0.16.0 caps out at C4x65k (500.0 agg tok/s).
# v0.15.0 C6x65k (769.4 agg tok/s) strictly dominates v0.16.0 on Pareto-optimal
# parallelism x context (+50% concurrency, +54% throughput). Production stays
# on v0.15.0 C6x65k; the v0.16.0 stage under ~/models was DELETED 2026-11-12
# (home-dir model-artifact ban, see skill ninfer-model-quant-and-deploy §0)
# — v0.16.0 was Pareto-dominated and never promoted.
# 2026-11-07 MIGRATION TO NIX STORE: The engine distribution and pinned
# model artifacts are packaged as idiomatic Nix store derivations
# (fetchzip for release binaries, fetchurl for .ninfer weights, and
# runCommand wrapper). Units use ProtectHome=true and run strictly
# against store paths.
#
# DO NOT download .ninfer weights / engine tarballs into ~/models (or
# anywhere in $HOME) when adding or updating models here: the store
# derivations above ARE the canonical copies, hash-pinned from
# upstream SHA256SUMS/HF LFS. A stray copy on disk is invisible to
# this config (units run with ProtectHome=true) and only wastes ~10-14
# GiB per file; scratch downloads during probing were deleted
# 2026-11-11 (~/models/ninfer-new — contents hash-verified against the
# pins, then removed). To add a model: fetch it once to compute the
# hash, pin it in a fetchurl here, and delete the scratch copy.
#
# 2026-11-11 VRAM SHAPE SWEEP (live nvidia-smi peaks, engine alone +
# ~150 MiB desktop, v0.15.0, no host-RAM KV): max concurrency per
# context — dflash2: 8x16k 21150 MiB, 7x32k 21144 (C8 OOMs: 6.41 GiB
# runtime vs 6.31 free), 6x65k 21462 (C7 OOMs), 4x128k 22000 (C5
# OOMs), 1x262k 23364 (C2 OOMs). turbo/mtp3: 8x16k 19562, 8x32k 19860,
# 8x65k 20454, 8x128k 21644, 5x262k 23526 (C6 OOMs). mtp3 draft state
# is ~1.6 GiB cheaper than dflash2's K=7, so turbo holds C8 to 128k.
# 2026-11-13 RE-SWEEP (v0.17.2, same method, +tps): confirms the
# ladder (peaks within ±20 MiB; bonsai2 C8x262k 14168) and adds
# per-agent decode tps to every SHAPES row + the `ninfer list` table.
# Ternary-Bonsai-2-27B-Heretic-Abliterated measured directly this time (no sibling
# bound). `ninfer list` shows these as the {C}x{ctx}(tps) column;
# `ninfer switch
# --context <ctx>` writes a per-unit EnvironmentFile override
# (/var/lib/ninfer/shape-<unit>.env) consumed by all units; state
# persists across reboots (ninfer-restore.service re-starts the
# active model at boot).
#
# WHY run.sh + the hostkv shim: the vendor launcher pins the tuned
# profile (--spec, draft count, --kv-dtype rk4v4, --vision-residency
# overlay, --prefill-chunk) and, since 0.21.0, fits the context to free
# VRAM on a busy card. Memory flags: the 0.15.0 engine hardcoded
# --host-kv-mib 8192 (8 GiB pinned host RAM) which systemd-oomd-killed
# this 15 GiB host on 2026-10-08 (94.4% pressure). The fork's run.sh
# passes --host-context-mib 8192 instead (same 8 GiB pin, new flag
# name); NINFER_SERVER points at ninfer-serve (the hostkv-shim-fork,
# see derivation above) which clamps it to 0 — everything on card.
# MemoryHigh/Max below are the second belt: spill beyond the clamp
# throttles at 10G instead of reaching oomd.
#
# VRAM ARBITRATION (24.5 GiB card, single resource): ninfer is the
# Qwen3.8 winner (23.3 GiB peak with weights+KV, measured), bonsai2
# 14.2 GiB worst case (2026-11-11 measured sweep on engine v0.17.2,
# C8x262k). All three daemons declare symmetric Conflicts — starting
# any stops the others natively.
#
# PORT (2026-10-12): the den module system does NOT support top-level
# `options` (it wraps values in aspect objects, so `den.aspects.X.port`
# returns an aspect object, not the raw value). The port is exposed as a
# let-binding `ninferPort` here and referenced via `toString ninferPort` in
# the unit's Environment + firewall rules. Remote hosts (dell) duplicate
# the value with a sync comment — cross-host option references aren't
# reliable in the den module system.
# `inputs` is destructured at the aspect level (firefox.nix pattern):
# the fork engine package comes from the ninfer-3090 flake input.
{
  den,
  inputs,
  ...
}: {
  den.aspects.lenovo-legion-16iah7h-PF3XJ8SP = {
    # HOMELAB-ONLY (3090 specialisation pattern, see ninfer.nix header):
    # the unit + wrapper exist only inside specialisation.homelab.
    nixos = {
      pkgs,
      lib,
      ...
    }: let
      # Idiomatic Nix store derivations for pinned model artifacts +
      # the ninfer-3090 engine (NTDuck fork 2026-11-28; upstream
      # ashalliants v0.22.0 since 2026-12-03 — see header entries).
      # Hostkv shim. 0.21.0+ has NO --host-kv-mib flag (unknown-flag
      # rejection), so only --host-context-mib needs neutralizing: 0 = keep
      # everything on the card. run.sh (fork and upstream alike) passes
      # --host-context-mib 8192 by default on tuned profiles (NINFER_HOST_
      # CONTEXT_MIB) — 8 GiB of pinned host RAM, the same shape that
      # systemd-oomd-killed this 15 GiB host on 2026-10-08 (94.4%
      # pressure, via the older --host-kv-mib default); the shim strips
      # --host-kv-mib if ever seen and clamps --host-context-mib to 0.
      # MemoryHigh/Max on the units are the second belt.
      ninferServeHostkvShimFork = pkgs.writeShellScript "ninfer-serve.hostkv-shim-fork" ''
        set -euo pipefail
        out=()
        while (($#)); do
          if [[ "$1" == "--host-kv-mib" ]]; then
            # Flag does not exist in 0.21.0; dropped rather than passed.
            shift 2
          elif [[ "$1" == "--host-context-mib" ]]; then
            out+=(--host-context-mib 0)
            shift 2
          else
            out+=("$1")
            shift
          fi
        done
        if [[ -n "''${NINFER_MODEL_ID:-}" ]]; then
          out+=(--model-id "$NINFER_MODEL_ID")
        fi
        exec "$(dirname "$0")/ninfer-serve.real" "''${out[@]}"
      '';

      ninferQwen38Model = pkgs.fetchurl {
        url = "https://huggingface.co/WarlaxZ/Qwen3.8-27B-NInfer-3090/resolve/d47f2732d369acaec76dc44228f67c72b081df2f/qwen3_8_27b.ninfer";
        hash = "sha256-fyoAhqBx7pMsZhBuFVLRGKhc/sjd7xPGelTNZKuzlwY=";
        curlOptsList = ["--http1.1"];
      };

      # Upstream HF artifact is still NInfer v2 (nixinfer-serve 0.15.0
      # refuses it); converted to v3 in ninferTurboModel below.
      ninferTurboModelV2 = pkgs.fetchurl {
        url = "https://huggingface.co/amynporb/Qwen3.8-27B-TURBO-NInfer/resolve/main/qwen38_turbo_sm86.ninfer";
        hash = "sha256-/4LLBv22ph2Vd4+CmcdPO55HTgSHURoVO0LwepXlmuE=";
        curlOptsList = ["--http1.1"];
      };

      # v3 conversion of the upstream v2 artifact. The upgrade tool's
      # header identity is pinned (see tools/upgrade script) so
      # this build is deterministic and byte-identical to the locally
      # verified artifact (sha256 794fbbac...).
      ninferTurboModel =
        pkgs.runCommand "qwen38_turbo_sm86-v3.ninfer"
        {
          nativeBuildInputs = [pkgs.python3];
        }
        ''
          cp -r ${./tools} ./ninfer-tools
          python3 ./ninfer-tools/upgrade_ninfer_v2_to_v3.py \
            ${ninferTurboModelV2} $out
        '';

      # 2026-11-21 INKLING-2-MINI ENGINE: third distribution —
      # iamwavecut/ninfer-all, the consolidation of the Neroued ->
      # Don-Chad -> ashalliants lineage 0.15.0/0.17.2 came from.
      # v0.17.2 refuses the looped inkling2_loop architecture; support
      # landed in ninfer-all release 2026-11-21.3.
      # Debian 13 (glibc 2.41) build that SHIPS its CUDA runtime under
      # backends/cuda13 — the prism-llamacpp pin is NOT needed for this
      # engine; glibc, libstdc++, libz and libcurl stay dynamic (host
      # 26.05 glibc >= the build host's 2.41; the unit's LD pins carry
      # the rest).
      # 2026-11-22: pinned 2026-11-21.4 (bd8195f42e87) was DELETED
      # upstream, breaking every rebuild with 404s; re-pinned to
      # 2026-11-22.5 (719119a271ed), split volumes, cat|tar reassembly.
      # 2026-11-24: re-pinned to 2026-11-23.8 (982ad2afa080) — SINGLE
      # volume now (fetchurl one part, plain tar -xz). Inkling2 decode
      # + verification attention and prompt near/far fields moved to
      # tensor cores; measured on this card against the same artifact
      # (local sweep 2026-11-24, /tmp/inking-sweep2 + repo archive):
      # C1 decode 93->120 @58k, 69->92 @115k, 51->72 @230k, 46.5->63
      # @288k; C2 aggregate 110->137 @65k, 94->128 @131k; prefill
      # +50% across the ladder. Text identical (explicit roundings).
      # 2026-12-04: release 2026-11-23.8 DELETED upstream (recurring
      # pattern, see 2026-11-22 note) — re-pinned to 2026-12-03.2
      # (5e19e3d50f57), same single-part cuda13.4-sm75-80-86-89-120a
      # package shape; hash from the release's SHA256SUMS manifest.
      # 2026-12-05: 2026-12-03.2 deleted upstream hours later —
      # re-pinned to 2026-12-05.2 (3dc64a751a99), same single-part
      # shape; hash from the release's SHA256SUMS manifest. NOT
      # benchmarked yet (commit moved 5e19e3d50f57 → 3dc64a751a99) —
      # rerun the inking ladder before trusting the numbers above on
      # this build.
      # 2026-12-09: 2026-12-05.2 deleted upstream (404 on rebuild) —
      # re-pinned to 2026-12-08.3 (051c2646fbe1), same single-part
      # shape; hash from the release's SHA256SUMS manifest.
      # 2026-12-10: 2026-12-08.3 deleted upstream (404 on rebuild,
      # same day pattern continues) — re-pinned to 2026-12-10.1
      # (0d4225d0dde0), same single-part shape; hash from the
      # release's SHA256SUMS manifest. 2026-12-10.1 deleted within
      # hours (404 on rebuild) — re-pinned to 2026-12-10.3
      # (7289f10a1a67), same single-part shape; hash from the
      # release's SHA256SUMS manifest. NOT benchmarked — rerun the
      # inking ladder before trusting the numbers above on this
      # build.
      ninferAllTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/2026-12-13.2/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-218ea01421bf.tar.gz.001";
        hash = "sha256-UYHzzjLbdE/+3ryzzhBSH+yhIn+OvFjnPqv9tcvjDJQ=";
      };

      ninferRootAll = pkgs.runCommand "ninfer-all-cuda13.4-218ea01421bf" {} ''
        tar -xzf ${ninferAllTarball}
        d=''$(ls -d ninfer-linux-x64-cuda13.4-* | head -1)
        cd "''$d"
        # Inner integrity sheet shipped inside the archive.
        sha256sum -c SHA256SUMS.txt --quiet
        cp -r . $out/
        # Archive layout: executables at the extracted root, backends/
        # + help/ beside them (release-archive-linux.md); per-arch
        # bin/<build>/ staging is the docker-image layout, not this
        # tarball's.
        test -x $out/ninfer-serve || { ls -la $out; exit 1; }
        mkdir -p $out/models
        ln -s ${ninferQwen4NgramBF16} $out/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer
        ln -s ${ninferQwen4Iq3sModel} $out/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-ninfer-v3.ninfer
        ln -s ${ninferQwen4Iq2sModel} $out/models/Qwen4-35B-A3B-GSQ-RCO-IQ2_S-ninfer-v3.ninfer
        ln -s ${ninferQwen4Iq3xxsUncensoredModel} $out/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer
        ln -s ${ninferQwen4LoopAdapter} $out/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer
      '';

      # Ternary Bonsai 2 27B: 2.125-bit quant of Qwen3.8-27B, 9.52 GB
      # (6.7 GiB weights). Manifest hash from the release README
      # (WarlaxZ/Ternary-Bonsai-2-27B-NInfer-3090, verified locally with
      # sha256sum before packaging).
      # 2026-11-11 CODER390: the ORIGINAL pin (nerkyor's GGUF-NInfer
      # Q3LynnStyle-Q8MTP, sha256 815241ba...) was rejected — its 263
      # K-quant tensors use layout "gguf_blocks_v1", which no ninfer
      # release implements (0.17.2: "weight/000130: unknown tensor
      # layout"). Same day, RE-CONVERTED from the official HF BF16
      # (see coder390Artifact + conversion-assessment.md); the new
      # artifact uses the dense recipe and loads natively. Failure
      # ladder + findings for the rejected artifact remain in
      # benchmarks/engines-2026-10/results/sweep-coder390-2026-11-11.log
      ninferBonsai2Model = pkgs.fetchurl {
        url = "https://huggingface.co/WarlaxZ/Ternary-Bonsai-2-27B-NInfer-3090/resolve/983a9be22f3623f3a2799655741d2a92db86d37d/bonsai2_27b.ninfer";
        hash = "sha256-l1Emd01+H5/6NrZUwKb8DbQsdzuk3V8RlqndxqRtRjQ=";
        curlOptsList = ["--http1.1"];
      };

      # Ternary Bonsai 2 27B Heretic (abliterated): same 9.52 GB v3
      # container, recipe bonsai2_27b_ternary (provenance in the
      # manifest: converter ninfer-v3; Heretic LoRA baked into the
      # ternary codes from Ternary-Bonsai-2-27B-Uncensored-Heretic,
      # 34/851 matrices touched). Manifest audited 2026-11-11: zero
      # gguf_blocks_v1 tensors; format/layout set matches the
      # known-good bonsai2 artifact (t2_g128_fp16 etc., layouts
      # contiguous_le_v1/row_split_k128_v1) whose strings exist in the
      # 0.17.2 binary — 0.15.0 lacks t2_g128_fp16 and will refuse it.
      # Hash = HF LFS oid, agreeing with the repo's SHA256SUMS.
      # Serving: same shapes as Ternary-Bonsai-2-27B (kv rk4v4, NOT the
      # README's 5090-only rk4v4-e8); C8x262144 measured 14.2 GiB
      # peak for the sibling artifact.
      ninferBonsai2HereticModel = pkgs.fetchurl {
        url = "https://huggingface.co/emiltsoi/Ternary-Bonsai-2-27B-Uncensored-Heretic-NInfer/resolve/main/Ternary-Bonsai-2-27B-Heretic-ninfer.ninfer";
        hash = "sha256-mflPRL7UiJK3xeHE3INJ4NuLS0TSvYrXzUOM/Bgd4v0=";
        curlOptsList = ["--http1.1"];
      };

      # Inkling-2-Mini (thinkingmachines, 2026-11-20): looped MoE,
      # 26.4B total / 3.4B active (5.4B effective across the 3 core
      # passes; 24 stored layers run as 48 visits). WaveCut's
      # UD-IQ4_XS v3 artifact is the ninfer-all reference recipe:
      # Unsloth UD-IQ4_XS GGUF blocks byte-exact + Q8_0 vision tower
      # + DSpark drafter bundled. 16,494,910,976 bytes; hash = HF LFS
      # oid. 0.15.0/0.17.2 CANNOT read this container — the Inkling 2
      # family exists only in the ninfer-all line.
      # 2026-11-23 measured ladder (boot `capacity` line + 58-90%-ctx
      # long-prompt decode, 2 waves): KV dtype is mxfp8 (engine default
      # for Inkling 2, 20.7 KiB/token measured), NOT F16-only as
      # previously claimed here; --max-context is a plain per-request
      # ceiling (model trains at 1,048,576; 1M KV ≈ 20.7 GiB — beyond
      # this card). C1x327680 boots (runtime 7.29 GiB, free 290 MiB);
      # C2x65k aggregate 109.6 t/s vs 93 drafted single-lane, but
      # DSpark drafts only at C1 ("for one decoding request") and the
      # CLI's shape validation accepts one concurrency per context, so
      # the table below keeps the C1 ladder. Decode falls ~26% per
      # context doubling: 93 @58k → 69 @115k → 51 @230k.
      ninferInklingModel = pkgs.fetchurl {
        url = "https://huggingface.co/WaveCut/Inkling-2-Mini-UD-IQ4_XS-NInfer-v3/resolve/50d6ad60cfcd170633ead778e3a09958fc1e7887/Inkling-2-Mini-UD-IQ4_XS-ninfer-v3.ninfer";
        hash = "sha256-pKG7+9wRUM7MnfK8Eq6HwHYzC/+BV54kPnh1EVMpu1Q=";
        curlOptsList = ["--http1.1"];
      };

      # Inkling-2-Mini ABLITERATED graft adapter (2026-11-30 user request):
      # satellitedown/Inkling-2-Mini-abliterated-ingine per-visit ablation
      # file, loaded by the inkling-abliterated unit via `--graft
      # abliterated=<file> --default-graft abliterated` (fork serving.md
      # "Inkling-2 uncensoring adapters"). <1 MiB device memory; applies
      # one direction per attention/MLP write, FP32. C1-ONLY: the engine
      # refuses `--max-concurrency` above 1 together with --graft
      # (serving.md:2802) — the variant's shape table is C1 at every ctx.
      ninferInklingAblAdapter = pkgs.fetchurl {
        url = "https://huggingface.co/satellitedown/Inkling-2-Mini-abliterated-ingine/resolve/main/inkling-2-mini-abliterated.safetensors";
        hash = "sha256-RWhvEUVMmMnjk6rEEpaV0MK4bpAyfn9hQh7/RwvA3Lk=";
        curlOptsList = ["--http1.1"];
      };

      # 2026-12-07 QWEN4-35B-A3B (user request, engine v0.24.0-rtx3090):
      # Unsloth UD-IQ4_XS converted by upstream (WarlaxZ/
      # Qwen4-35B-A3B-UD-IQ4_XS-NInfer-3090 @ c4a9e5e0, recipe
      # qwen4_exp_gguf; pinned by upstream download-model.sh) —
      # 19.5 GiB model + 10.9 GiB n-gram volume (bound by id — the
      # server refuses any other volume; ngram sha256 49ed1369...).
      # IQ4_XS: every routed expert fits in the 3090's VRAM (upstream
      # 551f8c51) so NO host-RAM expert residency. MTP drafter bundled,
      # NO vision tower (text only), INT8 KV only. The n-gram volume
      # stays disk-streamed from the NVMe store path (15 GiB box: keep
      # --ngram-ram-mib 0). Hashes = upstream download-model.sh pins;
      # verified at ingest.
      ninferQwen4Model = pkgs.fetchurl {
        url = "https://huggingface.co/WarlaxZ/Qwen4-35B-A3B-UD-IQ4_XS-NInfer-3090/resolve/c4a9e5e06fd93c8802c24879b4460f4a8704fa71/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer";
        hash = "sha256-PmWQwu6DQPKR0lHg86NTAAdshcusEdMLuf4qx8VFyzI=";
        curlOptsList = ["--http1.1"];
      };
      ninferQwen4Ngram = pkgs.fetchurl {
        url = "https://huggingface.co/WarlaxZ/Qwen4-35B-A3B-UD-IQ4_XS-NInfer-3090/resolve/c4a9e5e06fd93c8802c24879b4460f4a8704fa71/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram";
        hash = "sha256-Se0TadfIIi5nGOH60EbUKoG0pefj8qYpR7rO6RhPsBc=";
        curlOptsList = ["--http1.1"];
      };

      # 2026-12-13 WaveCut Qwen4-35B-A3B variants for ninfer-all (BF16 n-gram
      # table shared across all GSQ-RCO builds + loop adapter overlay).
      fetchHf = repo: rev: file: hash:
        pkgs.fetchurl {
          url = "https://huggingface.co/${repo}/resolve/${rev}/${file}";
          inherit hash;
          curlOptsList = ["--http1.1"];
        };
      ninferQwen4NgramBF16 = fetchHf "WaveCut/Qwen4-35B-A3B-ngram-table-NInfer-v3" "92204f96be61cf515011bebe002f70685f4e0f5c" "Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer" "sha256-La6CgpECiBUn1PhAEUZjjRIceEzb1iLddmHZpq49XHs=";
      ninferQwen4Iq3sModel = fetchHf "WaveCut/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-NInfer-v3" "799127102b49e16eba9664db284492170fbde960" "Qwen4-35B-A3B-GSQ-RCO-IQ3_S-ninfer-v3.ninfer" "sha256-ohnWvBYv/xNdCcD3/AlYN38kttUJWwcdA8h7gymblNs=";
      ninferQwen4Iq2sModel = fetchHf "WaveCut/Qwen4-35B-A3B-GSQ-RCO-IQ2_S-NInfer-v3" "23e57abff7889edc8f077766549785e806778590" "Qwen4-35B-A3B-GSQ-RCO-IQ2_S-ninfer-v3.ninfer" "sha256-3LcIvc2MY89NLZctYGWBhRgybqLZbWY75TXEuUBYT6E=";
      ninferQwen4Iq3xxsUncensoredModel = fetchHf "WaveCut/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-NInfer-v3" "fe397664f3117eb6dba881b054ac472056960390" "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer" "sha256-u8teszJhJ45ShUWxkwV+/o2OVC7aXJIQFb6nCJXJF2o=";
      ninferQwen4LoopAdapter = fetchHf "WaveCut/Looped-Qwen4-35B-A3B-Adapter-NInfer-v3" "5e13a90626745128c0ba05af38695dee8b14ed58" "Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer" "sha256-dLZ4rHtoNwV55zL0H3I53mDtVtbseArWcbEO9BmOOAc=";

      # 2026-11-11 QWEN3.8-27B-ABLITERATED: locally converted from
      # huihui-ai/Huihui-Qwen3.8-27B-abliterated (bf16, 18 shards) with
      # the ashalliants/ninfer-3090 tools/convert recipe qwen3_8_27b
      # (components text,vision,mtp + proposal; imatrix from WarlaxZ's
      # published qwen3_8_27b.imatrix.safetensors). Same pipeline as the
      # 2026-10-10 campaign's huihui_abl artifact. No public .ninfer
      # exists for this repo, and the 16.76 GB file CANNOT be store-
      # ingested by `nix store add-file` (in-RAM hashing; OOM-killed on
      # this 15 GiB box, 2026-11-11 and 2026-11-12 — see skill
      # ninfer-model-quant-and-deploy §0). Cutover 2026-11-12: ingested
      # via STREAMING fetchurl file:// (curl, 88 MiB memory peak) as a
      # systemd transient unit; the unit pins the verified store path.
      # Artifact has NO dflash2 component -> NINFER_SPEC=mtp (turbo-unit
      # shape), not dflash2 (dense lane).
      huihuiAblArtifact = "/nix/store/bl01zwxxdscz232ihpbcqgsxn0rzsknh-huihui_abl_qwen3_8_27b.ninfer";

      # Qwen3.8-27B-Coder390-EfficientThink (2026-11-13 re-conversion):
      # nerkyor HF BF16 -> tools/convert recipe qwen3_8_27b, components
      # text,vision,mtp,dflash2, imatrix from the abliterated coder390
      # sibling (documented substitution — conversion-assessment.md,
      # archived at benchmarks/engines-2026-10/ninfer-conversion/).
      # tokenizer.json + tokenizer_config.json overridden with the base
      # Qwen3.8-27B resources (--resource, per provenance v2/v3): the
      # source repo's own tokenizer uses \p{L}-without-\p{M} Split
      # regex the engine's Qwen reader rejects (2026-11-13 sweep
      # failure: every cell FATAL pre_tokenizer.Split). Same
      # streaming-store cutover as huihuiAblArtifact (18G file,
      # add-file OOMs this box; fetchurl file:// streams at ~88 MiB).
      coder390Artifact = "/nix/store/s9nxfh94rgzv0axmk7yzmz740gz0d3xb-coder390_qwen3_8_27b.ninfer";

      # Engine root (2026-11-28 swap to the NTDuck fork; 2026-12-03
      # repoint to upstream ashalliants v0.22.0 — see header): binaries
      # from the ninfer-3090 flake package (installs bin/ninfer +
      # bin/ninfer-serve with Nix RPATHs into its pinned nixpkgs
      # ffmpeg/cuda closure — only libcuda/libnvidia-ml need
      # /run/opengl-driver on LD_LIBRARY_PATH, so the units carry no
      # stale prism/ffmpeg/curl/nvidia-x11 store pins anymore), the
      # engine's run.sh + profiles copied to the release-root layout
      # (mirrors scripts/package-release.sh: run.sh, download-model.sh
      # and profiles/ sit beside ninfer-serve; run.sh resolves its own
      # dir and probes profiles/ beside itself, models/ in both the
      # checkout and archive layouts), and the EXISTING fetchurl model
      # pins symlinked into models/.
      ninferForkPkg = inputs.ninfer-3090.packages.${pkgs.stdenv.hostPlatform.system}.default;

      # Label tracks the flake-pinned engine rev (2026-12-08: upstream
      # ashalliants master 662bfb092 — was v0.24.0-rtx3090 tag 687dc24a,
      # a9616fd5 before that, itself a swap from the NTDuck fork
      # a9e541485; see flake.nix and the 2026-11-28 header entry for
      # the prior swaps).
      ninferRootFork = pkgs.runCommand "ninfer-upstream-0.25.0-rtx3090-97b7e5f1" {} ''
        mkdir -p $out/bin $out/models $out/profiles
        cp ${ninferForkPkg}/bin/ninfer $out/bin/ninfer
        cp ${ninferForkPkg}/bin/ninfer-serve $out/ninfer-serve.real
        chmod +x $out/bin/ninfer $out/ninfer-serve.real
        # Shim + binary at the ROOT, exactly the old roots' layout:
        # run.sh's own fallback looks for $script_dir/ninfer-serve and
        # the units point NINFER_SERVER there.
        cp ${ninferServeHostkvShimFork} $out/ninfer-serve.hostkv-shim-fork
        chmod +x $out/ninfer-serve.hostkv-shim-fork
        ln -s ninfer-serve.hostkv-shim-fork $out/ninfer-serve
        # Launchers + profiles at the release root (run.sh falls back
        # to $script_dir/ninfer-serve and $script_dir/profiles).
        cp ${inputs.ninfer-3090}/scripts/run.sh $out/run.sh
        chmod +x $out/run.sh
        cp ${inputs.ninfer-3090}/scripts/download-model.sh $out/download-model.sh
        cp ${inputs.ninfer-3090}/scripts/profiles/*.json $out/profiles/
        ln -s ${ninferQwen38Model} $out/models/qwen3_8_27b.ninfer
        ln -s ${ninferTurboModel} $out/models/qwen38_turbo_sm86.ninfer
        ln -s ${ninferBonsai2Model} $out/models/bonsai2_27b.ninfer
        ln -s ${ninferBonsai2HereticModel} $out/models/bonsai2_27b_heretic.ninfer
        # Qwen4-35B-A3B (2026-12-07 IQ4_XS same-day rework, engine
        # v0.24.0): the .ninfer + its BOUND n-gram volume beside it —
        # run.sh resolves the volume as NINFER_NGRAM_VOLUME or
        # <model-folder>/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram;
        # the server refuses a volume with a foreign id.
        ln -s ${ninferQwen4Model} $out/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer
        ln -s ${ninferQwen4Ngram} $out/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram
        # huihui_abl + coder390 artifacts NOT in the store: referenced
        # by literal path (see huihuiAblArtifact / coder390Artifact).
      '';
      # 2026-11-28 ENGINE SWAP: the old prism-llamacpp/ffmpeg-full/curl/
      # nvidia-x11/zstd LD pins are gone. The fork binaries are built by
      # its flake with Nix RPATHs into its own pinned nixpkgs closure
      # (ffmpeg_6-full, curl, etc.), so deps resolve from the binaries
      # themselves; only libcuda/libnvidia-ml are dlopened and come from
      # /run/opengl-driver (skill nixconf-nvidia-driver-mismatch-ninfer:
      # never pin nvidia-x11 store paths). Kept as a one-element list so
      # the unit LD_LIBRARY_PATH expressions stay structurally unchanged.
      ninferLibs = [
        "/run/opengl-driver/lib"
      ];

      # Port the ninfer-serve listens on. Single source of truth for
      # this host; remote hosts (dell) duplicate the value with a sync
      # comment in their models.yml.
      ninferPort = 8092;
      # Per-model measured shape table (conc x ctx), 2026-11-11/12 sweeps
      # — SINGLE SOURCE OF TRUTH: rendered into the CLI's SHAPES array
      # AND $out/share/ninfer/shapes.conf, which the shell completions
      # read so `ninfer switch <model> <TAB>` offers only the shapes
      # valid for THAT model (no dual maintenance). Keep in sync with
      # do_switch's validation (shape_for_ctx) — both consume this list.
      # Format: "model-id|C1xCTX1k(tps),C2xCTX2k(tps),..." — ctx in
      # k-notation (k = floor(ctx/1000): 65536 -> 65k, 262144 -> 262k);
      # parens omitted when tps is 0. These tokens feed shell
      # completions; user input resolves k against this same table
      # (accepts raw and k forms). 2026-11-30: full measured ladders —
      # several C values per ctx are listed.
      ninferShapeTable = [
        "qwen3.8-27b|8x16k,6x32k,4x65k,3x131k"
        # turbo/abliterated: 2026-12-01 fork-sweep re-measure (engine
        # fork-0.21.0-rtx3090-a9e541485, MTP lane). Shapes unchanged from
        # 2026-11-11 (C8 through 131k, C5 262k for turbo; C8 everywhere for
        # abliterated); tps and peaks re-measured in the SHAPES rows below.
        "qwen3.8-27b-turbo|8x16k,8x32k,8x65k,8x131k,5x262k"
        # bonsai2 pair: 2026-12-01 fork-sweep ladders (engine
        # fork-0.21.0-rtx3090-a9e541485). Upstream #671 (af6f92d44, arrived
        # with the 11-30 re-rebase) refuses --max-concurrency >8 on DENSE
        # qwen3_5 models ("above 8 is for mixture-of-experts") — the old
        # C48..C12 ladder ran on the c830b1c9 one-off record-capacity-64
        # build and is unreachable now; C8 is the measured ceiling at every
        # ctx (JSON: benchmarks/engines-2026-10/results/
        # ninfer-granular-sweep-2026-11-30.json).
        "bonsai2-27b|8x16k,8x32k,8x65k,8x131k,8x262k"
        "bonsai2-27b-abliterated|8x16k,8x32k,8x65k,8x131k,8x262k"
        "inkling-2-mini|1x65k,1x131k,1x262k,1x327k"
        # inkling-2-mini-abliterated: C1-ONLY (engine refuses --max-concurrency
        # >1 with --graft; fork serving.md:2802). Rows are pre-sweep 2026-11-23.8
        # values RETAINED (units stay on ninferRootAll): the 2026-11-30 fork
        # sweep measured zero cells (base probe prompts 400 on the CUDA-13.4
        # build; abliterated graft JSON won't open — fork reconvert queued).
        "inkling-2-mini-abliterated|1x65k,1x131k,1x262k,1x327k"
        "qwen3.8-27b-abliterated|8x16k,8x32k,8x65k,8x131k,8x262k"
        # coder390: 2026-12-01 fork sweep — 262144 DEAD even at C1
        # (DFlash2 runtime reservation + KV outgrows the card), so the
        # 1x262k cell from 2026-11-13 is gone; 16k-131k re-measured.
        "qwen3.8-27b-coder390|8x16k,6x32k,4x65k,3x131k"
        # qwen4-35b-a3b: 2026-12-07 IQ4_XS sweep (engine a9616fd5, 13
        # cells, zero refusals — JSON: benchmarks/engines-2026-10/
        # results/ninfer-qwen4-iq4xs-2026-12-07.json). Every measured
        # shape holds; 131k C1 246 t/s closes the ladder. Per-agent
        # tps at C1 stays ~245-256 across the WHOLE ctx range (the
        # VRAM-resident expert bank removed the Q4_K_XL artifact's
        # 32k+ cliff); agg scales to 519 t/s at C8x16k.
        # 2026-12-08 full re-bench of 662bfb092 (see flake.nix
        # ninfer-3090; JSON: results/ninfer-qwen4-iq4xs-rebench-2026-12-08.json,
        # same protocol, 13/13 cells): 11/13 cells above baseline,
        # mean +2.9%; C2 cells +9.3..+9.7% (sm70 Q8_0 verify linears).
        # 32k recommendation moves 6x32k -> 4x32k: C4 435.2 now beats
        # C6 384.8 (baseline had C6 ahead by 0.5%); everywhere else the
        # champion C is unchanged.
        "qwen4-35b-a3b|8x16k,4x32k,4x65k,1x131k"
        "qwen4-35b-a3b-iq3s|8x16k,8x32k,6x65k,2x131k"
        "qwen4-35b-a3b-iq2s|8x16k,8x32k,8x65k,4x131k"
        "qwen4-35b-a3b-iq3xxs-uncensored|8x16k,8x32k,6x65k,2x131k"
      ];
      # `ninfer --version` strings. CLI release line + the engine
      # distributions packaged below — bump all together.
      # 2026-11-28: CLI bumped 1.2.0 -> 1.3.0 together with the engine
      # swap (v0.15.0/v0.17.2 tarballs -> the NTDuck fork, see header).
      ninferCliVersion = "1.3.0";
      # 2026-12-03: upstream swap NTDuck fork -> ashalliants/ninfer-3090
      # v0.22.0-rtx3090 (flake pin 3229fcfe). The previous
      # "fork-0.21.0-rtx3090-d4acf226" string was itself stale — the
      # 2026-12-01 re-rebase moved the flake pin to a9e541485 without
      # bumping this binding; both corrected together here.
      engineVersionFork = "upstream-0.25.0-rtx3090-97b7e5f1";
      engineVersionAll = "all-2026-12-13.2";
      # 2026-10-18: Native shell CLI. Fast (<5ms), minimal UI,
      # canonical IDs only (no aliases), <nil> unloader, and full shell completions.
      # 2026-10-31: Renamed ashalliant CLI to ninfer (clean cutover).
      # 2026-11-06: Replaced qwen3.8-27b-abliterated with qwen3.8-27b-turbo.
      # 2026-11-07: Removed qwen3.6 models; enhanced switch with responsive progress bar and milestone logging.
      # 2026-11-11: TUI removed; tabular list (ID/NAME/CONCURRENCYxCONTEXT,
      # alphabetical, <nil> last, bold ACTIVE row); positional
      # `switch <model-id> [C]x<ctx>` grammar
      # with only the 8x262144 champion shape; --version/-v.
      # 2026-11-12: per-model shape completions — `switch <model> <TAB>`
      # offers only THAT model's measured shapes, read from the shipped
      # share/ninfer/shapes.conf (ninferShapeTable = single source of
      # truth); zsh/bash/fish; verified functionally (bash live, zsh
      # extraction, fish 4.9.3).
      # 2026-11-30: `list` reworked to the measured-matrix layout (user
      # spec): MAX CONCURRENCY / THROUGHPUT (t/s) column groups over the
      # six canonical ctxs, `│` split, `─` rule with `┼`, `-` unmeasured
      # cells; <nil> row + ACTIVE: section dropped (`switch <nil>` usage
      # text unchanged). shapes_column kept for the do_switch "measured:"
      # error lines. Same day: SHAPES + ninferShapeTable filled with the
      # full 2026-11-30 fork ladder (bonsai2 13 cells x 4 ctxs + 262k
      # C32..C1; engine c830b1c9) and bonsai2's bare-switch default moved
      # 8x262144 -> 16x262144 (262k champion: 84.6 t/s). Later that day
      # (second user spec): full box borders (┌┐└┘/├┤), CONTEXT label row
      # under the header, │ separators between MODEL and both groups on
      # every line, left-aligned labels, `*` marker removed, and the
      # active model's LIVE running shape highlighted — conc cell =
      # /props total_slots, tps cell = the measured tok/s at that exact
      # (conc, ctx), '-' when unmeasured. Third pass: no MODEL title in
      # the header (the CONTEXT row carries the column title); bolding
      # is per-CELL only — bold on the active model's live
      # running-shape cells only, plain maxima cells, no reverse video
      # (no background whitening). 2026-12-07: dropped the underline and the
      # maxima bold — ONLY the current running shape's two cells are bold.
      # 2026-12-01: engine bump a9e541485 (fork series re-rebased onto
      # upstream ff334f836). Upstream #671 now refuses --max-concurrency
      # >8 on dense qwen3_5 models, so the 2026-11-30 C48..C12 bonsai2
      # ladder (c830b1c9 one-off build) is unreachable: table + SHAPES
      # re-filled from the 2026-12-01 granular sweep (C8 ceiling, fresh
      # tps/peaks), bonsai2's bare-switch default moved back
      # 16x262144 -> 8x262144.
      ninfer = pkgs.stdenv.mkDerivation {
        pname = "ninfer";
        version = "1.0.0";

        dontUnpack = true;

        installPhase = ''
                              runHook preInstall
                              mkdir -p $out/bin $out/share/zsh/site-functions $out/share/bash-completion/completions $out/share/fish/vendor_completions.d $out/share/ninfer

                              # Per-model shape table for the shell completions (single
                              # source of truth: ninferShapeTable above). One line per
                              # model: "model-id|C1xCTX1,C2xCTX2,...". The CLI's SHAPES
                              # array below carries ctx:conc:peak for validation; this
                              # file carries only the CxCTX tokens completions offer.
                              # Rendered at column 0: heredoc preserves the Nix source
                              # indentation, which would corrupt every row after the
                              # first (completions grep '^model|').
                              cat << 'SHAPESCONF' > $out/share/ninfer/shapes.conf
          ${lib.concatStringsSep "\n" ninferShapeTable}
          SHAPESCONF

                              cat << 'SCRIPT' > $out/bin/ninfer
          #!/usr/bin/env bash
          set -euo pipefail

          # Pass --no-ask-password to prevent hanging on polkit TTY prompts when non-interactive.
          SYSTEMCTL=( "${pkgs.systemd}/bin/systemctl" --no-ask-password )

          # Wait until unit $1 is FULLY stopped (inactive|failed). The old
          # `is-active --quiet` loop exited during 'deactivating' (rc 3 there),
          # reporting OK ~1s into a multi-second teardown (observed 2026-11-14:
          # 'server stopped' logged 11s after the premature OK).
          await_stopped() {
            local st
            while :; do
              st="$(${pkgs.systemd}/bin/systemctl show -p ActiveState --value "$1" 2>/dev/null || true)"
              case "$st" in
                inactive|failed|"") return 0 ;;
              esac
              sleep 0.1
            done
          }

          # Dump operational journal lines captured since cursor $1 for unit $2
          # (manager job messages, engine boot/INFO lines). Secondary to the CLI
          # contract lines (Stopping/Starting/OK) — dimmed on a TTY (ANSI 2),
          # plain when piped. Empty cursor or no new lines → nothing.
          dump_journal() {
            local cur="$1" svc="$2" out
            [ -n "$cur" ] || return 0
            out="$(${pkgs.systemd}/bin/journalctl -u "$svc" --after-cursor="$cur" -o cat --no-pager 2>/dev/null | grep -v '^$' || true)"
            [ -n "$out" ] || return 0
            if [ -t 1 ]; then
              printf '\033[2m%s\n\033[0m' "$out"
            else
              printf '%s\n' "$out"
            fi
          }

          MODELS=(
            "bonsai2-27b|Ternary-Bonsai-2-27B|bonsai2.service|${toString ninferPort}"
            "bonsai2-27b-abliterated|Ternary-Bonsai-2-27B-Heretic-Abliterated|bonsai2-abliterated.service|${toString ninferPort}"
            "inkling-2-mini|Inkling-2-Mini|ninfer-inkling.service|${toString ninferPort}"
            "inkling-2-mini-abliterated|Inkling-2-Mini-Abliterated-graft|ninfer-inkling-abliterated.service|${toString ninferPort}"
            "qwen3.8-27b|Qwen3.8-27B|ninfer-df2.service|${toString ninferPort}"
            "qwen3.8-27b-abliterated|Qwen3.8-27B-Huihui-Abliterated|ninfer-df2-abliterated.service|${toString ninferPort}"
            "qwen3.8-27b-coder390|Qwen3.8-27B-Coder390-EfficientThink-Opus5.5-GPT6Astra-Grok4.7-DSV4Pro-K3-SFT-RLOO-MTP-DFlash2|ninfer-df2-coder390.service|${toString ninferPort}"
            "qwen3.8-27b-turbo|Qwen3.8-27B-TURBO-Fable-Cold-Fusion-735-882-Heretic-Uncensored-NEO-CODER-MAX-MTP|ninfer-df2-turbo.service|${toString ninferPort}"
            "qwen4-35b-a3b|Qwen4-35B-A3B-UD-IQ4_XS-MTP|ninfer-qwen4.service|${toString ninferPort}"
            "qwen4-35b-a3b-iq3s|Qwen4-35B-A3B-GSQ-RCO-IQ3_S|ninfer-qwen4-iq3s.service|${toString ninferPort}"
            "qwen4-35b-a3b-iq2s|Qwen4-35B-A3B-GSQ-RCO-IQ2_S|ninfer-qwen4-iq2s.service|${toString ninferPort}"
            "qwen4-35b-a3b-iq3xxs-uncensored|Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored|ninfer-qwen4-iq3xxs-uncensored.service|${toString ninferPort}"
          )

          # Measured max concurrency per context on the RTX 3090 (2026-11-11,
          # engine v0.15.0, engine alone + ~150 MiB desktop, no host-RAM KV):
          # each "C x ctx : peak-MiB" triple is a live nvidia-smi peak; the
          # next concurrency up at the same context OOM'd at startup
          # (dflash2 C8x32k wanted 6.41 GiB runtime vs 6.31 free). dflash2
          # costs ~1.6 GiB more than turbo at the same shape (K=7 draft
          # state), so its table is strictly worse except 16k.
          # Format: model|ctx:conc:peak[:tps],ctx:conc:peak[:tps],... — tps is
          # per-agent decode tok/s (0/absent until the orchestrator injects it).
          # 2026-11-11 user request: each model pins ONE champion shape
          # (the full per-model tables live in the sweep logs); bonsai2
          # keeps only its max-context C8 cell.
          SHAPES=(
            # 2026-11-13 sweep (engine v0.17.2): tps = per-agent decode tok/s, median
            # of 2 reps at the pinned max-C shape for each ctx. C8 held at every ctx
            # for the bonsai2 pair (weights 9.5G -> big KV headroom).
            # qwen3.8-27b: 2026-12-01 rebench on the repaired fork engine
            # fork-0.21.0-rtx3090-a9e541485 (run 23:55-02:19, JSON cells are
            # final): C6x16k/32k, C4x65k, C3x131k; 262144 DEAD even at C1
            # (DFlash2 runtime reservation + KV outgrows the card). Same
            # ladder as the 11-30 first pass; tps slightly lower on reps.
            "qwen3.8-27b|16384:6:20727:124,32768:6:21007:114,65536:4:21049:110,131072:3:21891:91"
            # 2026-12-01 fork-sweep re-measure (engine fork-0.21.0-rtx3090-a9e541485):
            # tps = per-agent decode tok/s, median of 2 reps at the max-C shape
            # for each ctx (benchmarks/engines-2026-10/ninfer_granular_sweep.py,
            # results/ninfer-granular-sweep-2026-11-30.json). Shapes unchanged;
            # tps shifted vs 2026-11-13 (v0.15.0 engine) measurements.
            "qwen3.8-27b-turbo|16384:8:19578:142,32768:8:19876:128,65536:8:20470:103,131072:8:21660:93,262144:5:23538:74"
            # bonsai2 on the NTDuck fork (2026-12-01 sweep, engine
            # fork-0.21.0-rtx3090-a9e541485): C8 is the measured max at every
            # ctx — upstream #671 (af6f92d44, pulled in by the 11-30 re-rebase)
            # refuses --max-concurrency >8 on dense qwen3_5 models, so the old
            # C48..C12 ladder (c830b1c9 record-capacity-64 build) is unreachable.
            # tps = per-agent decode tok/s at C8 (median of 2 reps); peaks are
            # live nvidia-smi MiB. Raw data:
            # results/ninfer-granular-sweep-2026-11-30.json.
            "bonsai2-27b|16384:8:9706:214,32768:8:10004:171,65536:8:10598:144,131072:8:11788:115,262144:8:14168:76"
            # Ternary-Bonsai-2-27B-Heretic-Abliterated: 2026-12-01 fork sweep
            # re-measured the ladder (same 9.52 GB ternary container as
            # Ternary-Bonsai-2-27B, C8 held at every ctx; peaks track the
            # sibling, tps ~1-11% lower).
            "bonsai2-27b-abliterated|16384:8:9706:198,32768:8:10004:163,65536:8:10598:144,131072:8:11788:111,262144:8:14383:81"
            # Inkling-2-Mini: MEASURED 2026-11-24 local sweep on engine
            # all-2026-11-23.8 (boot peaks via nvidia-smi; tps = engine-reported
            # decode tok/s at ~90%-ctx long prompts, greedy, DSpark auto with
            # the plain-decode gate — drafts only at C1). C1 ladder up to 320k
            # (boot free 290 MiB); 320k decode measured 63.1 tok/s at a 288k-
            # token prompt (DSpark accepted 50% there). 512k needs ~10.4 GiB KV
            # alone (~11 GiB runtime vs ~8.7 GiB free) — projected boot failure,
            # not probed. The 65k row's tps is the 58k-filled value. Decode
            # falls ~24% per context doubling (120 @58k -> 92 @115k ->
            # 72 @230k -> 63 @288k). MEASURED 2026-11-24 on engine
            # all-2026-11-23.8: tensor-core attention lifted every cell +25-41%
            # over the 2026-11-22.5 engine (93/69/51/46.5); prefill +50-55%.
            # Raw ladder data: benchmarks/engines-2026-10/results/inkling2-2026-11-24/.
            "inkling-2-mini|65536:1:19364:120,131072:1:20676:92,262144:1:23300:72,327680:1:23854:63"
            # inkling-2-mini-abliterated (graft): C1-only; placeholder = base
            # peaks (graft adds <1 MiB device). The 2026-11-30 fork sweep
            # measured zero cells (graft adapter needs fork reconvert —
            # queued); values retained from 2026-11-23.8.
            "inkling-2-mini-abliterated|65536:1:19364:120,131072:1:20676:92,262144:1:23300:72,327680:1:23854:63"
            # Qwen3.8-27B-Huihui-Abliterated: huihui bf16 -> tools/convert
            # recipe qwen3_8_27b, mtp-only artifact (no dflash2). RE-MEASURED
            # 2026-12-01 fork sweep (engine fork-0.21.0-rtx3090-a9e541485,
            # results/ninfer-granular-sweep-2026-11-30.json): C8 holds at
            # EVERY context including full 262k (peaks 18186-23189 MiB,
            # ~1.3-2.4 GiB headroom below the 24.5 GiB card).
            "qwen3.8-27b-abliterated|16384:8:18186:118,32768:8:18484:111,65536:8:19626:101,131072:8:23189:90,262144:8:22648:71"
            # Qwen3.8-27B-Coder390-EfficientThink-Opus5.5-GPT6Astra-Grok4.7-DSV4Pro-K3-SFT-RLOO-MTP-DFlash2: nerkyor HF BF16 -> tools/convert
            # recipe qwen3_8_27b (text,vision,mtp,dflash2; imatrix from
            # the abliterated coder390 sibling — conversion-assessment.
            # Dense-family weights (17.2 GiB quantized) + 5-layer dflash2.
            # RE-MEASURED 2026-12-01 fork sweep (engine
            # fork-0.21.0-rtx3090-a9e541485, results/
            # ninfer-granular-sweep-2026-11-30.json): 16k C6, 32k C6, 65k C4,
            # 131k C3; 262144 DEAD even at C1 (DFlash2 runtime reservation
            # + KV outgrows the card; cell dropped from the 2026-11-13 row).
            "qwen3.8-27b-coder390|16384:6:20512:154,32768:6:20792:123,65536:4:20834:112,131072:3:21676:101"
            # qwen4-35b-a3b: 2026-12-08 full re-bench (13/13 cells, 0
            # refusals; engine 662bfb092, --partial-ram-residency,
            # results/ninfer-qwen4-iq4xs-rebench-2026-12-08.json;
            # 12-07 a9616fd5 baseline in brackets where different):
            # 16k C1 260.2 / C2 150.9 / C4 107.5 / C6 81.1 / C8 66.0
            # (agg 260.2/301.8/428.9/491.3/525.4), 32k C1 262.8 /
            # C2 149.2 / C4 108.5 / C6 77.0, 65k C1 253.9 / C2 144.7 /
            # C4 93.0, 131k C1 241.5; peaks 21.8-23.8 GiB.
            # qwen4-35b-a3b: 2026-12-13 re-bench on v0.25.0-rtx3090 (97b7e5f1,
            # 13/13 cells, results/ninfer-qwen4-iq4xs-v025-2026-12-13.json):
            # 16k C8 agg 554.3 (+5.5% vs 662bfb092), 65k C1 268.3, 65k C4 96.2
            # (agg 387.7), 131k C1 254.3.
            "qwen4-35b-a3b|16384:1:21804:261,16384:2:22122:150,16384:4:22788:110,16384:6:23456:84,16384:8:23688:69,32768:1:21980:251,32768:2:22490:148,32768:4:23558:109,32768:6:23808:77,65536:1:22354:268,65536:2:23238:152,65536:4:23848:96,131072:1:23102:254"
            # WaveCut ninfer-all 2026-12-13.2 variants (BF16 direct n-gram, GPU experts, results/ninfer-qwen4-*-2026-12-13.json):
            "qwen4-35b-a3b-iq3s|16384:1:18842:263,16384:2:19258:159,16384:4:20092:91,16384:6:20930:74,16384:8:21758:61,32768:1:19044:286,32768:2:19664:162,32768:4:20906:87,32768:6:22150:69,32768:8:22814:63,65536:1:19452:291,65536:2:20478:164,65536:4:22534:90,65536:6:23448:65,131072:1:20266:281,131072:2:22106:168"
            "qwen4-35b-a3b-iq2s|16384:1:15730:297,16384:2:16146:151,16384:4:16980:85,16384:8:18646:60,32768:1:15932:269,32768:2:16552:162,32768:4:17794:84,32768:8:20274:62,65536:1:16340:286,65536:2:17366:154,65536:4:19422:83,65536:8:22958:62,131072:1:17154:293,131072:2:18994:147,131072:4:22678:83"
            "qwen4-35b-a3b-iq3xxs-uncensored|16384:1:17936:297,16384:2:18352:162,16384:4:19186:83,16384:6:20024:62,16384:8:20852:59,32768:1:18138:249,32768:2:18758:153,32768:4:20000:77,32768:6:21244:61,32768:8:22480:57,65536:1:18546:273,65536:2:19572:167,65536:4:21628:85,65536:6:23114:64,131072:1:19360:275,131072:2:21200:170"
          )
          # Unit default shape (what Environment= in the unit pins); a
          # --context equal to this clears the override file instead of
          # writing one. Per-model: bonsai2's champion default is C8
          # at 262k (2026-12-01 fork sweep; C>8 now refused upstream),
          # while both dense Qwen units run their re-measured winner
          # C4x65k (C6x65k now dies on the DFlash2 runtime
          # reservation).
          DEFAULT_CTX=65536
          DEFAULT_CONC=4
          # Per-model unit default shape: what a bare
          # `switch <model>` means.
          # bonsai2 (2026-12-01 fork sweep): C16x262k champion of the
          # 2026-11-30 ladder is unreachable — upstream #671 refuses
          # --max-concurrency >8 on dense models, so the champion default
          # moves to C8x262144 (76 t/s, 14168 MiB; the only measured
          # 262k shape). The default IS a table cell
          # (the shape file is written on switch; the unit
          # Environment C8x65536 only applies if the unit starts with
          # no override). Used by do_switch and as the ACTIVE fallback
          # when neither /props nor the shape file yields values.
          default_shape_for() {
            case "$1" in
              bonsai2-27b|bonsai2-27b-abliterated) echo "8x262144" ;;
              # huihui: C8 holds at every ctx (2026-11-13 sweep); 65k is
              # the champion default (C8x65k 19248 MiB, 101 tok/s).
              qwen3.8-27b-abliterated) echo "8x65536" ;;
              # turbo: same MTP lane, C8 through 131k in the 2026-12-01
              # fork sweep (tps 142@16k → 93@131k; only 262k falls to C5).
              # Keep its bare `switch` at the champion C8x65k — it must
              # NOT follow the dense DEFAULT_CONC=4 fallback.
              qwen3.8-27b-turbo) echo "8x65536" ;;
              # inkling: upstream reference recipe C1 x 64K kept as default
              # (fastest single-lane at 93 t/s with DSpark drafting; 2026-11-23
              # measured ladder adds 131k/262k/320k for long-context switches).
              inkling-2-mini) echo "1x65536" ;;
              inkling-2-mini-abliterated) echo "1x65536" ;;
              # coder390: re-measured champion C4x65k (dense 17.2 GiB
              # weights; 2026-12-01 fork sweep: 16k/32k C6, 65k C4,
              # 131k C3 — C6x65k dies on the DFlash2 runtime
              # reservation; 262144 dead even at C1 — see SHAPES row).
              qwen3.8-27b-coder390) echo "4x65536" ;;
              qwen3.8-27b) echo "4x65536" ;;
              # qwen4: bare `switch` reproduces the unit's boot shape —
              # the 2026-12-08 re-bench champion C4x65536 (agg 435.2 t/s,
              # beats C6 384.8 on engine 662bfb092). C1 per-agent tps is
              # FLAT 241-256 across 16k-131k, so single-lane users keep
              # full speed at `switch qwen4-35b-a3b 1x65k` (253.9 t/s;
              # 131k C1 241.5 is one more switch away).
              qwen4-35b-a3b) echo "4x65536" ;;
              qwen4-35b-a3b-iq3s|qwen4-35b-a3b-iq3xxs-uncensored) echo "4x65536" ;;
              qwen4-35b-a3b-iq2s) echo "8x65536" ;;
              qwen4-35b-a3b-iq3s|qwen4-35b-a3b-iq3xxs-uncensored) echo "4x65536" ;;
              qwen4-35b-a3b-iq2s) echo "8x65536" ;;
              *) echo "''${DEFAULT_CONC}x''${DEFAULT_CTX}" ;;
            esac
          }

          # Shape the unit boots WITHOUT an override file: its Environment=
          # pins (for qwen4-35b-a3b, the start script's internal defaults —
          # that unit sets no NINFER_CONCURRENCY/NINFER_CONTEXT). do_switch
          # deletes the shape override ONLY when the requested shape equals
          # THIS per-model shape. The old global DEFAULT_CONC/DEFAULT_CTX
          # comparison described just the dense qwen3.8 units: `switch
          # qwen4-35b-a3b 4x65k` matched it, deleted the override, and the
          # unit silently booted C1x16k (2026-12-10 bug).
          unit_env_shape_for() {
            case "$1" in
              qwen3.8-27b|qwen3.8-27b-coder390) echo "4x65536" ;;
              qwen3.8-27b-abliterated|qwen3.8-27b-turbo|bonsai2-27b|bonsai2-27b-abliterated) echo "8x65536" ;;
              inkling-2-mini|inkling-2-mini-abliterated) echo "1x65536" ;;
              # Mirrors the unit's Environment= shape (ninfer-qwen4 below;
              # the start script's NINFER_CONCURRENCY/NINFER_CONTEXT
              # fallbacks are shadowed by those pins).
              qwen4-35b-a3b) echo "4x65536" ;;
              qwen4-35b-a3b-iq3s|qwen4-35b-a3b-iq3xxs-uncensored) echo "4x65536" ;;
              qwen4-35b-a3b-iq2s) echo "8x65536" ;;
              qwen4-35b-a3b-iq3s|qwen4-35b-a3b-iq3xxs-uncensored) echo "4x65536" ;;
              qwen4-35b-a3b-iq2s) echo "8x65536" ;;
              *) echo "''${DEFAULT_CONC}x''${DEFAULT_CTX}" ;;
            esac
          }

          shapes_for() {
            for entry in "''${SHAPES[@]}"; do
              IFS='|' read -r mid specs <<< "$entry"
              if [ "$mid" = "$1" ]; then
                echo "$specs"
                return 0
              fi
            done
            return 1
          }

          # Validate ctx against the measured table; echo every measured
          # conc at that ctx (space-separated, ascending), or fail. 2026-11-30:
          # full ladders keep several concs per ctx — callers do membership.
          shape_for_ctx() {
            local specs pair ctxv c peak tps out=""
            specs="$(shapes_for "$1")" || return 1
            for pair in ''${specs//,/ }; do
              IFS=':' read -r ctxv c peak tps <<< "$pair"
              if [ "$ctxv" = "$2" ]; then
                [ -n "$out" ] && out="$out $c" || out="$c"
              fi
            done
            [ -n "$out" ] || return 1
            echo "$out"
          }

          # Echo the measured conc at ctx $2 CLOSEST to the requested $3
          # (ties: the lower one), for the shape-error hint. No measured
          # cell at that ctx (or non-numeric request) -> return 1, no hint.
          nearest_conc_for() {
            local specs pair ctxv c peak tps best="" want
            [[ "$3" =~ ^[0-9]+$ ]] || return 1
            want="$3"
            specs="$(shapes_for "$1")" || return 1
            for pair in ''${specs//,/ }; do
              IFS=':' read -r ctxv c peak tps <<< "$pair"
              [ "$ctxv" = "$2" ] || continue
              if [ -z "$best" ] || [ "$(( c - want < 0 ? want - c : c - want ))" -lt "$(( best - want < 0 ? want - best : best - want ))" ]; then
                best="$c"
              fi
            done
            [ -n "$best" ] || return 1
            echo "$best"
          }

          # Dominance pruning (2026-11-12, fixed 2026-11-13): drop a cell only
          # when its conc is STRICTLY below the max conc already kept to its
          # right at a LARGER-or-equal context (it can't win on either axis).
          # The old `> running_max` collapsed flat measured ladders (bonsai2
          # C8 at every ctx) to just the rightmost cell — equal-conc cells at
          # different ctx are never dominated.
          prune_dominated_shapes() {
            local specs pair ctxv c peak tps
            specs="$1"
            local pairs=() ctxs=() concs=()
            for pair in ''${specs//,/ }; do
              IFS=':' read -r ctxv c peak tps <<< "$pair"
              pairs+=("$pair"); ctxs+=("$ctxv"); concs+=("$c")
            done
            local n=''${#pairs[@]} i running_max=0 out="" keep
            for ((i = n - 1; i >= 0; i--)); do
              keep=0
              if (( ''${concs[$i]} >= running_max )); then
                keep=1; running_max=''${concs[$i]}
              fi
              if (( keep )); then
                [ -n "$out" ] && out=",''$out"
                out="''${pairs[$i]}''$out"
              fi
            done
            echo "$out"
          }

          # 2026-11-12 display rework: render "Cx{ctx}k" with k = floor(ctx/1000)
          # (user's examples: 65536 -> 65k, 131072 -> 131k, 262144 -> 262k).
          # 2026-11-14: append "({x:03d}t/s)" after each concurrencyxcontext pair (no whitespace).
          shapes_column() {
            local specs pair ctxv c peak tps tps_str
            specs="$(shapes_for "$1")" || { echo "-"; return 0; }
            specs="$(prune_dominated_shapes "$specs")"
            local first=1 out=""
            for pair in ''${specs//,/ }; do
              IFS=':' read -r ctxv c peak tps <<< "$pair"
              tps="''${tps:-0}"
              [ "$first" = 1 ] || out+=","
              printf -v tps_str "(%03dt/s)" "$tps"
              out+="''${c}x$((ctxv / 1000))k''$tps_str"
              first=0
            done
            echo "$out"
          }

          # 2026-11-30 matrix rework (user spec): `ninfer list` renders a
          # fixed-column matrix of MEASURED shapes — "MAX CONCURRENCY" and
          # "THROUGHPUT (t/s)" column groups over the six canonical ctxs
          # (16k 32k 65k 131k 262k 327k). Same-day user rework: full box
          # drawing — outer borders (┌┐└┘), a │ vertical separator between
          # the model column and the groups and between the two groups on
          # EVERY line, a CONTEXT label row under the header separated by
          # its own rule, left-aligned labels/titles, and no `*` marker.
          # The header's model cell is empty; the CONTEXT row carries the
          # column title. Third same-day pass: the active model is marked
          # by bold on its CELLS ONLY (bold for the CURRENT running
          # shape's two cells — the conc cell shows the LIVE slot count
          # from /props, the tps cell the measured tok/s at that exact
          # (conc, ctx); maxima cells plain — 2026-12-07 dropped the
          # per-ctx maxima bold and the underline) — no reverse-video
          # anywhere, so no background whitening. Padding
          # is printf %*s (byte-wise) so only ASCII is ever padded; escapes
          # wrap already-padded ASCII, never pad through them. The <nil>
          # row and the old ACTIVE: section are gone (`switch <nil>` usage
          # text stays).
          list_contexts=(16384 32768 65536 131072 262144 327680)
          ctx_label() {
            case "$1" in
              16384) echo 16k ;; 32768) echo 32k ;; 65536) echo 65k ;;
              131072) echo 131k ;; 262144) echo 262k ;; 327680) echo 327k ;;
              *) echo "$1" ;;
            esac
          }
          # Echo "conc tps" of the measured cells for (mid, ctx): the max
          # measured concurrency and the best measured throughput at that
          # ctx (2026-11-30 full ladders keep several C per ctx; the two
          # matrix columns are independent maxima per their headers).
          shape_cells() {
            local specs pair ctxv c peak tps best_c best_tps
            specs="$(shapes_for "$1")" || { echo "- -"; return 0; }
            best_c=""; best_tps=""
            for pair in ''${specs//,/ }; do
              IFS=':' read -r ctxv c peak tps <<< "$pair"
              [ "$ctxv" = "$2" ] || continue
              if [ -z "$best_c" ] || [ "$c" -gt "$best_c" ]; then best_c="$c"; fi
              if [ -n "$tps" ] && [ "$tps" != 0 ]; then
                if [ -z "$best_tps" ] || [ "$tps" -gt "$best_tps" ]; then best_tps="$tps"; fi
              fi
            done
            [ -n "$best_c" ] || { echo "- -"; return 0; }
            echo "$best_c ''${best_tps:--}"
          }
          # Echo the measured tps for the EXACT (mid, conc, ctx) cell, or
          # fail. Used for the active model's current-shape cell.
          tps_for_shape() {
            local specs pair ctxv c peak tps
            specs="$(shapes_for "$1")" || return 1
            for pair in ''${specs//,/ }; do
              IFS=':' read -r ctxv c peak tps <<< "$pair"
              if [ "$ctxv" = "$3" ] && [ "$c" = "$2" ] && [ -n "$tps" ] && [ "$tps" != 0 ]; then
                echo "$tps"
                return 0
              fi
            done
            return 1
          }
          # Echo "conc ctx" the ACTIVE model is actually RUNNING: /props is
          # the engine's own truth (total_slots = concurrency,
          # default_generation_settings.n_ctx = context); fallback chain:
          # shape override file → model default shape. Empty on any failure.
          running_shape() {
            local mid="$1" svc="$2" port="$3" props c ctx
            props="$(${pkgs.curl}/bin/curl -s -m 0.5 "http://127.0.0.1:''${port}/props" 2>/dev/null || true)"
            if [ -n "$props" ]; then
              c="$(printf '%s' "$props" | ${pkgs.jq}/bin/jq -r '.total_slots // empty' 2>/dev/null || true)"
              ctx="$(printf '%s' "$props" | ${pkgs.jq}/bin/jq -r '.default_generation_settings.n_ctx // empty' 2>/dev/null || true)"
              if [ -n "$c" ] && [ -n "$ctx" ]; then
                echo "''${c} ''${ctx}"
                return 0
              fi
            fi
            local entry emid ename esvc eport
            for entry in "''${MODELS[@]}"; do
              IFS='|' read -r emid ename esvc eport <<< "$entry"
              [ "$emid" = "$mid" ] || continue
              local env_file="/var/lib/ninfer/shape-''${esvc%.service}.env"
              if [ -r "$env_file" ]; then
                c="$(sed -n 's/^NINFER_CONCURRENCY=//p' "$env_file" 2>/dev/null | head -1)"
                ctx="$(sed -n 's/^NINFER_CONTEXT=//p' "$env_file" 2>/dev/null | head -1)"
                if [ -n "$c" ] && [ -n "$ctx" ]; then
                  echo "''${c} ''${ctx}"
                  return 0
                fi
              fi
              break
            done
            echo "$(default_shape_for "$mid")"
          }
          repeat() { printf -v "''$1" '%*s' "$2" ""; }
          show_list() {
            local active_mid
            active_mid="$(get_active 2>/dev/null || true)"
            local ids=()
            local entry mid name i
            local names=()
            for entry in "''${MODELS[@]}"; do
              IFS='|' read -r mid name svc port <<< "$entry"
              ids+=("$mid")
              names+=("$name")
            done
            # Current running shape of the active model (empty if none
            # active): "conc ctx".
            local run_conc="" run_ctx="" run_svc="" run_port=""
            if [ -n "$active_mid" ]; then
              for entry in "''${MODELS[@]}"; do
                IFS='|' read -r mid name run_svc run_port <<< "$entry"
                [ "$mid" = "$active_mid" ] && break
              done
              read -r run_conc run_ctx <<< "$(running_shape "$active_mid" "$run_svc" "$run_port" 2>/dev/null || true)"
            fi
            # Column widths: model col fits IDs; numeric cols start at 3
            # and grow to fit measured cells.
            local w_id=5
            for i in "''${!ids[@]}"; do
              [ ''${#ids[$i]} -gt $w_id ] && w_id=''${#ids[$i]}
            done
            # MODEL column (2026-11-30 fourth user spec): shows the full
            # model NAME from the MODELS registry, word-wrapped when too
            # long. Fixed 30-col column (fits ~155 total with the 23-col
            # ID); names wrap at SPACES, and a token longer than the
            # column (the hyphenated coder390/turbo registry names are
            # ONE token) hard-breaks at the 30th char. The data rows
            # print the pre-wrapped, pre-padded block line by line.
            local w_model=30
            local wrapped=()
            local nm word rest chunk line pad
            for nm in "''${names[@]}"; do
              local block="" line=""
              rest="$nm"
              while [ -n "$rest" ]; do
                # Next token: up to the next space, but never longer
                # than w_model (hard break). Long tokens are the norm
                # here (the registry names are hyphenated single words),
                # so when the hard break lands mid-word, backtrack to
                # the most recent '-' within the chunk and break after
                # it instead (only when it leaves ≥10 usable chars) —
                # hyphen boundaries read like real word wrap.
                word="''${rest%% *}"
                if (( ''${#word} > w_model )); then
                  word="''${rest:0:w_model}"
                  local cut=w_model
                  local dash="''${word%-*}"
                  if [[ "$dash" != "$word" ]] && (( ''${#dash} >= 10 )); then
                    cut=$(( ''${#dash} + 1 ))
                    word="''${rest:0:cut}"
                  fi
                  rest="''${rest:cut}"
                  rest="''${rest# }" # a break can land on a space
                elif [ "''${rest%% *}" = "$rest" ]; then
                  rest=""
                else
                  rest="''${rest#* }"
                fi
                if [ -z "$line" ]; then
                  line="$word"
                elif (( ''${#line} + 1 + ''${#word} <= w_model )); then
                  line="''${line} ''${word}"
                else
                  printf -v pad '%-*s' "$w_model" "$line"
                  block+="$pad"$'\n'
                  line="$word"
                fi
              done
              printf -v pad '%-*s' "$w_model" "$line"
              wrapped+=("$block$pad")
            done
            local ctxs=6 j conc tps lab
            local w_conc=() w_tps=()
            for ((j = 0; j < ctxs; j++)); do
              w_conc[j]=3; w_tps[j]=3
            done
            # Measure max cell width per column across all rows first. The
            # active row's current-shape cell can exceed the column max
            # (live slot count), so width-scan includes it.
            for i in "''${!ids[@]}"; do
              for ((j = 0; j < ctxs; j++)); do
                read -r conc tps <<< "$(shape_cells "''${ids[$i]}" "''${list_contexts[$j]}")"
                [ ''${#conc} -gt ''${w_conc[$j]} ] && w_conc[j]=''${#conc}
                [ ''${#tps} -gt ''${w_tps[$j]} ] && w_tps[j]=''${#tps}
              done
            done
            # Grow widths for the ctx labels too (131k/262k/327k = 4 chars)
            # and for the running shape's cells (live conc can exceed every
            # measured max, e.g. slots bumped above the table).
            for ((j = 0; j < ctxs; j++)); do
              lab="$(ctx_label "''${list_contexts[$j]}")"
              [ ''${#lab} -gt ''${w_conc[$j]} ] && w_conc[j]=''${#lab}
              [ ''${#lab} -gt ''${w_tps[$j]} ] && w_tps[j]=''${#lab}
            done
            local cur_col=-1
            for ((j = 0; j < ctxs; j++)); do
              if [ "$run_ctx" = "''${list_contexts[$j]}" ]; then cur_col=$j; fi
            done
            if [ "$cur_col" -ge 0 ]; then
              [ ''${#run_conc} -gt ''${w_conc[$cur_col]} ] && w_conc[cur_col]=''${#run_conc}
              local cur_tps="-"
              cur_tps="$(tps_for_shape "$active_mid" "$run_conc" "$run_ctx" 2>/dev/null || echo "-")"
              [ ''${#cur_tps} -gt ''${w_tps[$cur_col]} ] && w_tps[cur_col]=''${#cur_tps}
            fi
            # Region widths: every cell prints w+1 (text + trailing space),
            # so L1 = Σ(w+1). Line shape:
            #   │ <id> │ L-cells…│ R-cells…│
            # = '│ ' + w_id + ' │ ' + L1 + '│ ' + R1 + '│'. The rules span
            # the flanking spaces around each │: ─×(w_id+2), ─×(L1+2), etc.
            local L1=0 R1=0
            for ((j = 0; j < ctxs; j++)); do
              L1=$((L1 + w_conc[j] + 1))
              R1=$((R1 + w_tps[j] + 1))
            done
            # Border row: $1=left ┌/├/└, $2..$4=junctions ┬/┼/┴, $5=right ┐/┤/┘.
            border_row() {
              local seg_m seg_mdl seg_l seg_r
              # Spans between junctions: the model region has explicit
              # spaces both sides of the id ('│ 23 │' → w_id+2), the name
              # region likewise (w_model+2), while each numeric region is
              # ' │ ' + Σ(w+1) + '│' → L1+1/R1+1 (the cell's own trailing
              # space closes the region).
              repeat seg_m $((w_id + 2)); seg_m="''${seg_m// /─}"
              repeat seg_mdl $((w_model + 2)); seg_mdl="''${seg_mdl// /─}"
              repeat seg_l $((L1 + 1)); seg_l="''${seg_l// /─}"
              repeat seg_r $((R1 + 1)); seg_r="''${seg_r// /─}"
              printf '%s%s%s%s%s%s%s%s%s\n' "$1" "$seg_m" "$2" "$seg_mdl" "$2" "$seg_l" "$3" "$seg_r" "$4"
            }
            # Top border + header. 2026-11-30 fourth user spec: the first
            # column is titled ID (the old MODEL column renamed) and a new
            # column shows the full model NAME, word-wrapped; the ctx-label
            # row below keeps the CONTEXT title in the ID cell.
            border_row '┌' '┬' '┬' '┐'
            printf '│ %-*s │ %-*s │ %-*s│ %-*s│\n' "$w_id" "ID" "$w_model" "MODEL" "$L1" "MAX CONCURRENCY" "$R1" "THROUGHPUT (t/s)"
            border_row '├' '┼' '┼' '┤'
            # CONTEXT row: the column title in the ID cell, ctx labels
            # left-aligned in both groups. Trailing space after the last
            # label matches the data rows' cell+space stride (L1 = Σ(w+1)).
            printf '│ %-*s │ %-*s │ ' "$w_id" "CONTEXT" "$w_model" ""
            for ((j = 0; j < ctxs; j++)); do
              printf '%-*s ' "''${w_conc[$j]}" "$(ctx_label "''${list_contexts[$j]}")"
            done
            printf '│ '
            for ((j = 0; j < ctxs; j++)); do
              printf '%-*s ' "''${w_tps[$j]}" "$(ctx_label "''${list_contexts[$j]}")"
            done
            printf '│\n'
            border_row '├' '┼' '┼' '┤'
            # Data rows: MODELS order (alphabetical). 2026-11-30 third
            # user spec: the active model is marked by BOLD ON ITS CELLS
            # ONLY — never the model id, and NO reverse/video background
            # (the old row-wise \033[1m…\033[0m + reverse-video current
            # cells "whitened" the terminal background). The live running
            # shape's two cells carry bold (2026-12-07: no underline, and
            # the per-ctx maxima cells are plain, per user request). Every cell is
            # padded to width FIRST via printf -v (ASCII only, `-`
            # unmeasured cells included — no arithmetic on cell text), and
            # escapes wrap the already-padded string, so padding never
            # counts escape bytes and alignment survives.
            for i in "''${!ids[@]}"; do
              local is_active=0 is_emit=1
              local name_block="''${wrapped[$i]}" row_line
              [ "''${ids[$i]}" = "$active_mid" ] && is_active=1
              # The wrapped NAME block: one line per \n. The numeric cells
              # emit their values on the FIRST line only; continuation
              # lines repeat them as blank padding so every rendered line
              # keeps the box geometry.
              while IFS= read -r row_line; do
                if ((is_emit)); then
                  printf '│ %-*s │ %s │ ' "$w_id" "''${ids[$i]}" "$row_line"
                else
                  printf '│ %-*s │ %s │ ' "$w_id" "" "$row_line"
                fi
                # Left group: MAX CONCURRENCY cells, then the group
                # separator, then the THROUGHPUT cells — two passes so the
                # groups land either side of the mid `│`.
                for ((j = 0; j < ctxs; j++)); do
                  local cell_c=""
                  if ((is_emit)); then
                    read -r conc tps <<< "$(shape_cells "''${ids[$i]}" "''${list_contexts[$j]}")"
                    ((is_active)) && [ "$j" = "$cur_col" ] && conc="$run_conc"
                    printf -v cell_c '%*s' "''${w_conc[$j]}" "$conc"
                    if ((is_active)) && [ "$j" = "$cur_col" ]; then
                      # Current shape: LIVE slot count, bold only
                      # (2026-12-07: no underline, no maxima bold).
                      printf '\033[1m%s\033[0m ' "$cell_c"
                    else
                      printf '%s ' "$cell_c"
                    fi
                  else
                    printf '%*s ' "''${w_conc[$j]}" ""
                  fi
                done
                printf '│ '
                for ((j = 0; j < ctxs; j++)); do
                  local cell_t=""
                  if ((is_emit)); then
                    read -r conc tps <<< "$(shape_cells "''${ids[$i]}" "''${list_contexts[$j]}")"
                    ((is_active)) && [ "$j" = "$cur_col" ] && tps="$cur_tps"
                    printf -v cell_t '%*s' "''${w_tps[$j]}" "$tps"
                    if ((is_active)) && [ "$j" = "$cur_col" ]; then
                      # ...and the measured tps of that exact (conc, ctx):
                      # bold only (2026-12-07: no underline, no maxima bold).
                      printf '\033[1m%s\033[0m ' "$cell_t"
                    else
                      printf '%s ' "$cell_t"
                    fi
                  else
                    printf '%*s ' "''${w_tps[$j]}" ""
                  fi
                done
                printf '│\n'
                is_emit=0
              done <<< "$name_block"
            done
            border_row '└' '┴' '┴' '┘'
          }

          service_for() {
            local entry mid name svc port
            for entry in "''${MODELS[@]}"; do
              IFS='|' read -r mid name svc port <<< "$entry"
              if [ "$mid" = "$1" ]; then
                echo "$svc"
                return 0
              fi
            done
            return 1
          }

          get_active() {
            # Consult persistent user state file first so multi-variant targets
            # accurately report the user-selected variant rather than always defaulting to the first match.
            # /var/lib/ninfer (2026-11-12): survives reboots — active-model +
            # shape overrides persist across machine shutdowns; the boot
            # ninfer-restore.service re-starts the persisted model.
            local state_file="/var/lib/ninfer/active-model"
            if [ -r "$state_file" ]; then
              local saved_mid
              saved_mid="$(cat "$state_file" 2>/dev/null || true)"
              if [ -n "$saved_mid" ]; then
                local entry mid name svc port
                for entry in "''${MODELS[@]}"; do
                  IFS='|' read -r mid name svc port <<< "$entry"
                  if [ "$mid" = "$saved_mid" ]; then
                    if "''${SYSTEMCTL[@]}" is-active --quiet "$svc" 2>/dev/null; then
                      echo "$saved_mid"
                      return 0
                    fi
                    break
                  fi
                done
              fi
            fi

            local entry mid name svc port
            for entry in "''${MODELS[@]}"; do
              IFS='|' read -r mid name svc port <<< "$entry"
              if "''${SYSTEMCTL[@]}" is-active --quiet "$svc" 2>/dev/null; then
                echo "$mid"
                return 0
              fi
            done

            # Fallback: probe ninfer directly on its port if started outside systemctl
            local mpath
            mpath="$( ${pkgs.curl}/bin/curl -s -m 0.5 http://127.0.0.1:${toString ninferPort}/props 2>/dev/null | ${pkgs.jq}/bin/jq -r '.model_path // empty' 2>/dev/null || true )"
            if [ -n "$mpath" ]; then
              case "$mpath" in
                *coder390*) echo "qwen3.8-27b-coder390"; return 0 ;;
                *turbo*) echo "qwen3.8-27b-turbo"; return 0 ;;
                *huihui_abl*) echo "qwen3.8-27b-abliterated"; return 0 ;;
                *bonsai2_27b_heretic*) echo "bonsai2-27b-abliterated"; return 0 ;;
                *Inkling-2-Mini*) echo "inkling-2-mini"; return 0 ;;
                *bonsai2*) echo "bonsai2-27b"; return 0 ;;
                *qwen3_8_27b*) echo "qwen3.8-27b"; return 0 ;;
                *qwen4-35b-a3b*) echo "qwen4-35b-a3b"; return 0 ;;
                *GSQ-RCO-IQ3_S*) echo "qwen4-35b-a3b-iq3s"; return 0 ;;
                *GSQ-RCO-IQ2_S*) echo "qwen4-35b-a3b-iq2s"; return 0 ;;
                *GSQ-RCO-IQ3_XXS-Uncensored*) echo "qwen4-35b-a3b-iq3xxs-uncensored"; return 0 ;;
              esac
            fi

            return 1
          }

          do_switch() {
            local target="''$1"
            local want_shape="''${2:-}"
            # PERSISTENT STATE (2026-11-12): /var/lib/ninfer survives
            # reboots (XDG_RUNTIME_DIR is tmpfs — the old location lost
            # both the active model and its shape override at every
            # shutdown). Owned by user ayin via systemd-tmpfiles; the CLI
            # (user ayin) writes, the root unit manager reads
            # EnvironmentFile=-/var/lib/ninfer/shape-<unit>.env, and the
            # boot ninfer-restore.service re-starts the persisted model.
            local state_dir="/var/lib/ninfer"
            local state_file="''$state_dir/active-model"
            # Cleared on <nil> and on default-shape switches so a boot
            # restart uses the unit default shape.
            local shape_dir="/var/lib/ninfer"
            shape_env_for() {
              echo "''$shape_dir/shape-''$1.env"
            }

            if [ "''$target" = "<nil>" ] || [ "''$target" = "nil" ]; then
              local entry mid name svc port
              for entry in "''${MODELS[@]}"; do
                IFS='|' read -r mid name svc port <<< "''$entry"
                if "''${SYSTEMCTL[@]}" is-active --quiet "''$svc" 2>/dev/null; then

                  local stop_start=$SECONDS
                  local stop_cursor
                  stop_cursor="$(${pkgs.systemd}/bin/journalctl -u "''$svc" -n 0 --show-cursor 2>/dev/null | grep '^-- cursor:' | cut -d' ' -f3- || true)"
                  printf "Stopping %s (%s)... " "''$mid" "''$svc"
                  "''${SYSTEMCTL[@]}" stop "''$svc" 2>/dev/null || true
                  await_stopped "''$svc"
                  local stop_elapsed=$(( SECONDS - stop_start ))
                  # OK lands on the line when the stop succeeded; the pending
                  # form is just ({elapsed}) (user log contract 2026-11-13).
                  echo "OK (''${stop_elapsed}s)"
                  # Operational logs emitted while stopping (manager messages,
                  # engine shutdown lines), dimmed, after the Stopping line.
                  dump_journal "''$stop_cursor" "''$svc"
                fi
              done
              rm -f "''$state_file" "''$(shape_env_for ninfer-df2)" "''$(shape_env_for ninfer-df2-turbo)" "''$(shape_env_for ninfer-df2-abliterated)" "''$(shape_env_for ninfer-df2-coder390)" "''$(shape_env_for bonsai2)" "''$(shape_env_for bonsai2-abliterated)" "''$(shape_env_for ninfer-inkling)" "''$(shape_env_for ninfer-qwen4)" "''$(shape_env_for ninfer-qwen4-iq3s)" "''$(shape_env_for ninfer-qwen4-iq2s)" "''$(shape_env_for ninfer-qwen4-iq3xxs-uncensored)" 2>/dev/null || true
              return 0
            fi

            local found_svc=""
            local canonical=""
            local target_port=""
            local entry mid name svc port
            for entry in "''${MODELS[@]}"; do
              IFS='|' read -r mid name svc port <<< "''$entry"
              if [ "''$mid" = "''$target" ]; then
                found_svc="''$svc"
                canonical="''$mid"
                target_port="''$port"
                break
              fi
            done

            if [ -z "''$found_svc" ]; then
              echo "error: unknown model ''$target" >&2
              echo "       available: bonsai2-27b, bonsai2-27b-abliterated, inkling-2-mini, inkling-2-mini-abliterated, qwen3.8-27b, qwen3.8-27b-abliterated, qwen3.8-27b-coder390, qwen3.8-27b-turbo, qwen4-35b-a3b, qwen4-35b-a3b-iq3s, qwen4-35b-a3b-iq2s, qwen4-35b-a3b-iq3xxs-uncensored, <nil>" >&2
              exit 1
            fi

            local prev_active
            prev_active="''$(get_active 2>/dev/null || true)"
            mkdir -p "''$state_dir" "''$shape_dir" 2>/dev/null || true

            # Shape selection: "conc x ctx" validated against the measured
            # table (2026-11-11 grammar: `ninfer switch <model> <C>x<ctx>`;
            # bare <model> = the model's unit default shape).
            local target_shape
            target_shape="$(default_shape_for "$canonical")"
            local shape_file
            shape_file="''$(shape_env_for ''${found_svc%.service})"
            if [ -n "''$want_shape" ]; then
              local shape_conc shape_ctx ctx_conc_val
              shape_conc="''${want_shape%%x*}"
              shape_ctx="''${want_shape#*x}"
              # 2026-11-12 display rework: accept pasted display tokens too —
              # strip a trailing "(tps)" suffix, then resolve a "k"/"K" context
              # against the model's measured table: k = floor(ctx/1000) (user's
              # examples 65536 -> 65k, 262144 -> 262k), so "4x65k" matches the
              # 65536 row. A bare N*1000 never equals a real ctx, so match by
              # the same floor rule instead of multiplying back.
              shape_ctx="''${shape_ctx%%(*}"
              if [[ "''$shape_ctx" =~ ^([0-9]+)[kK]$ ]]; then
                shape_ctx="''$(shapes_for "''$canonical" | awk -F'[,:]' -v k="''${BASH_REMATCH[1]}" '
                  { for (i = 1; i < NF; i += 2) if (int($i / 1000) == k) { print $i; exit } }')"
                if [ -z "''$shape_ctx" ]; then
                  echo "error: shape ''$want_shape is not a measured shape for ''$canonical" >&2
                  echo "       measured: ''$(shapes_column "''$canonical")" >&2
                  return 1
                fi
              fi
              if ! [[ "''$shape_conc" =~ ^[0-9]+$ ]] || ! [[ "''$shape_ctx" =~ ^[0-9]+$ ]]; then
                echo "error: shape ''$want_shape must look like <concurrency>x<context> (e.g. 8x262144 or 8x262k)" >&2
                return 1
              fi
              ctx_conc_val="''$(shape_for_ctx "''$canonical" "''$shape_ctx")" || true
              # Membership (2026-11-30 ladders): any measured conc at this
              # ctx is a valid switch target. The error names the nearest
              # measured conc at the requested ctx (the engine accepts the
              # whole 1..measured-max range on this MoE model, so it stays
              # a hint — the switch still refuses unmeasured pairs).
              if ! [[ "''$ctx_conc_val" =~ (^|[[:space:]])"''$shape_conc"($|[[:space:]]) ]]; then
                echo "error: shape ''$want_shape is not a measured shape for ''$canonical" >&2
                local nearest="''$(nearest_conc_for "''$canonical" "''$shape_ctx" "''$shape_conc" 2>/dev/null || true)"
                if [ -n "''$nearest" ]; then
                  echo "       try: ninfer switch ''$canonical ''${nearest}x''${want_shape#*x}" >&2
                fi
                echo "       measured: ''$(shapes_column "''$canonical")" >&2
                return 1
              fi
              # The override must carry the EXACT requested shape; write it
              # unless it equals THIS unit's no-override boot shape (see
              # unit_env_shape_for) so a boot restart without the file
              # boots honestly. The old global DEFAULT_CONC/DEFAULT_CTX
              # (4x65536) comparison fired for every model at C4x65k —
              # deleting qwen4's `switch qwen4-35b-a3b 4x65k` override and
              # booting the unit's internal C1x16k default (2026-12-10).
              if [ "''$shape_conc" = "''$(unit_env_shape_for "''$canonical" | cut -dx -f1)" ] \
                 && [ "''$shape_ctx" = "''$(unit_env_shape_for "''$canonical" | cut -dx -f2)" ]; then
                rm -f "''$shape_file" 2>/dev/null || true
              else
                {
                  echo "NINFER_CONCURRENCY=''${shape_conc}"
                  echo "NINFER_CONTEXT=''${shape_ctx}"
                  echo "NINFER_KV_CAPACITY=''${shape_ctx}"
                  echo "NINFER_DEVICE_STATE_SLOTS=''${shape_conc}"
                } > "''$shape_file"
              fi
              target_shape="''$want_shape"
            else
              # No shape given: the model's unit default shape. When that
              # default is NOT the unit's own no-override boot shape (see
              # unit_env_shape_for), write the override so the "Switching
              # to ..." shape is what actually boots; when it IS, clear
              # the file so the unit Environment= pins apply untouched.
              if [ "''$target_shape" != "''$(unit_env_shape_for "''$canonical")" ]; then
                local d_conc="''${target_shape%%x*}" d_ctx="''${target_shape#*x}"
                {
                  echo "NINFER_CONCURRENCY=''${d_conc}"
                  echo "NINFER_CONTEXT=''${d_ctx}"
                  echo "NINFER_KV_CAPACITY=''${d_ctx}"
                  echo "NINFER_DEVICE_STATE_SLOTS=''${d_conc}"
                } > "''$shape_file"
              else
                rm -f "''$shape_file" 2>/dev/null || true
              fi
            fi

            # Persist the active-model pointer ONLY after shape validation
            # passed (2026-11-12): an invalid-shape switch must not corrupt
            # the persisted pointer that ninfer-restore.service relies on
            # across reboots. (Was written before validation — an invalid
            # `switch <model> <bad-shape>` silently repointed the boot
            # restore at a model the user never switched to.)
            echo "''$canonical" > "''$state_file" 2>/dev/null || true

            # Fast path: already active and responding on HTTP. Only when NO
            # shape was given: the engine may currently run a non-default
            # shape (a prior `switch <model> <C>x<ctx>` left its
            # EnvironmentFile), so a shape switch must always restart to
            # apply the shape file.
            if [ -z "''$want_shape" ]; then
              if "''${SYSTEMCTL[@]}" is-active --quiet "''$found_svc" 2>/dev/null; then
                # Same model_loading race as the start loop below: 200 with a
                # {"error":"model_loading"} body means still booting.
                if ${pkgs.curl}/bin/curl -s -m 0.5 "http://127.0.0.1:''$target_port/v1/models" 2>/dev/null | grep -q '"id"'; then
                  echo "✔ Already active and responding on ''$canonical (:''$target_port)"
                  return 0
                fi
              fi
            fi

            # Stop any conflicting active services first (case 1 stop phase:
            # "Stopping {old} ({svc})... OK ({t})" + stop-phase operational
            # logs, then the Starting line — user log contract 2026-11-13).
            for entry in "''${MODELS[@]}"; do
              IFS='|' read -r mid name svc port <<< "$entry"
              if [ "$svc" != "$found_svc" ] && "''${SYSTEMCTL[@]}" is-active --quiet "$svc" 2>/dev/null; then
                local cstop_start=$SECONDS
                local cstop_cursor
                cstop_cursor="$(${pkgs.systemd}/bin/journalctl -u "$svc" -n 0 --show-cursor 2>/dev/null | grep '^-- cursor:' | cut -d' ' -f3- || true)"
                printf "Stopping %s (%s)... " "$mid" "$svc"
                "''${SYSTEMCTL[@]}" stop --no-block "$svc" 2>/dev/null || true
                await_stopped "$svc"
                local cstop_elapsed=$(( SECONDS - cstop_start ))
                echo "OK (''${cstop_elapsed}s)"
                # Stop-phase operational logs (manager messages, engine
                # shutdown lines), dimmed, after the Stopping line.
                dump_journal "$cstop_cursor" "$svc"
              fi
            done

            # Start phase (user log contract 2026-11-13):
            #   "Starting {model} ({C}x{ctx})... ({t}s)"  while pending
            #   "Starting {model} ({C}x{ctx})... OK ({t}s)" once responding
            # with operational journal logs printed after the OK line (case 3)
            # or after the stop phase's OK line (case 1 — handled above; here
            # the start-phase logs follow the Starting line's OK).
            local start_sec=$SECONDS
            local journal_cursor
            journal_cursor="$(${pkgs.systemd}/bin/journalctl -u "$found_svc" -n 0 --show-cursor 2>/dev/null | grep '^-- cursor:' | cut -d' ' -f3- || true)"

            # restart (not start) when a shape override was given: the unit may
            # already be running with the old Environment shape.
            local restart_mode="start"
            [ -n "$want_shape" ] && restart_mode="restart"

            printf "Starting %s (%s)... " "$canonical" "$target_shape"

            # Shape override on an already-running unit: `systemctl start` is
            # a no-op there and the ready-gate passes against the still-running
            # engine — the freshly written shape file would never apply. A
            # shape switch always restarts (user log contract 2026-11-13).
            if ! "''${SYSTEMCTL[@]}" $restart_mode --no-block "$found_svc"; then
              rm -f "$state_file" 2>/dev/null || true
              # Not OK: the pending form stays without OK.
              echo "($(( SECONDS - start_sec ))s)"
              echo "error: failed to start $found_svc" >&2
              exit 1
            fi

            local is_tty=0
            [ -t 1 ] && is_tty=1

            while true; do
              local elapsed=$(( SECONDS - start_sec ))

              if "''${SYSTEMCTL[@]}" is-failed --quiet "$found_svc" 2>/dev/null; then
                # Not OK: pending form without OK, then the failure logs.
                echo "(''${elapsed}s)"
                echo "error: $found_svc failed to start" >&2
                # Failure journal (last 15 lines) to stderr, dimmed on a TTY.
                if [ -t 2 ]; then
                  printf '\033[2m%s\n\033[0m' "$(${pkgs.systemd}/bin/journalctl -u "$found_svc" -n 15 --no-pager 2>/dev/null | grep -v '^$' || true)"
                else
                  ${pkgs.systemd}/bin/journalctl -u "$found_svc" -n 15 --no-pager >&2 || true
                fi
                rm -f "$state_file" 2>/dev/null || true
                exit 1
              fi

              # Check if HTTP endpoint is live AND the model is loaded: the
              # engine binds the socket early and /v1/models answers 200 with
              # a {"error":"model_loading"} body while weights stream in
              # (2026-11-13 runtime verification) — gate on real model data.
              if ${pkgs.curl}/bin/curl -s -m 0.5 "http://127.0.0.1:''$target_port/v1/models" 2>/dev/null | grep -q '"id"'; then
                # Complete the PENDING Starting line in place: OK must land on
                # the same line as its Starting text (user report 2026-11-14 —
                # the bare \r\033[K + OK left OK stranded on its own line).
                [ "$is_tty" -eq 1 ] && printf "\r\033[K"
                printf "Starting %s (%s)... " "$canonical" "$target_shape"
                echo "OK (''${elapsed}s)"
                # Operational logs from the start phase (engine boot/INFO
                # lines), verbatim, one per line — dimmed on a TTY
                # (dump_journal). The engine keeps writing boot lines for
                # seconds after /v1/models first answers (weights 16.7 GiB
                # load + CUDA
                # graphs span ~14s), so drain until the journal goes quiet
                # (2s with no new lines, capped at 10s) before the dump.
                if [ -n "$journal_cursor" ]; then
                  local drain_cursor="$journal_cursor" drain_new="" quiet=0
                  # Two consecutive empty 1s polls: the engine logs "listening"
                  # AFTER binding the port (the ready-gate's curl 200 lands in
                  # that gap), so a single quiet poll can still race the last
                  # line (2026-11-13 runtime verification).
                  for ((d=0; d<15; d++)); do
                    sleep 1
                    drain_new="$(${pkgs.systemd}/bin/journalctl -u "$found_svc" --after-cursor="$drain_cursor" -o cat --no-pager 2>/dev/null | grep -v '^$' || true)"
                    if [ -z "$drain_new" ]; then
                      quiet=$(( quiet + 1 ))
                      [ "$quiet" -ge 2 ] && break
                    else
                      quiet=0
                      drain_cursor="$(${pkgs.systemd}/bin/journalctl -u "$found_svc" -n 0 --show-cursor 2>/dev/null | grep '^-- cursor:' | cut -d' ' -f3- || true)"
                    fi
                  done
                  dump_journal "$journal_cursor" "$found_svc"
                fi
                return 0
              fi

              # Pending form: update the elapsed marker in place on a TTY;
              # non-TTY stays a single open line until OK.
              if [ "$is_tty" -eq 1 ]; then
                printf "\r\033[KStarting %s (%s)... (%ss)" "$canonical" "$target_shape" "$elapsed"
              fi

              if [ "$elapsed" -gt 180 ]; then
                [ "$is_tty" -eq 1 ] && printf "\r\033[K"
                # Not OK: close the pending line without OK.
                echo "(''${elapsed}s)"
                echo "error: timeout waiting for $found_svc to become ready (>180s)" >&2
                # Timeout journal (last 20 lines) to stderr, dimmed on a TTY.
                if [ -t 2 ]; then
                  printf '\033[2m%s\n\033[0m' "$(${pkgs.systemd}/bin/journalctl -u "$found_svc" -n 20 --no-pager 2>/dev/null | grep -v '^$' || true)"
                else
                  ${pkgs.systemd}/bin/journalctl -u "$found_svc" -n 20 --no-pager >&2 || true
                fi
                exit 1
              fi

              sleep 0.2
            done
          }



          cmd="''${1:-}"
          case "$cmd" in
            active|current)
              get_active
              ;;
            ""|list|status)
              show_list
              ;;
            switch)
              # Grammar (2026-11-11): switch <model-id> [C]x<ctx>. Model ids
              # and shapes are validated in do_switch; extra args rejected here.
              if [ $# -lt 2 ] || [ $# -gt 3 ]; then
                echo "usage: ninfer switch <model-id> [concurrencyxcontext]" >&2
                exit 2
              fi
              do_switch "$2" "''${3:-}"
              ;;
            -v|--version|version)
              echo "ninfer ${ninferCliVersion} (engine ${engineVersionFork} / ${engineVersionAll})"
              ;;
            -h|--help|help)
              echo "usage: ninfer [switch <model-id> [C]x<ctx> | list | active | -v]"
              echo "  switch <model-id> [C]x<ctx>"
              echo "                 switch active model; shape validated against the"
              echo "                 measured table shown by 'ninfer list' (omit for the"
              echo "                 unit default shape)"
              echo "  -v, --version show ninfer and engine versions"
              ;;
            *)
              for entry in "''${MODELS[@]}"; do
                IFS='|' read -r mid name svc port <<< "$entry"
                if [ "$mid" = "$cmd" ]; then
                  # Direct model invocation: ninfer <model-id> [C]x<ctx>
                  if [ $# -gt 2 ]; then
                    echo "error: unexpected argument '$3'" >&2
                    exit 2
                  fi
                  do_switch "$cmd" "''${2:-}"
                  exit 0
                fi
              done
              if [ "$cmd" = "<nil>" ] || [ "$cmd" = "nil" ]; then
                do_switch "<nil>" ""
                exit 0
              fi
              echo "unknown command '$cmd', run 'ninfer -h' for usage" >&2
              exit 1
              ;;
          esac
          SCRIPT
                              chmod +x $out/bin/ninfer

                              # Shell completions (2026-11-11 grammar): ids and
                              # shape tokens only — no descriptions (user request:
                              # noise-free autosuggestion).
                              cat << 'ZSH' > $out/share/zsh/site-functions/_ninfer
                    #compdef ninfer

                    _ninfer() {
                      local curcontext="$curcontext" state line
                      typeset -A opt_args

                      local -a commands models shapes
                      commands=(
                        'switch:switch active model'
                        'active:show active model'
                        'current:show active model'
                        'list:list models'
                        'status:show status'
                        'version:show version'
                      )

                      models=(
                        'bonsai2-27b'
                        'bonsai2-27b-abliterated'
                        'inkling-2-mini'
                        'inkling-2-mini-abliterated'
                        'qwen3.8-27b'
                        'qwen3.8-27b-abliterated'
                        'qwen3.8-27b-coder390'
                        'qwen3.8-27b-turbo'
                        'qwen4-35b-a3b'
                        'qwen4-35b-a3b-iq3s'
                        'qwen4-35b-a3b-iq2s'
                        'qwen4-35b-a3b-iq3xxs-uncensored'
                        '\<nil\>'
                        'nil'
                      )

                      # Per-model shapes: read the model's row from shapes.conf
                      # (same store file the CLI ships; ninferShapeTable in
                      # default.nix is the single source of truth). `ninfer switch
                      # <model> <TAB>` offers ONLY the measured CxCTX shapes for
                      # THAT model. Fallback: flat union of every model's shapes
                      # when the row is missing (never offer an empty list).
                      local -a model_shapes all_shapes
                      local shapes_conf="$(_ninfer_shapes_conf)"
                      local mid row
                      mid="''${words[3]}"
                      row="$(grep -m1 "^''${mid}|" "$shapes_conf" 2>/dev/null | cut -d'|' -f2)"
                      if [ -n "$row" ]; then
                        model_shapes=("''${(@s/,/)row}")
                      else
                        all_shapes=($(cut -d'|' -f2 "$shapes_conf" 2>/dev/null | tr ',' ' '))
                        model_shapes=("''${all_shapes[@]}")
                      fi

                      _arguments -C \
                        '-v[show version]' \
                        '--version[show version]' \
                        '-h[show help]' \
                        '--help[show help]' \
                        '1:command or model:->cmd_or_model' \
                        '*:args:->args' \
                        && return 0

                      case "$state" in
                        cmd_or_model)
                          _describe -t commands 'command' commands
                          _describe -t models 'model' models
                          ;;
                        args)
                          case "''${words[2]}" in
                            switch)
                              if [ "$CURRENT" -eq 3 ]; then
                                _describe -t models 'model' models
                              else
                                _describe -t shapes 'shape' model_shapes
                              fi
                              ;;
                          esac
                          ;;
                      esac
                    }

                    # Locate the shipped shapes.conf (store path) for completion.
                    _ninfer_shapes_conf() {
                      local p
                      for p in "$(dirname "''${commands[ninfer]}")/../share/ninfer/shapes.conf" \
                               "@out@/share/ninfer/shapes.conf"; do
                        [ -f "$p" ] && { echo "$p"; return 0; }
                      done
                      return 1
                    }

                    _ninfer "$@"
          ZSH
                    substituteInPlace $out/share/zsh/site-functions/_ninfer \
                      --replace-fail '@out@' "$out"

                              cat << 'BASH' > $out/share/bash-completion/completions/ninfer
                    # Per-model shapes for `ninfer switch <model> <TAB>`: read the
                    # model's row from the shipped shapes.conf (ninferShapeTable in
                    # default.nix = single source of truth), fall back to the flat
                    # union when the row is missing. @NINFER_SHAPES_CONF@ is
                    # substituted to the store path at build time.
                    _ninfer_completion() {
                      local cur prev shapes_conf mid row
                      cur="''${COMP_WORDS[COMP_CWORD]}"
                      prev="''${COMP_WORDS[COMP_CWORD-1]}"
                      shapes_conf="@NINFER_SHAPES_CONF@"

                      local models="bonsai2-27b bonsai2-27b-abliterated inkling-2-mini inkling-2-mini-abliterated qwen3.8-27b qwen3.8-27b-abliterated qwen3.8-27b-coder390 qwen3.8-27b-turbo qwen4-35b-a3b qwen4-35b-a3b-iq3s qwen4-35b-a3b-iq2s qwen4-35b-a3b-iq3xxs-uncensored <nil> nil"
                      local commands="switch list status active current version"

                      if [ "$COMP_CWORD" -eq 2 ] && [ "''${COMP_WORDS[1]}" = "switch" ]; then
                        COMPREPLY=( $(compgen -W "$models" -- "$cur") )
                        return 0
                      elif [ "$COMP_CWORD" -eq 3 ] && [ "''${COMP_WORDS[1]}" = "switch" ]; then
                        mid="''${COMP_WORDS[2]}"
                        row="$(grep -m1 "^''${mid}|" "$shapes_conf" 2>/dev/null | cut -d'|' -f2 | tr ',' ' ')"
                        [ -z "$row" ] && row="$(cut -d'|' -f2 "$shapes_conf" 2>/dev/null | tr ',' ' ')"
                        COMPREPLY=( $(compgen -W "$row" -- "$cur") )
                        return 0
                      fi

                      if [ "$COMP_CWORD" -eq 1 ]; then
                        COMPREPLY=( $(compgen -W "$commands -v --version -h --help $models" -- "$cur") )
                      fi
                    }

                    complete -F _ninfer_completion ninfer
          BASH
                    substituteInPlace $out/share/bash-completion/completions/ninfer \
                      --replace-fail '@NINFER_SHAPES_CONF@' "$out/share/ninfer/shapes.conf"

                              cat << 'FISH' > $out/share/fish/vendor_completions.d/ninfer.fish
                    # Per-model shapes for `ninfer switch <model> <TAB>`: the
                    # @NINFER_SHAPES_CONF@ placeholder is substituted to the store
                    # shapes.conf at build time (ninferShapeTable in default.nix =
                    # single source of truth). Fish evaluates the command
                    # substitution at completion time, greps the typed model's row,
                    # and offers ONLY that model's measured CxCTX shapes; the
                    # fallback term covers unknown models with the flat union.
                    complete -c ninfer -n "__fish_use_subcommand" -a switch -d "switch active model"
                    complete -c ninfer -n "__fish_use_subcommand" -a list -d "show models"
                    complete -c ninfer -n "__fish_use_subcommand" -a status -d "show models"
                    complete -c ninfer -n "__fish_use_subcommand" -a active -d "show active model"
                    complete -c ninfer -n "__fish_use_subcommand" -a current -d "show active model"
                    complete -c ninfer -n "__fish_use_subcommand" -s v -l version -d "show version"
                    complete -c ninfer -n "__fish_use_subcommand" -a "bonsai2-27b bonsai2-27b-abliterated inkling-2-mini inkling-2-mini-abliterated qwen3.8-27b qwen3.8-27b-abliterated qwen3.8-27b-coder390 qwen3.8-27b-turbo qwen4-35b-a3b qwen4-35b-a3b-iq3s qwen4-35b-a3b-iq2s qwen4-35b-a3b-iq3xxs-uncensored <nil> nil"
                    complete -c ninfer -n "__fish_seen_subcommand_from switch" -a "bonsai2-27b bonsai2-27b-abliterated inkling-2-mini inkling-2-mini-abliterated qwen3.8-27b qwen3.8-27b-abliterated qwen3.8-27b-coder390 qwen3.8-27b-turbo qwen4-35b-a3b qwen4-35b-a3b-iq3s qwen4-35b-a3b-iq2s qwen4-35b-a3b-iq3xxs-uncensored <nil> nil"
                    complete -c ninfer -n "__fish_seen_subcommand_from switch; and __fish_prev_arg_in switch; and test (count (commandline -opc)) -ge 3" \
                      -a "(begin; set -l mid (commandline -opc)[3]; set -l row (grep -m1 '^'\$mid'|' @NINFER_SHAPES_CONF@ 2>/dev/null | cut -d'|' -f2); if test -n \"\$row\"; string split ',' \$row; else; grep -v '^#' @NINFER_SHAPES_CONF@ 2>/dev/null | cut -d'|' -f2 | string split ','; end; end)"
          FISH
                    substituteInPlace $out/share/fish/vendor_completions.d/ninfer.fish \
                      --replace-fail '@NINFER_SHAPES_CONF@' "$out/share/ninfer/shapes.conf"
                              runHook postInstall
        '';
      };

      # Shared helper for WaveCut ninfer-all Qwen4-35B-A3B variants (direct BF16 n-gram, GPU-resident experts, no host KV).
      mkQwen4AllService = {
        unitName,
        modelId,
        description,
        modelFile,
        sha256,
        conc,
        ctx,
      }: {
        inherit description;
        after = ["network-online.target"];
        wants = ["network-online.target"];
        conflicts = [
          "bonsai2.service"
          "bonsai2-abliterated.service"
          "ninfer-df2.service"
          "ninfer-df2-abliterated.service"
          "ninfer-df2-turbo.service"
          "ninfer-df2-coder390.service"
          "ninfer-inkling.service"
          "ninfer-inkling-abliterated.service"
          "ninfer-qwen4.service"
          "ninfer-qwen4-iq3s.service"
          "ninfer-qwen4-iq2s.service"
          "ninfer-qwen4-iq3xxs-uncensored.service"
        ];
        serviceConfig = {
          Type = "simple";
          User = "ayin";
          WorkingDirectory = ninferRootAll;
          ExecCondition = pkgs.writeShellScript "${unitName}-boot-gate" ''
            i=0
            until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
              i=$((i+1)); [ $i -gt 60 ] && exit 1
              sleep 1
            done
            echo "${sha256}  ${ninferRootAll}/models/${modelFile}" \
              | ${pkgs.coreutils}/bin/sha256sum -c -
          '';
          Environment = let
            ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
          in [
            "PATH=${lib.makeBinPath [pkgs.bash pkgs.coreutils]}"
            "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
            "LD_LIBRARY_PATH=${ld}"
            "NINFER_HOST=0.0.0.0"
            "NINFER_PORT=${toString ninferPort}"
            "NINFER_MODEL_ID=${modelId}"
            "NINFER_CONCURRENCY=${toString conc}"
            "NINFER_CONTEXT=${toString ctx}"
            "NINFER_KV_CAPACITY=${toString ctx}"
            "NINFER_DEVICE_STATE_SLOTS=${toString conc}"
          ];
          EnvironmentFile = "-/var/lib/ninfer/shape-${unitName}.env";
          ExecStart = pkgs.writeShellScript "${unitName}-start" ''
            model="${ninferRootAll}/models/${modelFile}"
            ngram="${ninferRootAll}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer"
            conc="''${NINFER_CONCURRENCY:-${toString conc}}"
            ctx="''${NINFER_CONTEXT:-${toString ctx}}"
            kv="''${NINFER_KV_CAPACITY:-$ctx}"
            slots="''${NINFER_DEVICE_STATE_SLOTS:-$conc}"
            exec ${ninferRootAll}/ninfer-serve "$model" \
              --host "''${NINFER_HOST}" --port "''${NINFER_PORT}" \
              --model-id "${modelId}" \
              --ngram-table "$ngram" \
              --ngram-residency disk \
              --ngram-io direct \
              --ngram-ram-mib 0 \
              --expert-residency device \
              --kv-resident all \
              --host-kv-mib 0 \
              --kv-dtype int8 \
              --max-concurrency "$conc" --max-context "$ctx" --kv-capacity "$kv" \
              --device-state-slots "$slots" \
              --spec mtp --draft-tokens 2
          '';
          ReadWritePaths = "/var/lib/ninfer";
          MemoryHigh = "14G";
          MemoryMax = "15G";
          LimitMEMLOCK = "infinity";
          Restart = "on-failure";
          RestartSec = "10s";
          TimeoutStopSec = "5min";
          ProtectHome = true;
          ProtectSystem = "strict";
          NoNewPrivileges = true;
          PrivateTmp = true;
        };
      };
    in {
      specialisation.homelab.configuration = {
        environment.systemPackages = [ninfer];

        # PERSISTENT STATE (2026-11-12): /var/lib/ninfer holds the
        # user-selected active model and per-unit shape overrides so
        # they survive shutdowns (XDG_RUNTIME_DIR is tmpfs and lost
        # them every boot). CLI (user ayin) writes; the root unit
        # manager reads EnvironmentFile from here; the boot
        # ninfer-restore.service consumes active-model.
        systemd.tmpfiles.rules = [
          "d /var/lib/ninfer 0755 ayin root - -"
        ];

        # Boot restore: re-start whatever model was active at shutdown.
        # turbo stays WantedBy=multi-user.target as the fresh-install /
        # no-state default; starting the persisted unit relies on the
        # symmetric Conflicts= network to stop it. The engine units'
        # ExecCondition GPU gate keeps this clean on undocked boots
        # (60 s wait, then exit 1 = clean skip).
        systemd.services.ninfer-restore = {
          description = "Restore the ninfer model active at last shutdown";
          after = [
            "multi-user.target"
            "network-online.target"
          ];
          wants = ["network-online.target"];
          wantedBy = ["multi-user.target"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = pkgs.writeShellScript "ninfer-restore" ''
              state=/var/lib/ninfer/active-model
              # 2026-11-30: turbo is no longer wantedBy=multi-user.target,
              # so nothing else pull-starts an engine at boot. Preserve the
              # "turbo = boot default when no choice" UX by starting it
              # explicitly whenever there is no valid persisted model
              # (missing/empty/<nil>/nil/unknown).
              start_turbo_default() {
                if systemctl is-active --quiet ninfer-df2-turbo.service; then
                  echo "ninfer-restore: ninfer-df2-turbo already active"
                else
                  echo "ninfer-restore: no persisted model; starting ninfer-df2-turbo (boot default)"
                  systemctl start --no-block ninfer-df2-turbo.service
                fi
              }
              if [ ! -r "$state" ] || [ ! -s "$state" ]; then
                start_turbo_default
                exit 0
              fi
              mid="$(cat "$state" 2>/dev/null || true)"
              case "$mid" in
                ""|"<nil>"|nil) start_turbo_default; exit 0 ;;
              esac
              case "$mid" in
                bonsai2-27b) svc=bonsai2.service ;;
                bonsai2-27b-abliterated) svc=bonsai2-abliterated.service ;;
                inkling-2-mini) svc=ninfer-inkling.service ;;
                inkling-2-mini-abliterated) svc=ninfer-inkling-abliterated.service ;;
                qwen3.8-27b-abliterated) svc=ninfer-df2-abliterated.service ;;
                qwen3.8-27b-coder390) svc=ninfer-df2-coder390.service ;;
                qwen3.8-27b-turbo) svc=ninfer-df2-turbo.service ;;
                qwen3.8-27b) svc=ninfer-df2.service ;;
                qwen4-35b-a3b) svc=ninfer-qwen4.service ;;
                qwen4-35b-a3b-iq3s) svc=ninfer-qwen4-iq3s.service ;;
                qwen4-35b-a3b-iq2s) svc=ninfer-qwen4-iq2s.service ;;
                qwen4-35b-a3b-iq3xxs-uncensored) svc=ninfer-qwen4-iq3xxs-uncensored.service ;;
                *) echo "ninfer-restore: unknown persisted model '$mid'"; exit 0 ;;
              esac
              if systemctl is-active --quiet "$svc"; then
                echo "ninfer-restore: $svc already active"
                exit 0
              fi
              echo "ninfer-restore: re-starting $svc (persisted active model)"
              # Conflicts= on the engine units stops any other active
              # model first. --no-block + a bounded wait: the engine's own
              # start-up (boot gate eGPU wait + sha256 + weight load)
              # proceeds asynchronously, but restore must not declare
              # success before the unit is actually active — otherwise a
              # failed gate leaves a phantom state file and get_active
              # mis-reports the model (2026-11-30). 180s covers a measured
              # cold load (~75s) plus margin; on timeout clear the state
              # so `ninfer list` falls back to honest "no active model".
              systemctl start --no-block "$svc"
              i=0
              until systemctl is-active --quiet "$svc" 2>/dev/null; do
                i=$((i + 1)); [ $i -ge 180 ] && break
                sleep 1
              done
              if systemctl is-active --quiet "$svc" 2>/dev/null; then
                echo "ninfer-restore: $svc active after ''${i}s"
              else
                echo "ninfer-restore: WARNING $svc failed to activate within 180s; clearing state file"
                rm -f "$state"
              fi
            '';
          };
        };

        # Passwordless unit state management for ninfer switch CLI.
        # Without this, systemctl stop/start blocks on interactive polkit auth (25s hang).
        # Grants active local sessions or wheel users permission to manage ninfer-* and bonsai2 units.
        security.polkit.extraConfig = ''
          polkit.addRule(function(action, subject) {
            if (action.id === "org.freedesktop.systemd1.manage-units" &&
                (subject.isInGroup("wheel") || (subject.local && subject.active))) {
              var unit = action.lookup("unit");
              if (unit && (unit.indexOf("ninfer-") === 0 || unit === "bonsai2.service" || unit === "bonsai2-abliterated.service")) {
                return polkit.Result.YES;
              }
            }
          });
        '';

        # Qwen3.8-27B DFlash2 daemon (port 8092), on-demand only. Boot
        # selection is `ninfer-restore` (2026-11-30: turbo no longer
        # wantedBy=multi-user.target, so the boot default is whatever the
        # CLI last switched to — or turbo itself when the state file is
        # empty/nil). Conflicts= here are symmetric against every other
        # engine so a `ninfer switch` to this model cleanly stops
        # whichever is currently serving.
        systemd.services.ninfer-df2 = {
          description = "ninfer upstream-0.22.0 Qwen3.8-27B DFlash2";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2-turbo.service"
            "ninfer-df2-abliterated.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];

          # run.sh resolves bash via `#!/usr/bin/env bash`. The NixOS
          # unit-level `path` option did NOT survive the den-module
          # merge (built unit xsfi7qpjdx921 carries only the default
          # PATH: coreutils/findutils/gnugrep/gnused/systemd, no bash;
          # journal 2026-10-10 09:45 status=127 "env: 'bash'"). Raw
          # systemd `Environment=` from serviceConfig provably renders
          # into the unit (LD_LIBRARY_PATH line) and, emitted after the
          # default PATH line, wins by systemd's last-set-wins rule.
          serviceConfig = {
            Type = "simple";
            User = "ayin"; # artifact tree is ayin-owned; run.sh probes $HOME trees
            WorkingDirectory = ninferRootFork;
            # Boot gate: 60 s GPU wait (thunderbolt eGPU enumerates after
            # multi-user.target), then artifact hash verify. Exit 1 = clean
            # skip (undocked / unplugged GPU), no restart storm.
            ExecCondition = pkgs.writeShellScript "ninfer-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              # Artifact gate (vendor download-model.sh pins, verified
              # 2026-10-09: sha256 7f2a0086..., 18982458624 bytes).
              echo "7f2a0086a071ee932c66106e1552d118a85cfec8ddef13c67a54cd64abb39706  ${ninferRootFork}/models/qwen3_8_27b.ninfer" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';

            # Fork run.sh tuned profile (dflash2, rk4v4 KV, vision
            # overlay; 2026-11-28 engine swap). NINFER_FALLBACK=off keeps
            # the context honest (omp overclaim = trim-loop; a
            # stepped-down context would silently diverge from the
            # declared provider window). 0.16.0 RENAMED the env var:
            # NINFER_HOST_STATE_SLOTS is gone from run.sh (0.16.0 release
            # notes), the fork's passthrough list carries
            # NINFER_DEVICE_STATE_SLOTS -> --device-state-slots instead.
            # NINFER_DEVICE_STATE_SLOTS=6 + host-context clamp 0 = the
            # old benchmarked shape (2026-10-12: C6x65k = 769.4 agg
            # tok/s, 128.2 per-lane); NINFER_SPEC=dflash2 pins the lane.
            Environment = let
              ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              # fork run.sh passes profile hot-embedding-rows through as
              # a serve flag; 0.21.0 refuses it for embeddings not
              # stored as one Q4_G64_FP16 table. Turbo's artifact keeps
              # q8_g32_fp16 (base/coder390/huihui are q4_g64_fp16,
              # bonsai2 t2_g128_fp16): NINFER_HOT_EMBEDDING_ROWS=0
              # (whole table in VRAM, +622 MiB) overrides the profile
              # value via run.sh's passthrough_value_flags. On the
              # ninfer-all engine (inkling) the flag is unknown — no
              # override there.
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=dflash2"
              # Listen on 0.0.0.0 so tailscale0 peers (Dell) can connect;
              # tailscale0-only firewall rule below keeps non-tailnet traffic blocked.
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              # 2026-12-01 fork re-measure: C6x65k boundary cell dies on
              # the DFlash2 runtime reservation; champion = C4x65k
              # (109.9 t/s). 262144 dead even at C1.
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=4"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
              "NINFER_MODEL_ID=qwen3.8-27b"
            ];
            # Optional per-shape override written by `ninfer switch -c <ctx>`
            # (NINFER_CONCURRENCY/CONTEXT/KV_CAPACITY/DEVICE_STATE_SLOTS).
            # EnvironmentFile values override the Environment= defaults; the
            # '-' prefix makes a missing file (= default shape) a no-op.
            # Read by the system manager, so unit sandboxing is irrelevant.
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-df2.env";
            ExecStart = "${ninferRootFork}/run.sh qwen38-27b tuned";

            # Second belt after the host-context clamp (0 = on-card):
            # throttle at 10G, hard wall 12G (ninfer.nix oomd history:
            # Psi spikes killed engines 4x on 2026-10-03).
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            # 2026-11-30 switch failure: on stop, systemd TERM'd the cgroup
            # while the engine still drained a live C6x65k batch (req with
            # in-flight 5-min requests); the tuned run.sh pipeline
            # (server | tee) exits only after the server does, so the stop
            # outran the 90s default TimeoutStopSec -> SIGKILL -> unit
            # failed -> `switch` exit 4. 5 min covers any measured batch
            # drain; a real hang still gets reaped, just later.
            TimeoutStopSec = "5min";
            ProtectHome = true;
            # still pins the rest of the FS.
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Qwen3.8-27B Turbo daemon (port 8092). Boot selection is owned by
        # `ninfer-restore`: restore reads /var/lib/ninfer/active-model at
        # After=multi-user.target and starts the persisted svc — or turbo
        # as the boot default when the state file is missing/nil/unknown.
        # Turbo is NOT enabled-by-target (2026-11-30 fix): the old
        # wantedBy=multi-user.target pull-started turbo on every
        # boot/activation regardless of the persisted model, and any
        # activation touching turbo's unit file race-stopped the persisted
        # model and resurrected turbo (observed 2026-11-30: state file =
        # qwen3.8-27b-abliterated but the running engine was turbo, and
        # the 09:57 switch itself logged "new units: ninfer-df2-turbo"
        # mid-activation). The 2026-11-29 Conflicts gap fix below handled
        # only the boot path; the activation path stayed broken until
        # this change.
        systemd.services.ninfer-df2-turbo = {
          description = "ninfer upstream-0.22.0 Qwen3.8-27B MTP3 Turbo (Heretic Uncensored)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2.service"
            "ninfer-df2-abliterated.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            # 2026-11-29: was missing — with persisted active-model
            # qwen3.8-27b-coder390, boot started turbo, restore started
            # coder390 (its Conflicts stops turbo), then turbo's
            # multi-user.target pull-in re-started turbo over coder390:
            # boot ended on turbo and `ninfer` showed coder390's entry.
            # (Redundant with the wantedBy removal but harmless; kept so
            # a manual `systemctl start turbo` still cleanly displaces
            # the active model.)
            "ninfer-df2-coder390.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            ExecCondition = pkgs.writeShellScript "ninfer-df2-turbo-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "794fbbac426e16eb027bb5e683de190346bbd7a38318172553c5e993f7a5a3ce  ${ninferRootFork}/models/qwen38_turbo_sm86.ninfer" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=mtp"
              "NINFER_DRAFT_TOKENS=3"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_MODEL_ID=qwen3.8-27b-turbo"
              # 2026-12-01 fork re-measure: C8 holds through 131k
              # (champion default C8x65536, 103 t/s).
              "NINFER_CONCURRENCY=8"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=8"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
            ];
            # Same per-shape override contract as ninfer-df2 above.
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-df2-turbo.env";
            ExecStart = pkgs.writeShellScript "ninfer-df2-turbo-start" ''
              export NINFER_MODEL="${ninferRootFork}/models/qwen38_turbo_sm86.ninfer"
              exec ${ninferRootFork}/run.sh qwen38-27b tuned
            '';
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Qwen3.8-27B Abliterated (Huihui) daemon (port 8092), on-demand
        # (2026-11-11 user request: reinstate the dense abliterated model).
        # Locally converted artifact (see huihuiAblArtifact): mtp-only
        # (no dflash2 component), so NINFER_SPEC=mtp — the turbo unit's
        # engine spec, NOT the dense unit's dflash2 lane. Same shape
        # contract (C8x65536 default; the 2026-10-10 campaign's huihui_abl
        # measured 20 cells on the same recipe).
        systemd.services.ninfer-df2-abliterated = {
          description = "ninfer upstream-0.22.0 Qwen3.8-27B MTP3 (Huihui Abliterated)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2.service"
            "ninfer-df2-turbo.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            ExecCondition = pkgs.writeShellScript "ninfer-df2-abliterated-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
            '';
            Environment = let
              ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=mtp"
              "NINFER_DRAFT_TOKENS=3"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_MODEL_ID=qwen3.8-27b-abliterated"
              # 2026-12-01 fork re-measure: C8 holds at every ctx
              # (champion default C8x65536, 101 t/s).
              "NINFER_CONCURRENCY=8"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=8"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
            ];
            # Same per-shape override contract as ninfer-df2 above.
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-df2-abliterated.env";
            ExecStart = pkgs.writeShellScript "ninfer-df2-abliterated-start" ''
              export NINFER_MODEL="${huihuiAblArtifact}"
              exec ${ninferRootFork}/run.sh qwen38-27b tuned
            '';
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            # NO ProtectHome: the artifact lives at ~/models (see
            # huihuiAblArtifact) and the engine + boot gate must read it.
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Qwen3.8-27B Coder390 (EfficientThink) daemon (port 8092),
        # on-demand (2026-11-11 user request: retry the rejected model
        # with a proper conversion). Locally converted artifact (see
        # coder390Artifact): full DFlash2 bundle (text,vision,mtp,
        # dflash2 — mirrors the official qwen3_8_27b.ninfer shape), so
        # NINFER_SPEC=dflash2 — the dense unit's winner lane. Same
        # shape contract (C6x65k default); SHAPES row MEASURED in
        # the 2026-11-14 rerun sweep (see SHAPES comment).
        systemd.services.ninfer-df2-coder390 = {
          description = "ninfer upstream-0.22.0 Qwen3.8-27B Coder390 (EfficientThink)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2.service"
            "ninfer-df2-abliterated.service"
            "ninfer-df2-turbo.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            ExecCondition = pkgs.writeShellScript "ninfer-df2-coder390-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
            '';
            Environment = let
              ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=dflash2"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_MODEL_ID=qwen3.8-27b-coder390"
              # Measured sweep (2026-12-01 fork re-measure, engine
              # fork-0.21.0-rtx3090-a9e541485): 16k→C6 (20512 MiB, 154 tps),
              # 32k→C6 (20792, 123), 65k→C4 (20834, 112), 131k→C3
              # (21676, 101); 262144 DEAD even at C1 (DFlash2 runtime
              # reservation + KV outgrows the card). Boundary cells die on
              # the engine runtime reservation (C7/C8 refused at every
              # ctx; old 2026-11-13 C8/C7 boundaries gone with the
              # re-rebase). Champion default = C4x65k.
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=4"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
            ];
            # Same per-shape override contract as ninfer-df2 above.
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-df2-coder390.env";
            ExecStart = pkgs.writeShellScript "ninfer-df2-coder390-start" ''
              export NINFER_MODEL="${coder390Artifact}"
              exec ${ninferRootFork}/run.sh qwen38-27b tuned
            '';
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            # NO ProtectHome: the artifact lives at ~/models (see
            # coder390Artifact) and the engine + boot gate must read it.
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Qwen4-35B-A3B (Unsloth UD-IQ4_XS, upstream-converted) daemon
        # (port 8092), on-demand (2026-12-07 user request; IQ4_XS
        # same-day rework). Engine v0.24.0 is the FIRST with qwen4_exp
        # support (#707). Upstream has NO run.sh key/profile for the
        # 3090 build (the qwen4-35b-a3b key resolves to the Q8_0 V100
        # artifact), so this unit execs ninfer-serve DIRECTLY with the
        # model card's measured command (hostkv shim keeps the
        # --host-context-mib 8192 clamp-out contract — the card
        # command sets no host pin and the shim leaves everything else
        # untouched). Flags from upstream
        # model-cards/Qwen4-35B-A3B-UD-IQ4_XS-NInfer-3090: IQ4_XS puts
        # every routed expert in VRAM (upstream 551f8c51) so NO
        # --partial-ram-residency / host-RAM pinning, INT8 KV only,
        # --mtp-draft-vocab is the model's default (short drafter
        # list, -144 MiB VRAM), NO --moe-gate-up-registers (refused by
        # this model's expert shape), NO --ngram-ram-mib auto (the
        # 10.9 GiB volume stays disk-streamed from the NVMe store
        # path). Unit default shape: the 2026-12-08 re-bench champion
        # C4x65536 (Environment= above; 2026-12-08 re-bench of engine
        # 662bfb092: C4 435.2 t/s agg beats C6 384.8 — before that
        # correction the unit booted its script-internal C1x16k
        # defaults because no shape was pinned, see the CLI's
        # unit_env_shape_for).
        #
        # 2026-12-07 CORRECTION (boot failure: "RAM: 11.4 of 15.4 GiB
        # free, but Qwen3.8-Flash-Next pins 16.2 GiB of experts and
        # weights"): "every routed expert fits in VRAM" is about the
        # expert FRAMES on the GPU — the engine still keeps a pinned
        # host-RAM staging of the expert banks unless told otherwise,
        # and the card's Run it line REQUIRES --partial-ram-residency
        # on hosts without 64 GB RAM (2 GiB pinned expert slots + 4 GiB
        # prefix cache instead of the full 15.8-16.2 GiB pin). It is
        # NOT a weights-offload flag: decoding still reads experts
        # from VRAM (97.4% frames resident per the card). Restored.
        systemd.services.ninfer-qwen4 = {
          description = "ninfer upstream-0.24.0+ Qwen4-35B-A3B MTP (UD-IQ4_XS)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2.service"
            "ninfer-df2-abliterated.service"
            "ninfer-df2-turbo.service"
            "ninfer-df2-coder390.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            ExecCondition = pkgs.writeShellScript "ninfer-qwen4-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "3e6590c2ee8340f291d251e0f3a35300076c85cbac11d30bb9fe2ac7c545cb32  ${ninferRootFork}/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
            in [
              "PATH=${lib.makeBinPath [pkgs.bash pkgs.coreutils]}"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_MODEL_ID=qwen4-35b-a3b"
              # Unit default shape (2026-12-08 re-bench champion, engine
              # 662bfb092): C4x65536, agg 435.2 t/s, peak 23838 MiB.
              # The CLI's unit_env_shape_for mirrors this pair; the shape
              # override file (EnvironmentFile below) still wins when a
              # non-default shape is switched to.
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=4"
            ];
            # The CLI's switch writes NINFER_CONCURRENCY/CONTEXT/
            # KV_CAPACITY/DEVICE_STATE_SLOTS here (same contract as the
            # other units); the start script maps them to the direct
            # serve flags.
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-qwen4.env";
            ExecStart = pkgs.writeShellScript "ninfer-qwen4-start" ''
              model="${ninferRootFork}/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer"
              # The n-gram volume is a SEPARATE store path (both are
              # fetchurl pins in the models/ dir), NOT <model>.ngram —
              # the boot tests caught the direct-exec variant of this
              # bug ("open ...mtp.ninfer.ngram: No such file or
              # directory"). The store path pairs model+volume by hash
              # id; the server refuses a foreign volume anyway.
              volume="${ninferRootFork}/models/qwen4-35b-a3b-ud-iq4_xs-mtp.ninfer.ngram"
              conc="''${NINFER_CONCURRENCY:-1}"
              ctx="''${NINFER_CONTEXT:-16384}"
              kv="''${NINFER_KV_CAPACITY:-$ctx}"
              slots="''${NINFER_DEVICE_STATE_SLOTS:-$conc}"
              exec ${ninferRootFork}/ninfer-serve "$model" \
                --host "''${NINFER_HOST}" --port "''${NINFER_PORT}" \
                --ngram-volume "$volume" \
                --ngram-ram-mib 0 \
                --expert-state /var/lib/ninfer/qwen4-35b-a3b.expert-state \
                --max-concurrency "$conc" --max-context "$ctx" --kv-capacity "$kv" \
                --device-state-slots "$slots" \
                --kv-dtype int8 --prefill-chunk 1024 \
                --spec mtp --draft-tokens 2 --mtp-joint-acceptance \
                --gdn-async-commit --shared-expert-stream --gdn-head-map \
                --moe-precast-input --prefill-cpu-share 0.4 \
                --partial-ram-residency \
                --ram-headroom-mib 1024 \
                --vram-headroom-mib 1024
            '';
            # --partial-ram-residency (2026-12-07 restore): the card's
            # Run it line REQUIRES it — pins ~2 GiB expert slots + a 4 GiB
            # prefix cache in host RAM instead of the full 16 GiB expert
            # pin the engine defaults to on this model. Not weights
            # offload: experts stay GPU-resident for decode.
            # --ram-headroom-mib 1024: belt for the desktop session;
            # IQ4_XS experts no longer pin host RAM. The cgroup
            # MemoryMax=15G above stays the hard belt.
            # --expert-state /var/lib/ninfer/... (2026-12-07): the
            # default location is "beside the model" — a READ-ONLY
            # nix store path, so the state file silently failed to
            # save and every start was cold. /var/lib/ninfer is the
            # unit's writable persistent dir (same dir the shape env
            # lives in); ProtectSystem=strict still guards it.
            # --mtp-experts-q4 remains rejected (artifact stores weights
            # as converted; load-time requant refused).
            # --engram/--ngram notes: the engram table is the bound
            # n-gram volume, streamed from the NVMe store path;
            # --ngram-ram-mib 0 explicit.
            # IQ4_XS artifact (2026-12-07): experts fully VRAM-resident;
            # --partial-ram-residency dropped.
            # --vram-headroom-mib 1024 (default 512 with a display):
            # leaves this much VRAM for the desktop (compositing,
            # browsers, CUDA apps).
            # MemoryHigh 14G / MemoryMax 15G: with the IQ4_XS artifact
            # (2026-12-07) expert residency no longer pins ~5 GiB —
            # the engine needs much less host RAM (KV spill only).
            # The limits stay as the desktop belt before oomd looks
            # here.
            # ReadWritePaths: the engine writes its expert-cache
            # state (and nothing else) to /var/lib/ninfer; under
            # ProtectSystem=strict every other path stays read-only.
            ReadWritePaths = "/var/lib/ninfer";
            MemoryHigh = "14G";
            MemoryMax = "15G";
            LimitMEMLOCK = "infinity";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        systemd.services.ninfer-qwen4-iq3s = mkQwen4AllService {
          unitName = "ninfer-qwen4-iq3s";
          modelId = "qwen4-35b-a3b-iq3s";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO IQ3_S (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-IQ3_S-ninfer-v3.ninfer";
          sha256 = "a219d6bc162fff135d09c0f7fc0958377f24b6d5095b071d03c87b83299b94db";
          conc = 4;
          ctx = 65536;
        };
        systemd.services.ninfer-qwen4-iq2s = mkQwen4AllService {
          unitName = "ninfer-qwen4-iq2s";
          modelId = "qwen4-35b-a3b-iq2s";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO IQ2_S (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-IQ2_S-ninfer-v3.ninfer";
          sha256 = "dcb708bdcd8c63cf4d2d972d6065818518326ea2d96d663be535c4b940584fa1";
          conc = 8;
          ctx = 65536;
        };
        systemd.services.ninfer-qwen4-iq3xxs-uncensored = mkQwen4AllService {
          unitName = "ninfer-qwen4-iq3xxs-uncensored";
          modelId = "qwen4-35b-a3b-iq3xxs-uncensored";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO IQ3_XXS Uncensored (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer";
          sha256 = "bbcb5eb33261278e528545b193057efe8d8e542eda5c921015bea70895c9176a";
          conc = 4;
          ctx = 65536;
        };
        # 9.5 GB ternary artifact, switched to with `ninfer Ternary-Bonsai-2-27B`.
        # MTP spec (the shape swept 2026-11-11: C8 holds at every
        # context, 9704-14166 MiB peaks); user-pruned SHAPES keeps only
        # the 8x262144 champion cell, so the CLI default here is C8 at
        # DEFAULT_CTX with the unit Environment below pinning C8x65536.
        systemd.services.bonsai2 = {
          description = "ninfer upstream-0.22.0 Ternary Bonsai 2 27B MTP";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "ninfer-df2.service"
            "ninfer-df2-turbo.service"
            "ninfer-df2-abliterated.service"
            "bonsai2-abliterated.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            # Same GPU wait gate as the Qwen units (thunderbolt eGPU
            # enumerates late), then artifact hash verify (manifest
            # 975126774d7e1f9ffa36b654c0a6fc0db42c773ba4dd5f1196a9ddc6a46d4634).
            ExecCondition = pkgs.writeShellScript "bonsai2-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "975126774d7e1f9ffa36b654c0a6fc0db42c773ba4dd5f1196a9ddc6a46d4634  ${ninferRootFork}/models/bonsai2_27b.ninfer" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              # 2026-11-28 swap: the old v0.17.2-era zstd store pin is
              # gone — the fork binary carries its deps via Nix RPATHs
              # (whether it still links libzstd is decided by its own
              # pinned nixpkgs closure; see ninferLibs comment).
              ld = lib.concatStringsSep ":" ninferLibs;
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=mtp"
              "NINFER_DRAFT_TOKENS=3"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_CONCURRENCY=8"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=8"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
              # Belt over the shim's --host-context-mib 0 clamp: the
              # fork's tuned profile defaults this to 8192 MiB pinned
              # host RAM, the oomd killer shape from 2026-10-08.
              # 0 = everything on card.
              "NINFER_HOST_CONTEXT_MIB=0"
              "NINFER_MODEL_ID=Ternary-Bonsai-2-27B"
            ];
            EnvironmentFile = "-/var/lib/ninfer/shape-bonsai2.env";
            ExecStart = pkgs.writeShellScript "bonsai2-start" ''
              # run.sh validates model keys against its bundled list
              # (qwen38-27b/qwen36-35b-a3b only) BEFORE honoring
              # NINFER_MODEL, so pass the qwen38-27b key and override
              # the artifact — the exact invocation the 2026-11-11
              # VRAM sweep verified for the ternary weights.
              export NINFER_MODEL="${ninferRootFork}/models/bonsai2_27b.ninfer"
              exec ${ninferRootFork}/run.sh qwen38-27b tuned
            '';
            # Measured worst case 14166 MiB device + engine RSS; the
            # 10G/12G host walls are the second belt after the shim.
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Ternary Bonsai 2 27B Heretic, CLI id Ternary-Bonsai-2-27B-Heretic-Abliterated
        # (port 8092), on-demand. Same fork engine (0.21.0 serves ternary
        # bonsai2 natively) + shape contract
        # as bonsai2 (MTP3, C8x65536 default, 8x262144 champion); the
        # only delta is the artifact (Heretic LoRA baked into the
        # ternary codes, recipe bonsai2_27b_ternary — see the model
        # pin comment). The 2026-11-28 engine swap removed the old
        # "MUST stay on 0.17.2" constraint — 0.21.0 has the ternary
        # t2_g128_fp16 reader the 0.15.0 engine lacked.
        systemd.services.bonsai2-abliterated = {
          description = "ninfer upstream-0.22.0 Ternary Bonsai 2 27B Heretic MTP";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "ninfer-df2.service"
            "ninfer-df2-turbo.service"
            "ninfer-df2-abliterated.service"
            "bonsai2.service"
            "ninfer-inkling.service"
            "ninfer-inkling-abliterated.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            # Same GPU wait gate, then artifact hash verify (HF LFS oid
            # = repo SHA256SUMS line, audited 2026-11-11).
            ExecCondition = pkgs.writeShellScript "bonsai2-abliterated-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "99f94f44bed48892b7c5e1c4dc8349e0db8b4b44d2bd8ad7cd438cfc181de2fd  ${ninferRootFork}/models/bonsai2_27b_heretic.ninfer" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              # Identical ldd set to bonsai2 (fork engine, RPATH-only).
              ld = lib.concatStringsSep ":" ninferLibs;
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=mtp"
              "NINFER_DRAFT_TOKENS=3"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_CONCURRENCY=8"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
              "NINFER_DEVICE_STATE_SLOTS=8"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
              # Belt over the shim's --host-context-mib 0 clamp (see
              # bonsai2 unit).
              "NINFER_HOST_CONTEXT_MIB=0"
              "NINFER_MODEL_ID=Ternary-Bonsai-2-27B-Heretic-Abliterated"
            ];
            EnvironmentFile = "-/var/lib/ninfer/shape-bonsai2-abliterated.env";
            ExecStart = pkgs.writeShellScript "bonsai2-abliterated-start" ''
              # run.sh validates model keys (qwen38-27b/qwen36-35b-a3b
              # only) BEFORE honoring NINFER_MODEL — pass the
              # qwen38-27b key and override the artifact (same
              # invocation as the bonsai2 unit).
              export NINFER_MODEL="${ninferRootFork}/models/bonsai2_27b_heretic.ninfer"
              exec ${ninferRootFork}/run.sh qwen38-27b tuned
            '';
            # Sibling artifact measured 14166 MiB device peak at
            # C8x262144; identical walls as bonsai2.
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Inkling-2-Mini (port 8092), on-demand (2026-11-21): ninfer-all
        # sm86 build + WaveCut UD-IQ4_XS v3 artifact. C1 x 64K = the
        # upstream reference recipe (DSpark drafts a single request).
        # --no-prefix-reuse mirrors the 2026-10 benchmark decision
        # (engines.py ninfer-all-b2: the default prefix cache pins
        # host RAM this 15 GiB box does not have — mandatory, "not
        # cosmetic"). DSpark 3 drafts self-select at C1 (cli.md --spec
        # default for Inkling 2 artifacts carrying their drafter);
        # --vision loads the bundled tower for image input. KV dtype is
        # mxfp8 (engine default for Inkling 2; measured 20.7 KiB/token
        # 2026-11-23), --kv-capacity is a SHARED pool in tokens: for
        # C>1 shapes it must cover conc×ctx or lanes lose admission
        # (start script multiplies below).
        systemd.services.ninfer-inkling = {
          description = "ninfer-all Inkling-2-Mini (looped MoE, DSpark)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2.service"
            "ninfer-df2-turbo.service"
            "ninfer-df2-abliterated.service"
            "ninfer-df2-coder390.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootAll;
            # Same GPU wait gate as the other units (thunderbolt eGPU
            # enumerates late), then artifact hash verify (HF LFS oid).
            ExecCondition = pkgs.writeShellScript "ninfer-inkling-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "a4a1bbfbdc1150cecc9df2bc12ae87c076330bff81579e243e7875115329bb54  ${ninferInklingModel}" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              # The archive self-contains its CUDA runtime
              # (backends/cuda13.4); the pins cover the four libraries
              # the Debian 13 build keeps dynamic: libcuda (driver),
              # libcurl.so.4 (the proven GLIBC-safe 8.7.1 pin),
              # libstdc++/libgcc_s (cc runtime), libz.
              ld = lib.concatStringsSep ":" [
                "/run/opengl-driver/lib"
                "/nix/store/36kr91f8s509z2r8hqvpayw5bqyqgyzr-curl-8.7.1/lib"
                "${pkgs.stdenv.cc.cc.lib}/lib"
                "${pkgs.zlib}/lib"
              ];
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  # fork run.sh (0.21.0) shells out: profile_value/banner
                  # sed+grep (245/917/919/922/935), env-name tr (770).
                  # 0.15.0 unit script needed neither — units on the old
                  # engine booted with bash+coreutils only.
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_MODEL_ID=inkling-2-mini"
              # Shape contract: the CLI writes these into
              # shape-ninfer-inkling.env; defaults = reference recipe.
              "NINFER_CONCURRENCY=1"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
            ];
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-inkling.env";
            ExecStart = pkgs.writeShellScript "ninfer-inkling-start" ''
              exec ${ninferRootAll}/ninfer-serve ${ninferInklingModel} \
                --model-id inkling-2-mini \
                --host 0.0.0.0 --port ${toString ninferPort} \
                --max-context "''$NINFER_CONTEXT" \
                --kv-capacity "''$((NINFER_CONCURRENCY * NINFER_KV_CAPACITY))" \
                --max-concurrency "''$NINFER_CONCURRENCY" \
                --vision \
                --no-prefix-reuse
            '';
            # Device-resident weights (15 GiB VRAM); the host walls
            # stay the sibling belt.
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Inkling-2-Mini ABLITERATED (2026-11-30 user request): the SAME
        # base .ninfer weights as ninfer-inkling plus the satellitedown
        # per-visit ablation graft (see ninferInklingAblAdapter), served
        # by the FORK engine — the per-visit ablation loader is
        # fork-only (fork serving.md "Inkling-2 uncensoring adapters";
        # ninfer-all's --graft is a different feature, phantom-KV prefill,
        # which refuses this adapter file). The fork natively loads
        # Inkling-2. PLAIN DECODE (no --spec): the engine refuses
        # DSpark drafting together with a graft (2026-12-01 smoke:
        # serve applies the DSpark CLI defaults under --spec dspark,
        # the graft loader forces plain decode, and both the off-route
        # check engine.cpp:304 and the plain-decode check :781 refuse
        # the orphaned draft options; the official adapter recipe serves
        # without --spec). C1-ONLY: the engine refuses --max-concurrency
        # above 1 together with --graft (serving.md:2802) — the shape
        # env is clamped to 1 and the shape table keeps C1 cells only.
        # Every request runs the graft (--default-graft).
        # Direct ninfer-serve (no run.sh profile: the fork ships no
        # inkling profile), same flag style as the base inkling unit.
        systemd.services.ninfer-inkling-abliterated = {
          description = "Inkling-2-Mini Abliterated (fork engine, ablation graft, plain decode)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = [
            "bonsai2.service"
            "bonsai2-abliterated.service"
            "ninfer-df2.service"
            "ninfer-df2-turbo.service"
            "ninfer-df2-abliterated.service"
            "ninfer-df2-coder390.service"
            "ninfer-inkling.service"
            "ninfer-qwen4.service"
            "ninfer-qwen4-iq3s.service"
            "ninfer-qwen4-iq2s.service"
            "ninfer-qwen4-iq3xxs-uncensored.service"
          ];
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            ExecCondition = pkgs.writeShellScript "ninfer-inkling-abl-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "a4a1bbfbdc1150cecc9df2bc12ae87c076330bff81579e243e7875115329bb54  ${ninferInklingModel}" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              # Fork binaries: only libcuda/libnvidia-ml come from
              # /run/opengl-driver (see the 2026-11-28 header entry); the
              # curl/stdc++/zlib pins were the ALL engine's.
              ld = "/run/opengl-driver/lib";
            in [
              "PATH=${
                lib.makeBinPath [
                  pkgs.bash
                  pkgs.coreutils
                  pkgs.gnused
                  pkgs.gnugrep
                ]
              }"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_MODEL_ID=inkling-2-mini-abliterated"
              # Shape contract: C1-only (graft cap). The CLI writes the
              # shape env; defaults = the base unit's reference recipe.
              "NINFER_CONCURRENCY=1"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=65536"
            ];
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-inkling-abliterated.env";
            ExecStart = pkgs.writeShellScript "ninfer-inkling-abl-start" ''
              exec ${ninferRootFork}/ninfer-serve ${ninferInklingModel} \
                --model-id inkling-2-mini-abliterated \
                --host 0.0.0.0 --port ${toString ninferPort} \
                --max-context "''$NINFER_CONTEXT" \
                --kv-capacity "''$((NINFER_CONCURRENCY * NINFER_KV_CAPACITY))" \
                --max-concurrency 1 \
                --graft abliterated=${ninferInklingAblAdapter} \
                --default-graft abliterated \
                --vision \
                --no-prefix-reuse
            '';
            # Same walls as the base inkling unit (C1 shapes stay well
            # under them; the belt covers a stale env file).
            MemoryHigh = "10G";
            MemoryMax = "12G";
            Restart = "on-failure";
            RestartSec = "10s";
            TimeoutStopSec = "5min";
            ProtectHome = true;
            ProtectSystem = "strict";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
        };

        # Tailscale firewall: open single ninfer port (:8092).
        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
          ninferPort
        ];
      }; # specialisation.homelab.configuration
    };
  };
}
