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
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/2026-12-16.6/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-fd19e003b37b.tar.zst.001";
        hash = "sha256-5DtTtedCv1YXpBJ3VzaqsXb7J1N8/e6x5TQR1Mt7kaQ=";
      };

      ninferRootAll = pkgs.runCommand "ninfer-all-cuda13.4-fd19e003b37b" {
        nativeBuildInputs = [ pkgs.zstd ];
      } ''
        tar --zstd -xf ${ninferAllTarball}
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
        ln -s ${ninferBonsai2Model} $out/models/Ternary-Bonsai-2-27B-ninfer-v3.ninfer
        ln -s ${ninferBonsai2HereticModel} $out/models/bonsai2_27b_heretic.ninfer
        ln -s ${ninferBonsai25Ptq1Model} $out/models/Ternary-Bonsai-2.5-27B-PTQ1_0-ninfer-v3.ninfer
        ln -s ${ninferBonsai25Pq2Model} $out/models/Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer
        ln -s ${ninferBonsai25Pq2AblModel} $out/models/Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PQ2_0-ninfer-v3.ninfer
        ln -s ${ninferBonsaiLoopAdapter} $out/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer
        ln -s ${ninferQwen4NgramBF16} $out/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer
        ln -s ${ninferQwen4Q3kModel} $out/models/Qwen4-35B-A3B-GSQ-RCO-Q3_K-ninfer-v3.ninfer
        ln -s ${ninferQwen4Iq4xsModel} $out/models/Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer
        ln -s ${ninferQwen4Iq3xxsUncensoredModel} $out/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer
        ln -s ${ninferQwen4LoopAdapter} $out/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer
      '';

      # Muse v4 and Nano's strict direct SSD mode need a newer runtime.
      # Keep it separate so existing WaveCut services retain their engine.
      engineVersionMuse = "2026-12-20.4";
      ninferMuseTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/${engineVersionMuse}/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-dcd4439171fc.tar.zst.001";
        hash = "sha256-KzH5XLQSGvcYxQlGD8/m+QBNCV4m4gRX943k/Ib3zag=";
      };
      ninferRootMuse = pkgs.runCommand "ninfer-all-muse-${engineVersionMuse}" {
        nativeBuildInputs = [pkgs.zstd];
      } ''
        mkdir -p "$out"
        tar --zstd -xf ${ninferMuseTarball} -C "$out" --strip-components=1
        cd "$out"
        sha256sum -c SHA256SUMS.txt --quiet
        test -x ninfer-serve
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
      fetchHf = repo: rev: file: hash:
        pkgs.fetchurl {
          url = "https://huggingface.co/${repo}/resolve/${rev}/${file}";
          inherit hash;
          curlOptsList = ["--http1.1"];
        };

      # Ternary Bonsai 2 / 2.5 (ninfer-all, with shared WaveCut loop adapter).
      ninferBonsai2Model = fetchHf "WaveCut/Ternary-Bonsai-2-27B-NInfer-all" "299757d99b09" "Ternary-Bonsai-2-27B-ninfer-v3.ninfer" "sha256-zcSBCw/xfEDQ9izyFLbgvNCDRunrBcpTNxUHA3eTwUo=";

      ninferBonsai2HereticModel = pkgs.fetchurl {
        url = "https://huggingface.co/emiltsoi/Ternary-Bonsai-2-27B-Uncensored-Heretic-NInfer/resolve/main/Ternary-Bonsai-2-27B-Heretic-ninfer.ninfer";
        hash = "sha256-mflPRL7UiJK3xeHE3INJ4NuLS0TSvYrXzUOM/Bgd4v0=";
        curlOptsList = ["--http1.1"];
      };

      ninferBonsai25Ptq1Model = fetchHf "WaveCut/Ternary-Bonsai-2.5-27B-PTQ1_0-NInfer.all" "6ef6a4433d15" "Ternary-Bonsai-2.5-27B-PTQ1_0-ninfer-v3.ninfer" "sha256-dswAVkiaJ50EawOV3qpoQK1MoXV9/VCckV6EwtZCN+0=";
      ninferBonsai25Pq2Model = fetchHf "WaveCut/Ternary-Bonsai-2.5-27B-PQ2_0-NInfer-all" "fae3159c6985" "Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer" "sha256-R27SHrTAqZ/uSR7/ERJX0AUUGIw+MEp7H+9/1ZQdxrc=";
      ninferBonsai25Pq2AblModel = fetchHf "m070122/Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PQ2_0-NInfer-v3" "c5875c6b2db7" "Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PQ2_0-ninfer-v3.ninfer" "sha256-kBJQdijETvldrqhxBvpu5D+jZCol3tWq2r/ii18q7B0=";
      ninferBonsaiLoopAdapter = fetchHf "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all" "6a8e8efd080a" "Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer" "sha256-iguJF1mtoZrgsYax5/zqxyxi6cypH8AcM817qMFQuBo=";

      # Qwen3.8-27B NVIDIA NVFP4 QAD (ninfer-3090).
      ninferQadModel = fetchHf "WarlaxZ/Qwen3.8-27B-NVFP4-QAD-NInfer-V100" "fd6dff546566" "qwen3_8_27b_nvfp4_qad.ninfer" "sha256-fGJJGjHOlQ+K0gU4YfA4Q90cdQZAKKsuByYHtqja3LE=";

      # Qwen4-35B-A3B variants for ninfer-all (shared BF16 n-gram table + loop adapter).
      ninferQwen4NgramBF16 = fetchHf "WaveCut/Qwen4-35B-A3B-ngram-table-NInfer-v3" "92204f96be61cf515011bebe002f70685f4e0f5c" "Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer" "sha256-La6CgpECiBUn1PhAEUZjjRIceEzb1iLddmHZpq49XHs=";
      ninferQwen4Q3kModel = fetchHf "WaveCut/Qwen4-35B-A3B-GSQ-RCO-Q3_K-NInfer-all" "4d434df78c42" "Qwen4-35B-A3B-GSQ-RCO-Q3_K-ninfer-v3.ninfer" "sha256-IovUHR5/IGycmNnubZKwdUgoUjnw7yXzyTrQX++xewA=";
      ninferQwen4Iq4xsModel = fetchHf "WaveCut/Qwen4-35B-A3B-UD-IQ4_XS-NInfer-all" "4236d97bc763" "Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer" "sha256-J9RPEv8E9mCTkf7ZiCQIrqYGRPdiPPAZjUUcuhdCDkg=";
      ninferQwen4Iq3xxsUncensoredModel = fetchHf "WaveCut/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-NInfer-v3" "fe397664f3117eb6dba881b054ac472056960390" "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer" "sha256-u8teszJhJ45ShUWxkwV+/o2OVC7aXJIQFb6nCJXJF2o=";
      ninferQwen4LoopAdapter = fetchHf "WaveCut/Looped-Qwen4-35B-A3B-Adapter-NInfer-v3" "5e13a90626745128c0ba05af38695dee8b14ed58" "Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer" "sha256-dLZ4rHtoNwV55zL0H3I53mDtVtbseArWcbEO9BmOOAc=";

      ninferMuseModel = fetchHf "WaveCut/Muse-Glimmer-1.5-30B-NVFP4-NInfer-all" "b32b6fe6d142c19a99ed9be2dd739769bdecb654" "Muse-Glimmer-1.5-30B-NVFP4-ninferall-v4.ninfer" "sha256-gjPyStfD5sNXL3jLSUai+PjCsSQmq1ch457wj8Dehto=";
      ninferMuseAblModel = fetchHf "WaveCut/Muse-Glimmer-1.5-30B-Uncensored-NVFP4-NInfer-all" "f3463a1fc5a5bb2833ae9251cc9783b68547a7d9" "Muse-Glimmer-1.5-30B-Uncensored-NVFP4-ninferall-v4.ninfer" "sha256-a+vxk99oCKDQ1QD1feqxluTRzTI8DhC/duLYIB3rk00=";
      ninferNanoModel = fetchHf "WaveCut/NemoChonk-Nano-95B-A7B-Preview-MXFP4-NInfer-all" "55c9994c9eede4b72edbbdb9d7a66b7f0c0570c0" "NemoChonk-Nano-95B-A7B-Preview-MXFP4-ninferall-v4.ninfer" "sha256-M4YYtNjqC6J5cdagVtNJczcPEUamTVCu/G6iQwwfR5I=";
      # Provision this 57 GiB experimental artifact separately from the OS
      # closure. Keep the nix build out-link as its GC root.
      ninferNanoPath = builtins.unsafeDiscardStringContext ninferNanoModel.outPath;
      ninferNanoPreflight = pkgs.writeShellScript "ninfer-nemochonk-nano-preflight" ''
        if [ ! -r ${ninferNanoPath} ]; then
          echo "NemoChonk weights missing: build system.build.ninferNemoChonk first." >&2
          exit 1
        fi
        for device in /dev/ninfer_pin /dev/ninfer_p2p; do
          if [ ! -r "$device" ] || [ ! -w "$device" ]; then
            echo "NemoChonk requires read/write access to $device for direct SSD reads." >&2
            exit 1
          fi
        done
      '';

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
      ninferRootFork = pkgs.runCommand "ninfer-upstream-0.27.0-rtx3090-79e9392c" {} ''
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
        ln -s ${ninferQadModel} $out/models/qwen3_8_27b_nvfp4_qad.ninfer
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
        "bonsai2-27b|32x16k,16x32k,8x65k,4x131k,2x262k"
        "bonsai2-27b-looped|16x16k,16x32k,4x65k,4x131k,2x262k"
        "bonsai2-27b-abliterated|32x16k,16x32k,8x65k,4x131k,2x262k"
        "bonsai2.5-27b|32x16k,16x32k,8x65k,4x131k,2x262k"
        "bonsai2.5-27b-looped|16x16k,16x32k,8x65k,4x131k,2x262k"
        "bonsai2.5-27b-pq2|32x16k,16x32k,8x65k,4x131k,2x262k"
        "bonsai2.5-27b-pq2-looped|16x16k,16x32k,4x65k,4x131k,2x262k"
        "bonsai2.5-27b-pq2-abliterated|32x16k,16x32k,8x65k,4x131k,2x262k"
        "qwen3.8-27b|8x16k,8x32k,4x65k,2x131k,1x262k"
        "qwen3.8-27b-abliterated|8x16k,8x32k,4x65k,2x131k,1x262k"
        "qwen3.8-27b-coder390|4x16k,4x32k,2x65k,1x131k,1x262k"
        "qwen3.8-27b-turbo|8x16k,6x32k,4x65k,2x131k,1x262k"
        "qwen3.8-27b-qad|8x16k,6x32k,4x65k,2x131k,1x262k"
        "qwen4-35b-a3b-gsq-q3k|16x16k,16x32k,4x65k,4x131k,2x262k"
        "qwen4-35b-a3b-gsq-q3k-looped|16x16k,8x32k,4x65k,2x131k,1x262k"
        "qwen4-35b-a3b-ud-iq4xs|8x16k,4x32k,2x65k,1x131k"
        "qwen4-35b-a3b-ud-iq4xs-looped|4x16k,2x32k,1x65k"
        "qwen4-35b-a3b-iq3xxs-uncensored|32x16k,16x32k,8x65k,4x131k,2x262k"
        "qwen4-35b-a3b-iq3xxs-uncensored-looped|16x16k,8x32k,4x65k,2x131k,1x262k"
        "muse-glimmer-1.5|1x65k,1x131k"
        "muse-glimmer-1.5-abliterated|1x65k,1x131k"
        "nemochonk-nano|1x65k"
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
      engineVersionFork = "v0.27.0-rtx3090-79e9392c";
      engineVersionAll = "all-2026-12-16.6";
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
            "bonsai2-27b|Ternary-Bonsai-2-27B-PQ2_0|bonsai2.service|${toString ninferPort}"
            "bonsai2-27b-looped|Ternary-Bonsai-2-27B-Looped|bonsai2-looped.service|${toString ninferPort}"
            "bonsai2-27b-abliterated|Ternary-Bonsai-2-27B-Heretic-Abliterated|bonsai2-abliterated.service|${toString ninferPort}"
            "bonsai2.5-27b|Ternary-Bonsai-2.5-27B-PTQ1_0|bonsai2.5.service|${toString ninferPort}"
            "bonsai2.5-27b-looped|Ternary-Bonsai-2.5-27B-PTQ1_0-Looped|bonsai2.5-looped.service|${toString ninferPort}"
            "bonsai2.5-27b-pq2|Ternary-Bonsai-2.5-27B-PQ2_0|bonsai2.5-pq2.service|${toString ninferPort}"
            "bonsai2.5-27b-pq2-looped|Ternary-Bonsai-2.5-27B-PQ2_0-Looped|bonsai2.5-pq2-looped.service|${toString ninferPort}"
            "bonsai2.5-27b-pq2-abliterated|Ternary-Bonsai-2.5-27B-Heretic-PQ2_0|bonsai2.5-pq2-abliterated.service|${toString ninferPort}"
            "qwen3.8-27b|Qwen3.8-27B|ninfer-df2.service|${toString ninferPort}"
            "qwen3.8-27b-abliterated|Qwen3.8-27B-Huihui-Abliterated|ninfer-df2-abliterated.service|${toString ninferPort}"
            "qwen3.8-27b-coder390|Qwen3.8-27B-Coder390-EfficientThink-Opus5.5-GPT6Astra-Grok4.7-DSV4Pro-K3-SFT-RLOO-MTP-DFlash2|ninfer-df2-coder390.service|${toString ninferPort}"
            "qwen3.8-27b-turbo|Qwen3.8-27B-TURBO-Fable-Cold-Fusion-735-882-Heretic-Uncensored-NEO-CODER-MAX-MTP|ninfer-df2-turbo.service|${toString ninferPort}"
            "qwen3.8-27b-qad|Qwen3.8-27B-NVFP4-QAD|ninfer-df2-qad.service|${toString ninferPort}"
            "qwen4-35b-a3b-gsq-q3k|Qwen4-35B-A3B-GSQ-RCO-Q3_K|ninfer-qwen4-gsq-q3k.service|${toString ninferPort}"
            "qwen4-35b-a3b-gsq-q3k-looped|Qwen4-35B-A3B-GSQ-RCO-Q3_K-Looped|ninfer-qwen4-gsq-q3k-looped.service|${toString ninferPort}"
            "qwen4-35b-a3b-ud-iq4xs|Qwen4-35B-A3B-UD-IQ4_XS|ninfer-qwen4-ud-iq4xs.service|${toString ninferPort}"
            "qwen4-35b-a3b-ud-iq4xs-looped|Qwen4-35B-A3B-UD-IQ4_XS-Looped|ninfer-qwen4-ud-iq4xs-looped.service|${toString ninferPort}"
            "qwen4-35b-a3b-iq3xxs-uncensored|Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored|ninfer-qwen4-iq3xxs-uncensored.service|${toString ninferPort}"
            "qwen4-35b-a3b-iq3xxs-uncensored-looped|Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-Looped|ninfer-qwen4-iq3xxs-uncensored-looped.service|${toString ninferPort}"
            "muse-glimmer-1.5|Muse Glimmer 1.5 30B NVFP4|ninfer-muse-glimmer-1.5.service|${toString ninferPort}"
            "muse-glimmer-1.5-abliterated|Muse Glimmer 1.5 30B NVFP4 (Abliterated)|ninfer-muse-glimmer-1.5-abliterated.service|${toString ninferPort}"
            "nemochonk-nano|NemoChonk Nano 95B MXFP4|ninfer-nemochonk-nano.service|${toString ninferPort}"
          )

          SHAPES=(
            "bonsai2-27b|16384:1:8524:192,16384:2:9114:141,16384:4:10306:83,16384:8:12682:178,16384:16:14298:34,16384:32:20004:19,32768:1:8822:192,32768:2:9710:137,32768:4:11496:78,32768:8:15062:160,32768:16:18778:22,65536:1:9416:163,65536:2:10900:122,65536:4:13876:73,65536:8:19824:60,131072:1:10606:166,131072:2:13280:122,131072:4:18636:67,262144:1:12986:113,262144:2:18040:87"
            "bonsai2-27b-looped|16384:1:9148:138,16384:2:10032:113,16384:4:11836:72,16384:8:15390:52,16384:16:18124:20,32768:1:9586:131,32768:2:10908:110,32768:4:13586:70,32768:8:18890:48,32768:16:23946:16,65536:1:10460:92,65536:2:12658:72,65536:4:17086:42,131072:1:12210:88,131072:2:16158:68,131072:4:23638:39,262144:1:15710:67,262144:2:23158:54"
            "bonsai2-27b-abliterated|16384:1:8524:216,16384:2:9114:160,16384:4:10306:88,16384:8:12682:80,16384:16:14298:35,16384:32:20004:20,32768:1:8822:207,32768:2:9710:150,32768:4:11496:82,32768:8:15062:71,32768:16:18778:27,65536:1:9416:190,65536:2:10900:128,65536:4:13876:77,65536:8:19824:61,131072:1:10606:141,131072:2:13280:105,131072:4:18636:64,262144:1:12986:100,262144:2:18040:76"
            "bonsai2.5-27b|16384:1:7204:158,16384:2:7796:118,16384:4:8996:64,16384:8:11400:67,16384:16:13204:29,16384:32:18910:17,32768:1:7502:164,32768:2:8392:117,32768:4:10186:65,32768:8:13780:122,32768:16:17684:23,65536:1:8096:143,65536:2:9582:114,65536:4:12566:60,65536:8:18540:51,131072:1:9286:127,131072:2:11962:95,131072:4:17326:53,262144:1:11666:88,262144:2:16722:76"
            "bonsai2.5-27b-looped|16384:1:7774:107,16384:2:8664:77,16384:4:10474:41,16384:8:14072:40,16384:16:16986:17,32768:1:8212:102,32768:2:9540:73,32768:4:12224:39,32768:8:17572:37,32768:16:23706:14,65536:1:9086:85,65536:2:11290:69,65536:4:15724:36,65536:8:23674:32,131072:1:10836:77,131072:2:14790:57,131072:4:22724:33,262144:1:14336:65,262144:2:21790:47"
            "bonsai2.5-27b-pq2|16384:1:8320:211,16384:2:8912:140,16384:4:10104:85,16384:8:12488:93,16384:16:14298:34,16384:32:20004:20,32768:1:8618:188,32768:2:9508:148,32768:4:11294:83,32768:8:14868:269,32768:16:18778:27,65536:1:9212:174,65536:2:10698:134,65536:4:13674:76,65536:8:19628:64,131072:1:10402:140,131072:2:13078:117,131072:4:18434:64,262144:1:12782:105,262144:2:17838:95"
            "bonsai2.5-27b-pq2-looped|16384:1:8946:117,16384:2:9830:88,16384:4:11636:52,16384:8:15188:51,16384:16:18124:20,32768:1:9384:122,32768:2:10706:89,32768:4:13386:49,32768:8:18688:46,32768:16:23946:16,65536:1:10258:98,65536:2:12456:75,65536:4:16886:44,131072:1:12008:79,131072:2:15956:58,131072:4:23886:38,262144:1:15508:61,262144:2:22956:48"
            "bonsai2.5-27b-pq2-abliterated|16384:1:8320:214,16384:2:8912:151,16384:4:10104:86,16384:8:12488:83,16384:16:14298:34,16384:32:20004:20,32768:1:8618:194,32768:2:9508:140,32768:4:11294:81,32768:8:14868:75,32768:16:18778:27,65536:1:9212:184,65536:2:10698:132,65536:4:13674:76,65536:8:19628:65,131072:1:10402:144,131072:2:13078:109,131072:4:18434:63,262144:1:12782:120,262144:2:17838:90"
            "qwen3.8-27b|16384:1:16712:117,16384:2:17320:107,16384:4:18538:79,16384:6:19752:56,16384:8:20972:48,32768:1:17008:104,32768:2:17916:84,32768:4:19728:66,32768:6:21538:50,32768:8:23352:44,65536:1:17604:105,65536:2:19106:85,65536:4:22108:58,131072:1:18794:100,131072:2:21486:70,262144:1:21174:74"
            "qwen3.8-27b-abliterated|16384:1:16712:117,16384:2:17320:104,16384:4:18538:79,16384:6:19752:56,16384:8:20972:46,32768:1:17008:104,32768:2:17916:98,32768:4:19728:72,32768:6:21538:50,32768:8:23352:41,65536:1:17604:105,65536:2:19106:85,65536:4:22108:58,131072:1:18794:100,131072:2:21486:69,262144:1:21174:74"
            "qwen3.8-27b-coder390|16384:1:18550:185,16384:2:19254:130,16384:4:20664:88,32768:1:18830:202,32768:2:19814:134,32768:4:21784:76,65536:1:19396:160,65536:2:20950:105,131072:1:20516:124,262144:1:22756:100"
            "qwen3.8-27b-turbo|16384:1:18102:119,16384:2:18710:100,16384:4:19928:72,16384:6:21142:60,16384:8:22362:50,32768:1:18398:93,32768:2:19306:92,32768:4:21118:68,32768:6:22928:49,65536:1:18994:102,65536:2:20496:82,65536:4:23498:57,131072:1:20184:89,131072:2:22876:63,262144:1:22564:74"
            "qwen3.8-27b-qad|16384:1:18052:59,16384:2:18658:72,16384:4:19876:52,16384:6:21092:33,16384:8:22312:27,32768:1:18348:61,32768:2:19254:80,32768:4:21066:54,32768:6:22878:34,65536:1:18944:57,65536:2:20444:71,65536:4:23446:46,131072:1:20134:50,131072:2:22824:56,262144:1:22514:46"
            "qwen4-35b-a3b-gsq-q3k|16384:1:20520:196,16384:2:19216:142,16384:4:20008:75,16384:8:21596:90,16384:16:23080:25,32768:1:20724:175,32768:2:19622:145,32768:4:20822:76,32768:8:22652:93,32768:16:23498:24,65536:1:21132:248,65536:2:20436:160,65536:4:22450:82,131072:1:21946:208,131072:2:22066:143,131072:4:24068:70,262144:1:22430:188,262144:2:23930:140"
            "qwen4-35b-a3b-gsq-q3k-looped|16384:1:22234:144,16384:2:20482:100,16384:4:21870:45,16384:8:22974:43,16384:16:23820:14,32768:1:22584:126,32768:2:21184:88,32768:4:22440:45,32768:8:24014:42,65536:1:21616:136,65536:2:22590:90,65536:4:23530:41,131072:1:23022:139,131072:2:23730:93,262144:1:23670:126"
            "qwen4-35b-a3b-ud-iq4xs|16384:1:23148:210,16384:2:22986:156,16384:4:23206:89,16384:8:23234:79,32768:1:22208:221,32768:2:22820:165,32768:4:23448:77,65536:1:22614:229,65536:2:23062:145,131072:1:23428:197"
            "qwen4-35b-a3b-ud-iq4xs-looped|16384:1:22660:133,16384:2:22996:100,16384:4:23968:45,32768:1:23012:138,32768:2:23282:94,65536:1:23714:127"
            "qwen4-35b-a3b-iq3xxs-uncensored|16384:1:19616:177,16384:2:18314:162,16384:4:19106:79,16384:8:20692:96,16384:16:22752:29,16384:32:23600:14,32768:1:22108:212,32768:2:18720:164,32768:4:19920:83,32768:8:22320:105,32768:16:22594:24,65536:1:22512:204,65536:2:19534:159,65536:4:21548:81,65536:8:23446:66,131072:1:21042:195,131072:2:21164:147,131072:4:23658:76,262144:1:22672:187,262144:2:23272:134"
            "qwen4-35b-a3b-iq3xxs-uncensored-looped|16384:1:21330:139,16384:2:19578:110,16384:4:20968:49,16384:8:22908:61,16384:16:22914:14,32768:1:21680:154,32768:2:20280:106,32768:4:22374:47,32768:8:23110:42,65536:1:22384:131,65536:2:21686:92,65536:4:23512:43,131072:1:22118:134,131072:2:22826:98,262144:1:23258:148"
            # Upstream fit, not a local throughput measurement.
            "muse-glimmer-1.5|65536:1:0:0,131072:1:0:0"
            "muse-glimmer-1.5-abliterated|65536:1:0:0,131072:1:0:0"
            "nemochonk-nano|65536:1:0:0"
          )
          DEFAULT_CTX=65536
          DEFAULT_CONC=4
          default_shape_for() {
            case "$1" in
              bonsai2-27b|bonsai2-27b-abliterated|bonsai2.5-27b|bonsai2.5-27b-looped|bonsai2.5-27b-pq2|bonsai2.5-27b-pq2-abliterated) echo "8x65536" ;;
              bonsai2-27b-looped|bonsai2.5-27b-pq2-looped) echo "4x65536" ;;
              qwen3.8-27b|qwen3.8-27b-abliterated|qwen3.8-27b-turbo|qwen3.8-27b-qad) echo "4x65536" ;;
              qwen3.8-27b-coder390) echo "2x65536" ;;
              qwen4-35b-a3b-gsq-q3k|qwen4-35b-a3b-gsq-q3k-looped|qwen4-35b-a3b-iq3xxs-uncensored-looped) echo "4x65536" ;;
              qwen4-35b-a3b-iq3xxs-uncensored) echo "8x65536" ;;
              qwen4-35b-a3b-ud-iq4xs) echo "2x65536" ;;
              qwen4-35b-a3b-ud-iq4xs-looped|nemochonk-nano) echo "1x65536" ;;
              muse-glimmer-1.5|muse-glimmer-1.5-abliterated) echo "1x131072" ;;
              *) echo "''${DEFAULT_CONC}x''${DEFAULT_CTX}" ;;
            esac
          }

          unit_env_shape_for() {
            default_shape_for "$1"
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
              [ "$first" = 1 ] || out+=","
              out+="''${c}x$((ctxv / 1000))k"
              if [ "''${tps:-0}" -gt 0 ]; then
                printf -v tps_str "(%03dt/s)" "$tps"
                out+="''$tps_str"
              fi
              first=0
            done
            echo "$out"
          }

          # 2026-11-30 matrix rework (user spec): `ninfer list` renders a
          # fixed-column matrix of MEASURED shapes — "MAX CONCURRENCY" and
          # "THROUGHPUT (t/s)" column groups over the five canonical ctxs
          # (16k 32k 65k 131k 262k). Same-day user rework: full box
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
          list_contexts=(16384 32768 65536 131072 262144)
          ctx_label() {
            case "$1" in
              16384) echo 16k ;; 32768) echo 32k ;; 65536) echo 65k ;;
              131072) echo 131k ;; 262144) echo 262k ;;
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
            local ctxs=''${#list_contexts[@]} j conc tps lab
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
            # Grow widths for the ctx labels too (131k/262k = 4 chars)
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
                *nvfp4_qad*) echo "qwen3.8-27b-qad"; return 0 ;;
                *qwen3_8_27b*) echo "qwen3.8-27b"; return 0 ;;
                *bonsai2_27b_heretic*) echo "bonsai2-27b-abliterated"; return 0 ;;
                *Ternary-Bonsai-2-27B*) echo "bonsai2-27b"; return 0 ;;
                *Bonsai-2.5-27B-PTQ1_0*) echo "bonsai2.5-27b"; return 0 ;;
                *Bonsai-2.5-27B-Uncensored-Heretic-PQ2_0*) echo "bonsai2.5-27b-pq2-abliterated"; return 0 ;;
                *Bonsai-2.5-27B-PQ2_0*) echo "bonsai2.5-27b-pq2"; return 0 ;;
                *GSQ-RCO-Q3_K*) echo "qwen4-35b-a3b-gsq-q3k"; return 0 ;;
                *UD-IQ4_XS*) echo "qwen4-35b-a3b-ud-iq4xs"; return 0 ;;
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
              rm -f "''$state_file" \
                "''$(shape_env_for bonsai2)" \
                "''$(shape_env_for bonsai2-looped)" \
                "''$(shape_env_for bonsai2-abliterated)" \
                "''$(shape_env_for bonsai2.5)" \
                "''$(shape_env_for bonsai2.5-looped)" \
                "''$(shape_env_for bonsai2.5-pq2)" \
                "''$(shape_env_for bonsai2.5-pq2-looped)" \
                "''$(shape_env_for bonsai2.5-pq2-abliterated)" \
                "''$(shape_env_for ninfer-df2)" \
                "''$(shape_env_for ninfer-df2-abliterated)" \
                "''$(shape_env_for ninfer-df2-coder390)" \
                "''$(shape_env_for ninfer-df2-turbo)" \
                "''$(shape_env_for ninfer-df2-qad)" \
                "''$(shape_env_for ninfer-qwen4-gsq-q3k)" \
                "''$(shape_env_for ninfer-qwen4-gsq-q3k-looped)" \
                "''$(shape_env_for ninfer-qwen4-ud-iq4xs)" \
                "''$(shape_env_for ninfer-qwen4-ud-iq4xs-looped)" \
                "''$(shape_env_for ninfer-qwen4-iq3xxs-uncensored)" \
                "''$(shape_env_for ninfer-qwen4-iq3xxs-uncensored-looped)" \
                "''$(shape_env_for ninfer-muse-glimmer-1.5)" \
                "''$(shape_env_for ninfer-muse-glimmer-1.5-abliterated)" \
                "''$(shape_env_for ninfer-nemochonk-nano)" \
                2>/dev/null || true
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
              {
                printf '       available:'
                for entry in "''${MODELS[@]}"; do printf ' %s,' "''${entry%%|*}"; done
                printf ' <nil>\n'
              } >&2
              exit 1
            fi

            if [ "$canonical" = nemochonk-nano ]; then
              ${ninferNanoPreflight} || return 1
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
                  echo "error: unsupported shape ''$want_shape for ''$canonical" >&2
                  echo "       supported: ''$(shapes_column "''$canonical")" >&2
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
                echo "error: unsupported shape ''$want_shape for ''$canonical" >&2
                local nearest="''$(nearest_conc_for "''$canonical" "''$shape_ctx" "''$shape_conc" 2>/dev/null || true)"
                if [ -n "''$nearest" ]; then
                  echo "       try: ninfer switch ''$canonical ''${nearest}x''${want_shape#*x}" >&2
                fi
                echo "       supported: ''$(shapes_column "''$canonical")" >&2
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
                  echo "NINFER_KV_CAPACITY=$((shape_conc * shape_ctx))"
                  echo "NINFER_DEVICE_STATE_SLOTS=$((shape_conc < 8 ? shape_conc : 8))"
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
                  echo "NINFER_KV_CAPACITY=$((d_conc * d_ctx))"
                  echo "NINFER_DEVICE_STATE_SLOTS=$((d_conc < 8 ? d_conc : 8))"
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
              echo "ninfer ${ninferCliVersion} (engine ${engineVersionFork} / ${engineVersionAll} / Muse all-${engineVersionMuse})"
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
                        'bonsai2-27b-looped'
                        'bonsai2-27b-abliterated'
                        'bonsai2.5-27b'
                        'bonsai2.5-27b-looped'
                        'bonsai2.5-27b-pq2'
                        'bonsai2.5-27b-pq2-looped'
                        'bonsai2.5-27b-pq2-abliterated'
                        'qwen3.8-27b'
                        'qwen3.8-27b-abliterated'
                        'qwen3.8-27b-coder390'
                        'qwen3.8-27b-turbo'
                        'qwen3.8-27b-qad'
                        'qwen4-35b-a3b-gsq-q3k'
                        'qwen4-35b-a3b-gsq-q3k-looped'
                        'qwen4-35b-a3b-ud-iq4xs'
                        'qwen4-35b-a3b-ud-iq4xs-looped'
                        'qwen4-35b-a3b-iq3xxs-uncensored'
                        'qwen4-35b-a3b-iq3xxs-uncensored-looped'
                        'muse-glimmer-1.5'
                        'muse-glimmer-1.5-abliterated'
                        'nemochonk-nano'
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

                      local models="bonsai2-27b bonsai2-27b-looped bonsai2-27b-abliterated bonsai2.5-27b bonsai2.5-27b-looped bonsai2.5-27b-pq2 bonsai2.5-27b-pq2-looped bonsai2.5-27b-pq2-abliterated qwen3.8-27b qwen3.8-27b-abliterated qwen3.8-27b-coder390 qwen3.8-27b-turbo qwen3.8-27b-qad qwen4-35b-a3b-gsq-q3k qwen4-35b-a3b-gsq-q3k-looped qwen4-35b-a3b-ud-iq4xs qwen4-35b-a3b-ud-iq4xs-looped qwen4-35b-a3b-iq3xxs-uncensored qwen4-35b-a3b-iq3xxs-uncensored-looped muse-glimmer-1.5 muse-glimmer-1.5-abliterated nemochonk-nano <nil> nil"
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
                    complete -c ninfer -n "__fish_use_subcommand" -a "bonsai2-27b bonsai2-27b-looped bonsai2-27b-abliterated bonsai2.5-27b bonsai2.5-27b-looped bonsai2.5-27b-pq2 bonsai2.5-27b-pq2-looped bonsai2.5-27b-pq2-abliterated qwen3.8-27b qwen3.8-27b-abliterated qwen3.8-27b-coder390 qwen3.8-27b-turbo qwen3.8-27b-qad qwen4-35b-a3b-gsq-q3k qwen4-35b-a3b-gsq-q3k-looped qwen4-35b-a3b-ud-iq4xs qwen4-35b-a3b-ud-iq4xs-looped qwen4-35b-a3b-iq3xxs-uncensored qwen4-35b-a3b-iq3xxs-uncensored-looped <nil> nil"
                    complete -c ninfer -n "__fish_seen_subcommand_from switch" -a "bonsai2-27b bonsai2-27b-looped bonsai2-27b-abliterated bonsai2.5-27b bonsai2.5-27b-looped bonsai2.5-27b-pq2 bonsai2.5-27b-pq2-looped bonsai2.5-27b-pq2-abliterated qwen3.8-27b qwen3.8-27b-abliterated qwen3.8-27b-coder390 qwen3.8-27b-turbo qwen3.8-27b-qad qwen4-35b-a3b-gsq-q3k qwen4-35b-a3b-gsq-q3k-looped qwen4-35b-a3b-ud-iq4xs qwen4-35b-a3b-ud-iq4xs-looped qwen4-35b-a3b-iq3xxs-uncensored qwen4-35b-a3b-iq3xxs-uncensored-looped <nil> nil"
                    complete -c ninfer -n "__fish_use_subcommand; or __fish_seen_subcommand_from switch" \
                      -a "muse-glimmer-1.5 muse-glimmer-1.5-abliterated nemochonk-nano"
                    complete -c ninfer -n "__fish_seen_subcommand_from switch; and __fish_prev_arg_in switch; and test (count (commandline -opc)) -ge 3" \
                      -a "(begin; set -l mid (commandline -opc)[3]; set -l row (grep -m1 '^'\$mid'|' @NINFER_SHAPES_CONF@ 2>/dev/null | cut -d'|' -f2); if test -n \"\$row\"; string split ',' \$row; else; grep -v '^#' @NINFER_SHAPES_CONF@ 2>/dev/null | cut -d'|' -f2 | string split ','; end; end)"
          FISH
                    substituteInPlace $out/share/fish/vendor_completions.d/ninfer.fish \
                      --replace-fail '@NINFER_SHAPES_CONF@' "$out/share/ninfer/shapes.conf"
                              runHook postInstall
        '';
      };

      allServiceUnits = [
        "bonsai2.service"
        "bonsai2-looped.service"
        "bonsai2-abliterated.service"
        "bonsai2.5.service"
        "bonsai2.5-looped.service"
        "bonsai2.5-pq2.service"
        "bonsai2.5-pq2-looped.service"
        "bonsai2.5-pq2-abliterated.service"
        "ninfer-df2.service"
        "ninfer-df2-abliterated.service"
        "ninfer-df2-coder390.service"
        "ninfer-df2-turbo.service"
        "ninfer-df2-qad.service"
        "ninfer-qwen4-gsq-q3k.service"
        "ninfer-qwen4-gsq-q3k-looped.service"
        "ninfer-qwen4-ud-iq4xs.service"
        "ninfer-qwen4-ud-iq4xs-looped.service"
        "ninfer-qwen4-iq3xxs-uncensored.service"
        "ninfer-qwen4-iq3xxs-uncensored-looped.service"
        "ninfer-muse-glimmer-1.5.service"
        "ninfer-muse-glimmer-1.5-abliterated.service"
        "ninfer-nemochonk-nano.service"
      ];
      conflictsFor = selfUnit: builtins.filter (u: u != selfUnit) allServiceUnits;

      # Shared helper for WaveCut ninfer-all Bonsai 2 / 2.5 variants (VRAM-only, no host KV/state).
      mkBonsaiAllService = {
        unitName,
        modelId,
        description,
        modelFile,
        sha256,
        conc ? 8,
        ctx ? 65536,
        extraArgs ? "",
      }: {
        inherit description;
        after = ["network-online.target"];
        wants = ["network-online.target"];
        conflicts = conflictsFor "${unitName}.service";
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
            "NINFER_KV_CAPACITY=${toString (conc * ctx)}"
            "NINFER_DEVICE_STATE_SLOTS=${toString (if conc < 8 then conc else 8)}"
          ];
          EnvironmentFile = "-/var/lib/ninfer/shape-${unitName}.env";
          ExecStart = pkgs.writeShellScript "${unitName}-start" ''
            model="${ninferRootAll}/models/${modelFile}"
            conc="''${NINFER_CONCURRENCY:-${toString conc}}"
            ctx="''${NINFER_CONTEXT:-${toString ctx}}"
            kv="''${NINFER_KV_CAPACITY:-$((conc * ctx))}"
            slots="''${NINFER_DEVICE_STATE_SLOTS:-$((conc < 8 ? conc : 8))}"
            if [ "$conc" -le 8 ]; then
              spec_args=(--spec mtp --draft-tokens 3)
            else
              spec_args=(--spec none)
            fi
            exec ${ninferRootAll}/ninfer-serve "$model" \
              --host "''${NINFER_HOST}" --port "''${NINFER_PORT}" \
              --model-id "${modelId}" \
              --kv-resident all \
              --host-kv-mib 0 \
              --host-state-slots 0 \
              --max-concurrency "$conc" --max-context "$ctx" --kv-capacity "$kv" \
              --device-state-slots "$slots" \
              "''${spec_args[@]}" ${extraArgs}
          '';
          ReadWritePaths = "/var/lib/ninfer";
          MemoryHigh = "10G";
          MemoryMax = "12G";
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

      # Shared helper for WaveCut ninfer-all Qwen4-35B-A3B variants (direct BF16 n-gram, GPU-resident experts, no host KV/state).
      mkQwen4AllService = {
        unitName,
        modelId,
        description,
        modelFile,
        sha256,
        conc,
        ctx,
        extraArgs ? "",
      }: {
        inherit description;
        after = ["network-online.target"];
        wants = ["network-online.target"];
        conflicts = conflictsFor "${unitName}.service";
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
            "NINFER_KV_CAPACITY=${toString (conc * ctx)}"
            "NINFER_DEVICE_STATE_SLOTS=${toString (if conc < 8 then conc else 8)}"
          ];
          EnvironmentFile = "-/var/lib/ninfer/shape-${unitName}.env";
          ExecStart = pkgs.writeShellScript "${unitName}-start" ''
            model="${ninferRootAll}/models/${modelFile}"
            ngram="${ninferRootAll}/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer"
            conc="''${NINFER_CONCURRENCY:-${toString conc}}"
            ctx="''${NINFER_CONTEXT:-${toString ctx}}"
            kv="''${NINFER_KV_CAPACITY:-$((conc * ctx))}"
            slots="''${NINFER_DEVICE_STATE_SLOTS:-$((conc < 8 ? conc : 8))}"
            if [ "$conc" -le 8 ]; then
              spec_args=(--spec mtp --draft-tokens 2)
            else
              spec_args=(--spec none)
            fi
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
              --host-state-slots 0 \
              --kv-dtype int8 \
              --max-concurrency "$conc" --max-context "$ctx" --kv-capacity "$kv" \
              --device-state-slots "$slots" \
              "''${spec_args[@]}" ${extraArgs}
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

      mkTextService = {
        modelId,
        description,
        model,
        ctx ? 131072,
        extraArgs ? "",
      }: let
        unitName = "ninfer-${modelId}";
      in {
        inherit description;
        after = ["network-online.target"];
        wants = ["network-online.target"];
        conflicts = conflictsFor "${unitName}.service";
        serviceConfig = {
          Type = "simple";
          User = "ayin";
          WorkingDirectory = ninferRootMuse;
          ExecCondition = pkgs.writeShellScript "${unitName}-boot-gate" ''
            i=0
            until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
              i=$((i+1)); [ "$i" -gt 60 ] && exit 1
              ${pkgs.coreutils}/bin/sleep 1
            done
          '';
          Environment = [
            "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
            "LD_LIBRARY_PATH=${lib.concatStringsSep ":" ninferLibs}"
            "NINFER_CONTEXT=${toString ctx}"
          ];
          EnvironmentFile = "-/var/lib/ninfer/shape-${unitName}.env";
          # Keep these text-only profiles on device: Muse's DFlash2 maps host
          # codebooks and Nano's default vision overlay uses pinned RAM.
          ExecStart = pkgs.writeShellScript "${unitName}-start" ''
            exec ${ninferRootMuse}/ninfer-serve ${model} \
              --host 0.0.0.0 --port ${toString ninferPort} --model-id ${modelId} \
              --max-concurrency 1 --max-context "$NINFER_CONTEXT" \
              --embedding-residency device --host-cache-mib 0 \
              --spec none --lookup-ngram 0 --structured-output ${extraArgs}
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
    in {
      system.build.ninferNemoChonk = ninferNanoModel;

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
                if systemctl is-active --quiet ninfer-qwen4-gsq-q3k.service; then
                  echo "ninfer-restore: ninfer-qwen4-gsq-q3k already active"
                else
                  echo "ninfer-restore: no persisted model; starting ninfer-qwen4-gsq-q3k (boot default)"
                  systemctl start --no-block ninfer-qwen4-gsq-q3k.service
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
                bonsai2-27b-looped) svc=bonsai2-looped.service ;;
                bonsai2-27b-abliterated) svc=bonsai2-abliterated.service ;;
                bonsai2.5-27b) svc=bonsai2.5.service ;;
                bonsai2.5-27b-looped) svc=bonsai2.5-looped.service ;;
                bonsai2.5-27b-pq2) svc=bonsai2.5-pq2.service ;;
                bonsai2.5-27b-pq2-looped) svc=bonsai2.5-pq2-looped.service ;;
                bonsai2.5-27b-pq2-abliterated) svc=bonsai2.5-pq2-abliterated.service ;;
                qwen3.8-27b) svc=ninfer-df2.service ;;
                qwen3.8-27b-abliterated) svc=ninfer-df2-abliterated.service ;;
                qwen3.8-27b-coder390) svc=ninfer-df2-coder390.service ;;
                qwen3.8-27b-turbo) svc=ninfer-df2-turbo.service ;;
                qwen3.8-27b-qad) svc=ninfer-df2-qad.service ;;
                qwen4-35b-a3b-gsq-q3k) svc=ninfer-qwen4-gsq-q3k.service ;;
                qwen4-35b-a3b-gsq-q3k-looped) svc=ninfer-qwen4-gsq-q3k-looped.service ;;
                qwen4-35b-a3b-ud-iq4xs) svc=ninfer-qwen4-ud-iq4xs.service ;;
                qwen4-35b-a3b-ud-iq4xs-looped) svc=ninfer-qwen4-ud-iq4xs-looped.service ;;
                qwen4-35b-a3b-iq3xxs-uncensored) svc=ninfer-qwen4-iq3xxs-uncensored.service ;;
                qwen4-35b-a3b-iq3xxs-uncensored-looped) svc=ninfer-qwen4-iq3xxs-uncensored-looped.service ;;
                muse-glimmer-1.5|muse-glimmer-1.5-abliterated|nemochonk-nano) svc="ninfer-$mid.service" ;;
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
              if (unit && (unit.indexOf("ninfer-") === 0 || unit.indexOf("bonsai2") === 0)) {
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
          description = "ninfer v0.27.0-rtx3090 Qwen3.8-27B MTP3";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = conflictsFor "ninfer-df2.service";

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
              "NINFER_SPEC=mtp"
              "NINFER_DRAFT_TOKENS=3"
              # Listen on 0.0.0.0 so tailscale0 peers (Dell) can connect;
              # tailscale0-only firewall rule below keeps non-tailnet traffic blocked.
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=262144"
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
          description = "ninfer v0.27.0-rtx3090 Qwen3.8-27B MTP3 Turbo (Heretic Uncensored)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = conflictsFor "ninfer-df2-turbo.service";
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
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=262144"
              "NINFER_DEVICE_STATE_SLOTS=4"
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
          description = "ninfer v0.27.0-rtx3090 Qwen3.8-27B MTP3 (Huihui Abliterated)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = conflictsFor "ninfer-df2-abliterated.service";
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
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=262144"
              "NINFER_DEVICE_STATE_SLOTS=4"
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
          description = "ninfer v0.27.0-rtx3090 Qwen3.8-27B Coder390 (EfficientThink)";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = conflictsFor "ninfer-df2-coder390.service";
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
              "NINFER_CONCURRENCY=2"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=131072"
              "NINFER_DEVICE_STATE_SLOTS=2"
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
        systemd.services.ninfer-df2-qad = {
          description = "ninfer v0.27.0-rtx3090 Qwen3.8-27B NVFP4 QAD MTP3";
          after = ["network-online.target"];
          wants = ["network-online.target"];
          conflicts = conflictsFor "ninfer-df2-qad.service";
          serviceConfig = {
            Type = "simple";
            User = "ayin";
            WorkingDirectory = ninferRootFork;
            ExecCondition = pkgs.writeShellScript "ninfer-df2-qad-boot-gate" ''
              i=0
              until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
                i=$((i+1)); [ $i -gt 60 ] && exit 1
                sleep 1
              done
              echo "7c62491a31ce950f8ad2053861f03843dd1c75064028ab2e072607b6a8dadcb1  ${ninferRootFork}/models/qwen3_8_27b_nvfp4_qad.ninfer" \
                | ${pkgs.coreutils}/bin/sha256sum -c -
            '';
            Environment = let
              ld = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
            in [
              "PATH=${lib.makeBinPath [pkgs.bash pkgs.coreutils pkgs.gnused pkgs.gnugrep]}"
              "NINFER_HOT_EMBEDDING_ROWS=0"
              "CUDA_VISIBLE_DEVICES=GPU-a4e36250-873d-62c5-912e-fde18d238a6c"
              "LD_LIBRARY_PATH=${ld}"
              "NINFER_SPEC=mtp"
              "NINFER_DRAFT_TOKENS=3"
              "NINFER_HOST=0.0.0.0"
              "NINFER_PORT=${toString ninferPort}"
              "NINFER_FALLBACK=off"
              "NINFER_MODEL_ID=qwen3.8-27b-qad"
              "NINFER_CONCURRENCY=4"
              "NINFER_CONTEXT=65536"
              "NINFER_KV_CAPACITY=262144"
              "NINFER_DEVICE_STATE_SLOTS=4"
              "NINFER_SERVER=${ninferRootFork}/ninfer-serve"
            ];
            EnvironmentFile = "-/var/lib/ninfer/shape-ninfer-df2-qad.env";
            ExecStart = pkgs.writeShellScript "ninfer-df2-qad-start" ''
              export NINFER_MODEL="${ninferRootFork}/models/qwen3_8_27b_nvfp4_qad.ninfer"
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

        systemd.services.ninfer-qwen4-gsq-q3k = mkQwen4AllService {
          unitName = "ninfer-qwen4-gsq-q3k";
          modelId = "qwen4-35b-a3b-gsq-q3k";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO Q3_K (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-Q3_K-ninfer-v3.ninfer";
          sha256 = "228bd41d1e7f206c9c98d9ee6d92b07548285239f0ef25f3c93ad05fefb17b00";
          conc = 4;
          ctx = 65536;
        };
        systemd.services.ninfer-qwen4-gsq-q3k-looped = mkQwen4AllService {
          unitName = "ninfer-qwen4-gsq-q3k-looped";
          modelId = "qwen4-35b-a3b-gsq-q3k-looped";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO Q3_K Looped (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-Q3_K-ninfer-v3.ninfer";
          sha256 = "228bd41d1e7f206c9c98d9ee6d92b07548285239f0ef25f3c93ad05fefb17b00";
          conc = 4;
          ctx = 65536;
          extraArgs = "--loop-adapter ${ninferRootAll}/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer";
        };
        systemd.services.ninfer-qwen4-ud-iq4xs = mkQwen4AllService {
          unitName = "ninfer-qwen4-ud-iq4xs";
          modelId = "qwen4-35b-a3b-ud-iq4xs";
          description = "ninfer-all Qwen4-35B-A3B Unsloth UD-IQ4_XS (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer";
          sha256 = "27d44f12ff04f6609391fed9882408aea60644f7623cf0198d451cba17420e48";
          conc = 2;
          ctx = 65536;
        };
        systemd.services.ninfer-qwen4-ud-iq4xs-looped = mkQwen4AllService {
          unitName = "ninfer-qwen4-ud-iq4xs-looped";
          modelId = "qwen4-35b-a3b-ud-iq4xs-looped";
          description = "ninfer-all Qwen4-35B-A3B Unsloth UD-IQ4_XS Looped (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer";
          sha256 = "27d44f12ff04f6609391fed9882408aea60644f7623cf0198d451cba17420e48";
          conc = 1;
          ctx = 65536;
          extraArgs = "--loop-adapter ${ninferRootAll}/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer";
        };
        systemd.services.ninfer-qwen4-iq3xxs-uncensored = mkQwen4AllService {
          unitName = "ninfer-qwen4-iq3xxs-uncensored";
          modelId = "qwen4-35b-a3b-iq3xxs-uncensored";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO IQ3_XXS Uncensored (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer";
          sha256 = "bbcb5eb33261278e528545b193057efe8d8e542eda5c921015bea70895c9176a";
          conc = 8;
          ctx = 65536;
        };
        systemd.services.ninfer-qwen4-iq3xxs-uncensored-looped = mkQwen4AllService {
          unitName = "ninfer-qwen4-iq3xxs-uncensored-looped";
          modelId = "qwen4-35b-a3b-iq3xxs-uncensored-looped";
          description = "ninfer-all Qwen4-35B-A3B GSQ-RCO IQ3_XXS Uncensored Looped (BF16 n-gram)";
          modelFile = "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-Uncensored-ninfer-v3.ninfer";
          sha256 = "bbcb5eb33261278e528545b193057efe8d8e542eda5c921015bea70895c9176a";
          conc = 4;
          ctx = 65536;
          extraArgs = "--loop-adapter ${ninferRootAll}/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer";
        };

        systemd.services."ninfer-muse-glimmer-1.5" = mkTextService {
          modelId = "muse-glimmer-1.5";
          description = "ninfer-all Muse Glimmer 1.5 30B NVFP4";
          model = ninferMuseModel;
        };
        systemd.services."ninfer-muse-glimmer-1.5-abliterated" = mkTextService {
          modelId = "muse-glimmer-1.5-abliterated";
          description = "ninfer-all Muse Glimmer 1.5 30B NVFP4 (Abliterated)";
          model = ninferMuseAblModel;
        };
        systemd.services.ninfer-nemochonk-nano = let
          unit = mkTextService {
            modelId = "nemochonk-nano";
            description = "ninfer-all NemoChonk Nano 95B MXFP4 (direct SSD)";
            model = ninferNanoPath;
            ctx = 65536;
            # `on` refuses host staging; DMA share 1 sends all misses to the GPU.
            extraArgs = "--expert-residency disk --expert-direct on --expert-dma-share 1";
          };
        in
          unit // {
            serviceConfig = unit.serviceConfig // {
              ExecStartPre = ninferNanoPreflight;
              Restart = "no";
            };
          };

        systemd.services.bonsai2 = mkBonsaiAllService {
          unitName = "bonsai2";
          modelId = "bonsai2-27b";
          description = "ninfer-all Ternary Bonsai 2 27B PQ2_0";
          modelFile = "Ternary-Bonsai-2-27B-ninfer-v3.ninfer";
          sha256 = "cdc4810b0ff17c40d0f62cf214b6e0bcd08346e9eb05ca53371507037793c14a";
          conc = 8;
          ctx = 65536;
        };
        systemd.services.bonsai2-looped = mkBonsaiAllService {
          unitName = "bonsai2-looped";
          modelId = "bonsai2-27b-looped";
          description = "ninfer-all Ternary Bonsai 2 27B PQ2_0 Looped";
          modelFile = "Ternary-Bonsai-2-27B-ninfer-v3.ninfer";
          sha256 = "cdc4810b0ff17c40d0f62cf214b6e0bcd08346e9eb05ca53371507037793c14a";
          conc = 4;
          ctx = 65536;
          extraArgs = "--loop-adapter ${ninferRootAll}/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer";
        };
        systemd.services.bonsai2-abliterated = mkBonsaiAllService {
          unitName = "bonsai2-abliterated";
          modelId = "bonsai2-27b-abliterated";
          description = "ninfer-all Ternary Bonsai 2 27B Heretic Abliterated";
          modelFile = "bonsai2_27b_heretic.ninfer";
          sha256 = "99f94f44bed48892b7c5e1c4dc8349e0db8b4b44d2bd8ad7cd438cfc181de2fd";
          conc = 8;
          ctx = 65536;
        };
        systemd.services."bonsai2.5" = mkBonsaiAllService {
          unitName = "bonsai2.5";
          modelId = "bonsai2.5-27b";
          description = "ninfer-all Ternary Bonsai 2.5 27B PTQ1_0";
          modelFile = "Ternary-Bonsai-2.5-27B-PTQ1_0-ninfer-v3.ninfer";
          sha256 = "76cc0056489a279d046b0395deaa6840ad4ca1757dfd509c915e84c2d64237ed";
          conc = 8;
          ctx = 65536;
        };
        systemd.services."bonsai2.5-looped" = mkBonsaiAllService {
          unitName = "bonsai2.5-looped";
          modelId = "bonsai2.5-27b-looped";
          description = "ninfer-all Ternary Bonsai 2.5 27B PTQ1_0 Looped";
          modelFile = "Ternary-Bonsai-2.5-27B-PTQ1_0-ninfer-v3.ninfer";
          sha256 = "76cc0056489a279d046b0395deaa6840ad4ca1757dfd509c915e84c2d64237ed";
          conc = 8;
          ctx = 65536;
          extraArgs = "--loop-adapter ${ninferRootAll}/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer";
        };
        systemd.services."bonsai2.5-pq2" = mkBonsaiAllService {
          unitName = "bonsai2.5-pq2";
          modelId = "bonsai2.5-27b-pq2";
          description = "ninfer-all Ternary Bonsai 2.5 27B PQ2_0";
          modelFile = "Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer";
          sha256 = "476ed21eb4c0a99fee491eff111257d00514188c3e304a7b1fef7fd5941dc6b7";
          conc = 8;
          ctx = 65536;
        };
        systemd.services."bonsai2.5-pq2-looped" = mkBonsaiAllService {
          unitName = "bonsai2.5-pq2-looped";
          modelId = "bonsai2.5-27b-pq2-looped";
          description = "ninfer-all Ternary Bonsai 2.5 27B PQ2_0 Looped";
          modelFile = "Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer";
          sha256 = "476ed21eb4c0a99fee491eff111257d00514188c3e304a7b1fef7fd5941dc6b7";
          conc = 4;
          ctx = 65536;
          extraArgs = "--loop-adapter ${ninferRootAll}/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer";
        };
        systemd.services."bonsai2.5-pq2-abliterated" = mkBonsaiAllService {
          unitName = "bonsai2.5-pq2-abliterated";
          modelId = "bonsai2.5-27b-pq2-abliterated";
          description = "ninfer-all Ternary Bonsai 2.5 27B Heretic PQ2_0";
          modelFile = "Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PQ2_0-ninfer-v3.ninfer";
          sha256 = "9012507628c44ef95daea87106fa6ee43fa3642a25ded5aadabfe28b5f2aec1d";
          conc = 8;
          ctx = 65536;
        };
        # Tailscale firewall: open single ninfer port (:8092).
        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
          ninferPort
        ];
      }; # specialisation.homelab.configuration
    };
  };
}
