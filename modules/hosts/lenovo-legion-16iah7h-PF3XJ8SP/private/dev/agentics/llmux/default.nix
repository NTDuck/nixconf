# llmux (RTX 3090 engines) — replacement for the per-model ninfer systemd units.
#
# 2026-12-29: the old one-unit-per-variant ninfer stack (bash CLI, per-unit
# EnvironmentFile shape overrides, polkit rule, restore unit) is replaced by
# llmux + three pooled backend daemons (llmuxd-<backend>.service). llmux
# owns state dir, polkit and boot restore; this module only supplies the
# artifact derivations, entries/flags, and the backends.
#
# BACKEND SPLIT (one daemon per engine distribution, so the per-variant
# sets keep their benchmarked binaries):
#   ash  — ninfer-3090 flake package (fork parser: no `--spec none`),
#          serves qwen3.8-27b base/+pi/+think-pi. The fork router rejects a
#          preset with two sections pointing at the same artifact file, so
#          ash is six single-entry daemons (sr/mr × base/pi/think-pi), named
#          ash-{base,pi,think-pi}-{sr,mr} on ports 8102-8107.
#   all  — ninfer-all release 2026-12-16.6, serves bonsai2.5 base/+loop/
#          +loop2.
#   muse — ninfer-all-muse release 2026-12-21.6 (newer runtime required by
#          Muse v4 / OpenUncensored / direct-SSD adapters, and by the
#          --qsa-indexer-dtype flag used by qwen4 loop variants), serves
#          bonsai+abl, qwen3.8+abl/+loop*, qwen4 base/+abl/+loop/+loop2/+loop4
#          and muse-glimmer-1.5.
#
# SHAPE TABLE: 18 variants x 2 presets = 36 entries; `<variant>-sr` is the
# single-stream deep-context shape, `<variant>-mr` the 32k high-concurrency
# shape. Bare variant names resolve to `-sr` (aliases below).
# Default boot entry is qwen4-35b-a3b-sr (the old ninfer-qwen4-a3b boot
# default). Engine versions/gates carry over from the ninfer module; the
# models are store paths whose hashes are verified at build time, so the
# boot gates only wait for the eGPU and check existence (no runtime sha256).
{
  den,
  inputs,
  ...
}: {
  den.aspects.lenovo-legion-16iah7h-PF3XJ8SP = {
    nixos = {
      pkgs,
      lib,
      ...
    }: let
      ninferForkPkg = inputs.ninfer-3090.packages.${pkgs.stdenv.hostPlatform.system}.default;

      ninferQwen38Model = pkgs.fetchurl {
        url = "https://huggingface.co/WarlaxZ/Qwen3.8-27B-NInfer-3090/resolve/d47f2732d369acaec76dc44228f67c72b081df2f/qwen3_8_27b.ninfer";
        hash = "sha256-fyoAhqBx7pMsZhBuFVLRGKhc/sjd7xPGelTNZKuzlwY=";
        curlOptsList = ["--http1.1"];
      };

      # ninfer-all 2026-12-16.6 (single-part cuda13.4 package, SHA256SUMS
      # checked at extraction; see the replaced ninfer module for the
      # release-churn history).
      ninferAllTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/2026-12-16.6/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-fd19e003b37b.tar.zst.001";
        hash = "sha256-5DtTtedCv1YXpBJ3VzaqsXb7J1N8/e6x5TQR1Mt7kaQ=";
      };

      ninferRootAll =
        pkgs.runCommand "ninfer-all-cuda13.4-fd19e003b37b" {
          nativeBuildInputs = [pkgs.zstd];
        } ''
          tar --zstd -xf ${ninferAllTarball}
          d=''$(ls -d ninfer-linux-x64-cuda13.4-* | head -1)
          cd "''$d"
          sha256sum -c SHA256SUMS.txt --quiet
          cp -r . $out/
          test -x $out/ninfer-serve || { ls -la $out; exit 1; }
          mkdir -p $out/models
          ln -s ${ninferBonsai25Pq2Model} $out/models/Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer
          ln -s ${ninferBonsaiLoopAdapter} $out/models/Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer
          ln -s ${ninferQwen4NgramBF16} $out/models/Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer
          ln -s ${ninferQwen4Iq4xsModel} $out/models/Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer
          ln -s ${ninferQwen4LoopAdapter} $out/models/Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer
        '';

      # Muse v4 / OpenUncensored direction adapters need a newer runtime.
      engineVersionMuse = "2026-12-21.6";
      ninferMuseTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/${engineVersionMuse}/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-babf34efadc3.tar.zst.001";
        hash = "sha256-KKwmmYVaYHEog1eZ6lQZmy8VWtEqY/fsBGPcnXv+hEM=";
      };
      ninferRootMuse =
        pkgs.runCommand "ninfer-all-muse-${engineVersionMuse}" {
          nativeBuildInputs = [pkgs.zstd];
        } ''
          mkdir -p "$out"
          tar --zstd -xf ${ninferMuseTarball} -C "$out" --strip-components=1
          cd "$out"
          sha256sum -c SHA256SUMS.txt --quiet
          test -x ninfer-serve
        '';

      fetchHf = repo: rev: file: hash:
        pkgs.fetchurl {
          url = "https://huggingface.co/${repo}/resolve/${rev}/${file}";
          inherit hash;
          curlOptsList = ["--http1.1"];
        };

      # Base checkpoints + runtime adapters (pinned as in the ninfer module).
      ninferBonsai25Pq2Model = fetchHf "WaveCut/Ternary-Bonsai-2.5-27B-PQ2_0-NInfer-all" "fae3159c6985" "Ternary-Bonsai-2.5-27B-PQ2_0-ninfer-v3.ninfer" "sha256-R27SHrTAqZ/uSR7/ERJX0AUUGIw+MEp7H+9/1ZQdxrc=";
      ninferBonsaiLoopAdapter = fetchHf "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all" "6a8e8efd080a" "Looped-Qwen3.8-27B-v3.1.2-adapter-ninfer-v3.ninfer" "sha256-iguJF1mtoZrgsYax5/zqxyxi6cypH8AcM817qMFQuBo=";

      atomicBonsai25Lora = fetchHf "AtomicChat/Ternary-Bonsai-2.5-27B-Uncensored-LoRA-GGUF" "26f8baddc1862c7387abb63ac9db33afecc273a4" "Ternary-Bonsai-2.5-27B-Uncensored-LoRA.gguf" "sha256-BXOgT6df+/ciguXP8TrpWwX+ZZi2U9KWxgB8/9uCQw0=";
      mrfakenameQwen38Lora = fetchHf "mrfakename/Qwen3.8-27B-abliterated" "e571f9ca4cf45471319e60bc7634126fd1b603e6" "abliteration-lora.gguf" "sha256-W/70i7HB5HVTwh9Ipxkv0NWQhcMIRsDCHg6jC8v7opk=";
      piQwen38Config = fetchHf "harness-hub/Qwen3.8-27B-pi-adapted" "e2cfb6e6300c344aa9d5dca5201fd0a90ec114d7" "adapter_config.json" "sha256-vwRs4X6c+wZRsfZPDRz50xLBQKqvA8Loo6NehGzTB9s=";
      piQwen38Weights = fetchHf "harness-hub/Qwen3.8-27B-pi-adapted" "e2cfb6e6300c344aa9d5dca5201fd0a90ec114d7" "adapter_model.safetensors" "sha256-hpsqCJiCwNrEaDmT8RCBvXDtwwsyxkqYjGiNasJreSo=";
      piQwen38LoraDir = pkgs.runCommand "qwen3.8-27b-pi-lora" {} ''
        mkdir -p $out
        ln -s ${piQwen38Config} $out/adapter_config.json
        ln -s ${piQwen38Weights} $out/adapter_model.safetensors
      '';
      thinkPiQwen38Config = fetchHf "harness-hub/Qwen3.8-27B-think-pi-adapted" "1bf7759c39831f13b21a0801d72bbd4b10cdb43b" "adapter_config.json" "sha256-YBMIqaMkx9lmTWx2+FWN0R9lxhE8FcwPpF+3tVROQ1c=";
      thinkPiQwen38Weights = fetchHf "harness-hub/Qwen3.8-27B-think-pi-adapted" "1bf7759c39831f13b21a0801d72bbd4b10cdb43b" "adapter_model.safetensors" "sha256-EAGBdwBP1stm8KBTyAo/sr5JZijJF7ijve76rvxmRT8=";
      thinkPiQwen38LoraDir = pkgs.runCommand "qwen3.8-27b-think-pi-lora" {} ''
        mkdir -p $out
        ln -s ${thinkPiQwen38Config} $out/adapter_config.json
        ln -s ${thinkPiQwen38Weights} $out/adapter_model.safetensors
      '';

      openUncensoredQwen4Lora = fetchHf "WaveCut/Qwen4-35B-A3B-OpenUncensored-LoRA-NInfer-all" "6fa19d983cd07143436567af08505e58d1526ca9" "Qwen4-35B-A3B-OpenUncensored.gguf" "sha256-XLV8fgIj+Z9/klA4GDbIAAJ3r3nHCndOHK7Fp+8YXac=";
      openUncensoredMuseLora = fetchHf "WaveCut/Muse-Glimmer-1.5-30B-OpenUncensored-LoRA-NInfer-all" "3506da389c480a863bf51bf24f1e3bb18486b65b" "Muse-Glimmer-1.5-30B-OpenUncensored.gguf" "sha256-BrobGdcMbTr84hu2WuDiVBopBhpa1kNQnHZcwtUQO1A=";

      ninferQwen4NgramBF16 = fetchHf "WaveCut/Qwen4-35B-A3B-ngram-table-NInfer-v3" "92204f96be61cf515011bebe002f70685f4e0f5c" "Qwen4-35B-A3B-ngram-table-BF16-ninfer-v3.ninfer" "sha256-La6CgpECiBUn1PhAEUZjjRIceEzb1iLddmHZpq49XHs=";
      ninferQwen4Iq4xsModel = fetchHf "WaveCut/Qwen4-35B-A3B-UD-IQ4_XS-NInfer-all" "4236d97bc763" "Qwen4-35B-A3B-UD-IQ4_XS-ninfer-v3.ninfer" "sha256-J9RPEv8E9mCTkf7ZiCQIrqYGRPdiPPAZjUUcuhdCDkg=";
      ninferQwen4LoopAdapter = fetchHf "WaveCut/Looped-Qwen4-35B-A3B-Adapter-NInfer-v3" "5e13a90626745128c0ba05af38695dee8b14ed58" "Looped-Qwen4-35B-A3B-adapter-ninfer-v3.ninfer" "sha256-dLZ4rHtoNwV55zL0H3I53mDtVtbseArWcbEO9BmOOAc=";

      ninferMuseModel = fetchHf "WaveCut/Muse-Glimmer-1.5-30B-NVFP4-NInfer-all" "b32b6fe6d142c19a99ed9be2dd739769bdecb654" "Muse-Glimmer-1.5-30B-NVFP4-ninferall-v4.ninfer" "sha256-gjPyStfD5sNXL3jLSUai+PjCsSQmq1ch457wj8Dehto=";

      llmuxPort = 8092;
      allPort = 8094;
      musePort = 8095;

      ninferLibs = [
        "/run/opengl-driver/lib"
      ];
      gpuUuid = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c";

      # Every flag value is a string (llmux renders key/value pairs as
      # `--<key> <value>`). Booleans must be spelled `true`/`false`: Nix's
      # toString yields "1" for true, which ninfer rejects (e.g. vision).
      flag = key: value: {
        inherit key;
        value =
          if builtins.isBool value
          then
            (
              if value
              then "true"
              else "false"
            )
          else toString value;
      };

      slotsFor = conc:
        if conc < 8
        then conc
        else 8;

      # --- per-variant flag sets (mirror the old ninfer unit args) ---

      qwen38ForkFlags = conc: [
        (flag "vision" true)
        (flag "vision-residency" "overlay")
        (flag "kv-dtype" "rk4v4")
        (flag "spec" "mtp")
        (flag "draft-tokens" 3)
        (flag "lm-head-draft" true)
        (flag "gdn-state-fp16" true)
        (flag "prefill-cublas" true)
        (flag "prefill-chunk" 2048)
        (flag "max-pending-requests" 16)
        (flag "pending-timeout-ms" 600000)
        (flag "hot-embedding-rows" 0)
        (flag "host-context-mib" 0)
        (flag "device-state-slots" (slotsFor conc))
        (flag "min-p" "0.03")
        (flag "presence-penalty" "0.5")
      ];

      # Fork parser defaults to no speculation; `--spec none` is rejected.
      qwen38PiFlags = loraName: loraDir: conc: [
        (flag "kv-dtype" "rk4v4")
        (flag "host-context-mib" 0)
        (flag "device-state-slots" (slotsFor conc))
        (flag "hot-embedding-rows" 0)
        (flag "gdn-state-fp16" true)
        (flag "prefill-chunk" 1024)
        (flag "lora" "${loraName}=${loraDir}")
        (flag "default-lora" loraName)
      ];

      qwen38MuseFlags = conc: [
        (flag "kv-resident" "all")
        (flag "kv-dtype" "rk4v4")
        (flag "host-kv-mib" 0)
        (flag "host-state-slots" 0)
        (flag "device-state-slots" (slotsFor conc))
        (flag "spec" "dflash2")
        (flag "draft-tokens" 7)
      ];

      qwen38AblFlags = conc:
        qwen38MuseFlags conc
        ++ [(flag "lora-scaled" "${mrfakenameQwen38Lora}:1.0")];

      qwen38LoopFlags = passes: conc:
        qwen38MuseFlags conc
        ++ [(flag "loop-adapter" "${ninferBonsaiLoopAdapter}")]
        ++ lib.optional (passes != null) (flag "loop-passes" passes);

      bonsaiFlags = conc:
        [
          (flag "kv-resident" "all")
          (flag "kv-dtype" "rk4v4")
          (flag "gdn-state-fp16" true)
          (flag "host-kv-mib" 0)
          (flag "host-state-slots" 0)
          (flag "device-state-slots" (slotsFor conc))
          (flag "spec" (
            if conc <= 8
            then "mtp"
            else "none"
          ))
        ]
        ++ lib.optional (conc <= 8) (flag "draft-tokens" 3);

      qwen4Flags = conc: [
        (flag "ngram-table" "${ninferQwen4NgramBF16}")
        (flag "ngram-residency" "disk")
        (flag "ngram-io" "direct")
        (flag "ngram-ram-mib" 0)
        (flag "expert-residency" "device")
        (flag "kv-resident" "all")
        (flag "host-kv-mib" 0)
        (flag "host-state-slots" 0)
        (flag "kv-dtype" "rk4v4")
        (flag "qsa-indexer-dtype" "int8")
        (flag "device-state-slots" (slotsFor conc))
        (flag "spec" "none")
      ];

      qwen4LoopFlags = passes: conc:
        qwen4Flags conc
        ++ [(flag "loop-adapter" "${ninferQwen4LoopAdapter}")]
        ++ lib.optional (passes != null) (flag "loop-passes" passes);

      # Text-only profile: stays on device, no multi-slot state.
      museGlimmerFlags = abl:
        [
          (flag "embedding-residency" "device")
          (flag "host-cache-mib" 0)
          (flag "spec" "none")
          (flag "lookup-ngram" 0)
          (flag "structured-output" true)
          (flag "kv-dtype" "rk4v4")
        ]
        ++ lib.optional abl (flag "lora" "${openUncensoredMuseLora}");

      # Shapes: sr = single-stream max context, mr = 32k high concurrency.
      variants = [
        {
          id = "bonsai2.5-27b-pq2";
          backend = "all";
          model = "${ninferBonsai25Pq2Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 16;
          };
          flags = bonsaiFlags;
        }
        {
          id = "bonsai2.5-27b-pq2+loop";
          backend = "all";
          model = "${ninferBonsai25Pq2Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 16;
          };
          flags = conc: bonsaiFlags conc ++ [(flag "loop-adapter" "${ninferBonsaiLoopAdapter}")];
        }
        {
          id = "bonsai2.5-27b-pq2+loop2";
          backend = "all";
          model = "${ninferBonsai25Pq2Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 16;
          };
          flags = conc:
            bonsaiFlags conc
            ++ [
              (flag "loop-adapter" "${ninferBonsaiLoopAdapter}")
              (flag "loop-passes" 2)
            ];
        }
        {
          id = "bonsai2.5-27b-pq2+abl";
          backend = "muse";
          model = "${ninferBonsai25Pq2Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 16;
          };
          flags = conc: bonsaiFlags conc ++ [(flag "lora-scaled" "${atomicBonsai25Lora}:1.25")];
        }
        {
          id = "qwen3.8-27b";
          backendFor = suffix: "ash-base-${suffix}";
          model = "${ninferQwen38Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 8;
          };
          flags = qwen38ForkFlags;
        }
        {
          id = "qwen3.8-27b+pi";
          backendFor = suffix: "ash-pi-${suffix}";
          model = "${ninferQwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 2;
          };
          flags = qwen38PiFlags "pi" "${piQwen38LoraDir}";
        }
        {
          id = "qwen3.8-27b+think-pi";
          backendFor = suffix: "ash-think-pi-${suffix}";
          model = "${ninferQwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 2;
          };
          flags = qwen38PiFlags "think-pi" "${thinkPiQwen38LoraDir}";
        }
        {
          id = "qwen3.8-27b+abl";
          backend = "muse";
          model = "${ninferQwen38Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 4;
          };
          flags = qwen38AblFlags;
        }
        {
          id = "qwen3.8-27b+loop";
          backend = "muse";
          model = "${ninferQwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 2;
          };
          flags = qwen38LoopFlags null;
        }
        {
          id = "qwen3.8-27b+loop2";
          backend = "muse";
          model = "${ninferQwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 4;
          };
          flags = qwen38LoopFlags 2;
        }
        {
          id = "qwen3.8-27b+loop4";
          backend = "muse";
          model = "${ninferQwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 2;
          };
          flags = qwen38LoopFlags 4;
        }
        {
          id = "qwen4-35b-a3b";
          backend = "muse";
          model = "${ninferQwen4Iq4xsModel}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 9;
          };
          flags = qwen4Flags;
        }
        {
          id = "qwen4-35b-a3b+abl";
          backend = "muse";
          model = "${ninferQwen4Iq4xsModel}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 9;
          };
          flags = conc: qwen4Flags conc ++ [(flag "lora" "${openUncensoredQwen4Lora}")];
        }
        {
          id = "qwen4-35b-a3b+loop";
          backend = "muse";
          model = "${ninferQwen4Iq4xsModel}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 4;
          };
          flags = qwen4LoopFlags null;
        }
        {
          id = "qwen4-35b-a3b+loop2";
          backend = "muse";
          model = "${ninferQwen4Iq4xsModel}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 6;
          };
          flags = qwen4LoopFlags 2;
        }
        {
          id = "qwen4-35b-a3b+loop4";
          backend = "muse";
          model = "${ninferQwen4Iq4xsModel}";
          sr = {
            context = 65536;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 4;
          };
          flags = qwen4LoopFlags 4;
        }
        {
          id = "muse-glimmer-1.5";
          backend = "muse";
          model = "${ninferMuseModel}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 29;
          };
          flags = _: museGlimmerFlags false;
        }
        {
          id = "muse-glimmer-1.5+abl";
          backend = "muse";
          model = "${ninferMuseModel}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 29;
          };
          flags = _: museGlimmerFlags true;
        }
      ];

      mkEntries = v:
        lib.zipListsWith (suffix: shape: {
          id = "${v.id}-${suffix}";
          backend =
            if v ? backendFor
            then v.backendFor suffix
            else v.backend;
          model = v.model;
          inherit (shape) context concurrency;
          flags = v.flags shape.concurrency;
        }) ["sr" "mr"] [v.sr v.mr];

      entries = lib.concatMap mkEntries variants;

      aliases = lib.listToAttrs (map (v: lib.nameValuePair v.id "${v.id}-sr") variants);

      # Boot gate: wait up to 60 s for the eGPU (thunderbolt enumerates after
      # multi-user.target), then confirm every artifact for that backend is
      # present. No runtime sha256: these are Nix store paths from
      # hash-pinned fetchurl derivations, verified at build time and immutable.
      mkGate = name: paths:
        pkgs.writeShellScript "llmuxd-${name}-gate" ''
          i=0
          until [ -e /dev/nvidia-uvm ] && [ -e /dev/nvidia1 ]; do
            i=$((i + 1))
            [ "$i" -gt 60 ] && exit 1
            ${pkgs.coreutils}/bin/sleep 1
          done
          for p in ${lib.concatStringsSep " " paths}; do
            [ -e "$p" ] || exit 1
          done
        '';

      gateAsh = mkGate "ash" [
        "${ninferQwen38Model}"
        "${piQwen38LoraDir}"
        "${thinkPiQwen38LoraDir}"
      ];
      gateAll = mkGate "all" [
        "${ninferBonsai25Pq2Model}"
        "${ninferBonsaiLoopAdapter}"
        "${ninferQwen4NgramBF16}"
        "${ninferQwen4Iq4xsModel}"
        "${ninferQwen4LoopAdapter}"
      ];
      gateMuse = mkGate "muse" [
        "${ninferBonsai25Pq2Model}"
        "${atomicBonsai25Lora}"
        "${ninferQwen38Model}"
        "${mrfakenameQwen38Lora}"
        "${ninferBonsaiLoopAdapter}"
        "${ninferQwen4NgramBF16}"
        "${ninferQwen4Iq4xsModel}"
        "${ninferQwen4LoopAdapter}"
        "${openUncensoredQwen4Lora}"
        "${ninferMuseModel}"
        "${openUncensoredMuseLora}"
      ];

      mkBackend = {
        name,
        port,
        engineBin,
        workingDir,
        gate,
        memoryHigh,
        memoryMax,
      }: {
        unit = "llmuxd-${name}.service";
        baseUrl = "http://127.0.0.1:${toString port}";
        enable = true;
        execStart = [engineBin];
        args = [
          "--host"
          "127.0.0.1"
          "--port"
          (toString port)
        ];
        user = "ayin";
        environment = {
          PATH = lib.makeBinPath [
            pkgs.bash
            pkgs.coreutils
          ];
          CUDA_VISIBLE_DEVICES = gpuUuid;
          LD_LIBRARY_PATH = lib.concatStringsSep ":" (ninferLibs ++ ["/run/opengl-driver/lib"]);
        };
        serviceConfig = {
          WorkingDirectory = workingDir;
          ExecCondition = gate;
          ReadWritePaths = "/var/lib/llmux";
          MemoryHigh = memoryHigh;
          MemoryMax = memoryMax;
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

      # Six single-entry ash daemons (sr/mr × base/pi/think-pi): the fork
      # router refuses two preset sections sharing one artifact path.
      ashBackendNames = lib.unique (map (e: e.backend) (lib.filter (e: lib.hasPrefix "ash-" e.backend) entries));
      ashBackends = lib.listToAttrs (
        lib.imap1 (i: name:
          lib.nameValuePair name (mkBackend {
            name = name;
            port = 8101 + i;
            engineBin = "${ninferForkPkg}/bin/ninfer-serve";
            workingDir = "${ninferForkPkg}";
            gate = gateAsh;
            memoryHigh = "10G";
            memoryMax = "12G";
          }))
        ashBackendNames
      );
    in {
      specialisation.homelab.configuration = {
        imports = [inputs.llmux.nixosModules.default];

        services.llmux = {
          enable = true;
          package = inputs.llmux.packages.${pkgs.stdenv.hostPlatform.system}.default;
          listenAddress = "0.0.0.0";
          port = llmuxPort;
          stateDir = "/var/lib/llmux";
          stateDirUser = "ayin";
          stateDirGroup = "root";
          stateDirMode = "0755";
          user = "root";
          group = "root";
          systemctlBin = "${pkgs.systemd}/bin/systemctl";
          readyPath = "/v1/models";
          readyEntryPath = "";
          readyRequireModel = true;
          switchTimeoutSecs = 180;
          pollIntervalMs = 500;
          probeTimeoutMs = 2000;
          maxBodyBytes = 67108864;
          defaultEntry = "qwen4-35b-a3b-sr";
          restoreOnBoot = true;
          aliases = aliases;
          entries = entries;
          polkit.enable = true;
          polkit.users = ["ayin"];
          backends =
            ashBackends
            // {
              all = mkBackend {
                name = "all";
                port = allPort;
                engineBin = "${ninferRootAll}/ninfer-serve";
                workingDir = "${ninferRootAll}";
                gate = gateAll;
                memoryHigh = "14G";
                memoryMax = "15G";
              };
              muse = mkBackend {
                name = "muse";
                port = musePort;
                engineBin = "${ninferRootMuse}/ninfer-serve";
                workingDir = "${ninferRootMuse}";
                gate = gateMuse;
                memoryHigh = "14G";
                memoryMax = "15G";
              };
            };
        };

        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [llmuxPort];
      };
    };
  };
}
