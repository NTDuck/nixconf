# llmux (RTX 3090 engines) — controller and backend units for local models.
#
# 2026-12-29: the legacy one-unit-per-variant stack (bash CLI, per-unit
# EnvironmentFile shape overrides, polkit rule, restore unit) is replaced by
# llmux + backend daemons (llmuxd-<backend>.service). llmux owns state dir,
# polkit and boot restore; this module supplies artifact paths, entries/flags,
# and the backends.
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
# SHAPE TABLE: 18 variants x 2 presets = 36 entries; `<variant>:sr` is the
# single-stream deep-context shape, `<variant>:mr` the 32k high-concurrency
# shape. Bare variant names resolve to `<variant>:sr` (aliases below).
# Per-entry shape ladders come from shape-table.json. Default boot entry is
# qwen4-35b-a3b:sr (the legacy qwen4 boot
# default). Model weights, adapters, n-gram tables and runtime state live
# under the per-user llmux root /home/ayin/.llmux (models/, adapters/,
# ngram/, state/); they are no longer Nix-store derivations or part of the
# system closure. Engine binaries still come from their pinned Nix packages.
# Gates only wait for the eGPU and check home-file existence (no runtime hash).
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
      engineForkPkg = inputs.ninfer-3090.packages.${pkgs.stdenv.hostPlatform.system}.default;

      # all backend engine 2026-12-16.6 (single-part cuda13.4 package,
      # SHA256SUMS checked at extraction).
      engineAllTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/2026-12-16.6/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-fd19e003b37b.tar.zst.001";
        hash = "sha256-5DtTtedCv1YXpBJ3VzaqsXb7J1N8/e6x5TQR1Mt7kaQ=";
      };

      engineAllRoot =
        pkgs.runCommand "ninfer-all-cuda13.4-fd19e003b37b" {
          nativeBuildInputs = [pkgs.zstd];
        } ''
          tar --zstd -xf ${engineAllTarball}
          d=''$(ls -d ninfer-linux-x64-cuda13.4-* | head -1)
          cd "''$d"
          sha256sum -c SHA256SUMS.txt --quiet
          cp -r . $out/
          test -x $out/ninfer-serve || { ls -la $out; exit 1; }
        '';

      # Muse v4 / OpenUncensored direction adapters need a newer runtime.
      engineVersionMuse = "2026-12-21.6";
      engineMuseTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/${engineVersionMuse}/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-babf34efadc3.tar.zst.001";
        hash = "sha256-KKwmmYVaYHEog1eZ6lQZmy8VWtEqY/fsBGPcnXv+hEM=";
      };
      engineMuseRoot =
        pkgs.runCommand "ninfer-all-muse-${engineVersionMuse}" {
          nativeBuildInputs = [pkgs.zstd];
        } ''
          mkdir -p "$out"
          tar --zstd -xf ${engineMuseTarball} -C "$out" --strip-components=1
          cd "$out"
          sha256sum -c SHA256SUMS.txt --quiet
          test -x ninfer-serve
        '';

      # 2026-12-30 migration: artifacts live under ~/.llmux instead of Nix
      # store fetchurl outputs. The home files were reflinked from the old
      # store artifacts (same bytes; btrfs shared extents) so this config no
      # longer references model derivations; old store copies are reclaimed
      # by GC after old system generations are pruned.
      llmuxHome = "/home/ayin/.llmux";
      qwen38Model = "${llmuxHome}/models/qwen3.8-27b/current_local_quant.ninfer";
      bonsai25Pq2Model = "${llmuxHome}/models/bonsai2.5-27b-pq2/pq2_0_mtp.ninfer";
      qwen4Iq4xsModel = "${llmuxHome}/models/qwen4-35b-a3b-iq4xs/ud_iq4_xs.ninfer";
      museModel = "${llmuxHome}/models/muse-glimmer-1.5/nvfp4.ninfer";
      loopAdapter = "${llmuxHome}/adapters/looped-qwen3.8-27b-v3.1.2-adapter.ninfer";
      qwen4LoopAdapter = "${llmuxHome}/adapters/looped-qwen4-35b-a3b-adapter.ninfer";
      bonsai25Lora = "${llmuxHome}/adapters/bonsai2.5-27b-pq2-uncensored-lora.gguf";
      qwen38AblLora = "${llmuxHome}/adapters/qwen3.8-27b-abliterated-lora.gguf";
      qwen38PiLoraDir = "${llmuxHome}/adapters/qwen3.8-27b-pi";
      qwen38ThinkPiLoraDir = "${llmuxHome}/adapters/qwen3.8-27b-think-pi";
      qwen4UncensoredLora = "${llmuxHome}/adapters/qwen4-35b-a3b-uncensored-lora.gguf";
      museUncensoredLora = "${llmuxHome}/adapters/muse-glimmer-1.5-uncensored-lora.gguf";
      qwen4NgramTable = "${llmuxHome}/ngram/qwen4-35b-a3b-ngram-table-bf16.ninfer";

      llmuxPort = 8092;
      allPort = 8094;
      musePort = 8095;

      engineLibs = [
        "/run/opengl-driver/lib"
      ];
      gpuUuid = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c";

      # Every flag value is a string (llmux renders key/value pairs as
      # `--<key> <value>`). Booleans must be spelled `true`/`false`: Nix's
      # toString yields "1" for true, which the engine rejects (e.g. vision).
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

      # --- per-variant engine flag sets ---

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
        ++ [(flag "lora-scaled" "${qwen38AblLora}:1.0")];

      qwen38LoopFlags = passes: conc:
        qwen38MuseFlags conc
        ++ [(flag "loop-adapter" "${loopAdapter}")]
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
        (flag "ngram-table" "${qwen4NgramTable}")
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
        ++ [(flag "loop-adapter" "${qwen4LoopAdapter}")]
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
        ++ lib.optional abl (flag "lora" "${museUncensoredLora}");

      # Shapes: sr = single-stream max context, mr = 32k high concurrency.
      # Measured shape ladders live in shape-table.json; the sr/mr defaults
      # above are appended when the table lacks them.
      shapeTable = builtins.fromJSON (builtins.readFile ./shape-table.json);

      variants = [
        {
          id = "bonsai2.5-27b-pq2";
          backend = "all";
          model = "${bonsai25Pq2Model}";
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
          model = "${bonsai25Pq2Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 16;
          };
          flags = conc: bonsaiFlags conc ++ [(flag "loop-adapter" "${loopAdapter}")];
        }
        {
          id = "bonsai2.5-27b-pq2+loop2";
          backend = "all";
          model = "${bonsai25Pq2Model}";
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
              (flag "loop-adapter" "${loopAdapter}")
              (flag "loop-passes" 2)
            ];
        }
        {
          id = "bonsai2.5-27b-pq2+abl";
          backend = "muse";
          model = "${bonsai25Pq2Model}";
          sr = {
            context = 262144;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 16;
          };
          flags = conc: bonsaiFlags conc ++ [(flag "lora-scaled" "${bonsai25Lora}:1.25")];
        }
        {
          id = "qwen3.8-27b";
          backendFor = suffix: "ash-base-${suffix}";
          model = "${qwen38Model}";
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
          model = "${qwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 2;
          };
          flags = qwen38PiFlags "pi" "${qwen38PiLoraDir}";
        }
        {
          id = "qwen3.8-27b+think-pi";
          backendFor = suffix: "ash-think-pi-${suffix}";
          model = "${qwen38Model}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 2;
          };
          flags = qwen38PiFlags "think-pi" "${qwen38ThinkPiLoraDir}";
        }
        {
          id = "qwen3.8-27b+abl";
          backend = "muse";
          model = "${qwen38Model}";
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
          model = "${qwen38Model}";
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
          model = "${qwen38Model}";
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
          model = "${qwen38Model}";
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
          model = "${qwen4Iq4xsModel}";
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
          model = "${qwen4Iq4xsModel}";
          sr = {
            context = 131072;
            concurrency = 1;
          };
          mr = {
            context = 32768;
            concurrency = 9;
          };
          flags = conc: qwen4Flags conc ++ [(flag "lora" "${qwen4UncensoredLora}")];
        }
        {
          id = "qwen4-35b-a3b+loop";
          backend = "muse";
          model = "${qwen4Iq4xsModel}";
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
          model = "${qwen4Iq4xsModel}";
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
          model = "${qwen4Iq4xsModel}";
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
          model = "${museModel}";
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
          model = "${museModel}";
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

      shapeKey = s: "${toString s.context}x${toString s.concurrency}";

      shapesFor = v: let
        tableShapes = shapeTable.${v.id} or [];
        present = map shapeKey tableShapes;
        missingDefaults = lib.filter (s: !(lib.elem (shapeKey s) present)) [v.sr v.mr];
      in
        map (
          s:
            {
              inherit (s) context concurrency;
              flags = v.flags s.concurrency;
            }
            // lib.optionalAttrs ((s.throughput or "") != "") {
              inherit (s) throughput;
            }
        )
        (tableShapes ++ missingDefaults);

      hf = repo: "https://huggingface.co/${repo}";

      modelUrls = {
        "bonsai2.5-27b-pq2" = hf "WaveCut/Ternary-Bonsai-2.5-27B-PQ2_0-NInfer-all";
        "qwen3.8-27b" = hf "WarlaxZ/Qwen3.8-27B-NInfer-3090";
        "qwen4-35b-a3b" = hf "WaveCut/Qwen4-35B-A3B-UD-IQ4_XS-NInfer-all";
        "muse-glimmer-1.5" = hf "WaveCut/Muse-Glimmer-1.5-30B-NVFP4-NInfer-all";
      };

      adapterRepos = {
        "bonsai2.5-27b-pq2" = {
          abl = "AtomicChat/Ternary-Bonsai-2.5-27B-Uncensored-LoRA-GGUF";
          loop = "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all";
          loop2 = "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all";
        };
        "qwen3.8-27b" = {
          abl = "mrfakename/Qwen3.8-27B-abliterated";
          pi = "harness-hub/Qwen3.8-27B-pi-adapted";
          "think-pi" = "harness-hub/Qwen3.8-27B-think-pi-adapted";
          loop = "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all";
          loop2 = "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all";
          loop4 = "WaveCut/Looped-Qwen3.8-27B-Adapter-NInfer-all";
        };
        "qwen4-35b-a3b" = {
          abl = "WaveCut/Qwen4-35B-A3B-OpenUncensored-LoRA-NInfer-all";
          loop = "WaveCut/Looped-Qwen4-35B-A3B-Adapter-NInfer-v3";
          loop2 = "WaveCut/Looped-Qwen4-35B-A3B-Adapter-NInfer-v3";
          loop4 = "WaveCut/Looped-Qwen4-35B-A3B-Adapter-NInfer-v3";
        };
        "muse-glimmer-1.5" = {
          abl = "WaveCut/Muse-Glimmer-1.5-30B-OpenUncensored-LoRA-NInfer-all";
        };
      };

      baseVariant = id: lib.head (lib.splitString "+" id);

      adapterUrlsFor = id:
        map (token: hf adapterRepos.${baseVariant id}.${token}) (
          lib.drop 1 (lib.splitString "+" id)
        );

      mkEntries = v: let
        shapes = shapesFor v;
      in
        lib.zipListsWith (suffix: shape: {
          id = "${v.id}:${suffix}";
          backend =
            if v ? backendFor
            then v.backendFor suffix
            else v.backend;
          model = v.model;
          model_url = modelUrls.${baseVariant v.id};
          adapter_urls = adapterUrlsFor v.id;
          inherit (shape) context concurrency;
          flags = v.flags shape.concurrency;
          inherit shapes;
        }) ["sr" "mr"] [v.sr v.mr];

      entries = lib.concatMap mkEntries variants;

      aliases = lib.listToAttrs (map (v: lib.nameValuePair v.id "${v.id}:sr") variants);

      # Boot gate: wait up to 60 s for the eGPU (thunderbolt enumerates after
      # multi-user.target), then confirm every artifact for that backend is
      # present under ~/.llmux. No runtime sha256: these are local files
      # migrated from the hash-pinned store artifacts, not Nix derivations.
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
        "${qwen38Model}"
        "${qwen38PiLoraDir}/adapter_config.json"
        "${qwen38PiLoraDir}/adapter_model.safetensors"
        "${qwen38ThinkPiLoraDir}/adapter_config.json"
        "${qwen38ThinkPiLoraDir}/adapter_model.safetensors"
      ];
      gateAll = mkGate "all" [
        "${bonsai25Pq2Model}"
        "${loopAdapter}"
        "${qwen4NgramTable}"
        "${qwen4Iq4xsModel}"
        "${qwen4LoopAdapter}"
      ];
      gateMuse = mkGate "muse" [
        "${bonsai25Pq2Model}"
        "${bonsai25Lora}"
        "${qwen38Model}"
        "${qwen38AblLora}"
        "${loopAdapter}"
        "${qwen4NgramTable}"
        "${qwen4Iq4xsModel}"
        "${qwen4LoopAdapter}"
        "${qwen4UncensoredLora}"
        "${museModel}"
        "${museUncensoredLora}"
      ];

      mkBackend = {
        name,
        port,
        engineBin,
        workingDir,
        gate,
        memoryHigh,
        memoryMax,
        url,
      }: {
        unit = "llmuxd-${name}.service";
        baseUrl = "http://127.0.0.1:${toString port}";
        inherit url;
        enable = true;
        runtimePreset = true;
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
          LD_LIBRARY_PATH = lib.concatStringsSep ":" (engineLibs ++ ["/run/opengl-driver/lib"]);
        };
        serviceConfig = {
          WorkingDirectory = workingDir;
          ExecCondition = gate;
          MemoryHigh = memoryHigh;
          MemoryMax = memoryMax;
          LimitMEMLOCK = "infinity";
          Restart = "on-failure";
          RestartSec = "10s";
          TimeoutStopSec = "5min";
          # Model/adapters/ngram live under ~/.llmux; keep them read-only via
          # ProtectSystem=strict while allowing the home directory path.
          ProtectHome = false;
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
            engineBin = "${engineForkPkg}/bin/ninfer-serve";
            workingDir = "${engineForkPkg}";
            gate = gateAsh;
            memoryHigh = "10G";
            memoryMax = "12G";
            url = "https://github.com/ashalliants/ninfer-3090";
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
          stateDir = "${llmuxHome}/state";
          stateDirUser = "ayin";
          stateDirGroup = "users";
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
          defaultEntry = "qwen4-35b-a3b:sr";
          restoreOnBoot = true;
          aliases = aliases;
          entries = entries;
          polkit.enable = true;
          polkit.users = ["ayin"];
          serviceConfig = {
            ProtectHome = false;
            ReadWritePaths = ["${llmuxHome}/state"];
          };
          backends =
            ashBackends
            // {
              all = mkBackend {
                name = "all";
                port = allPort;
                engineBin = "${engineAllRoot}/ninfer-serve";
                workingDir = "${engineAllRoot}";
                gate = gateAll;
                memoryHigh = "14G";
                memoryMax = "15G";
                url = "https://github.com/iamwavecut/ninfer-all";
              };
              muse = mkBackend {
                name = "muse";
                port = musePort;
                engineBin = "${engineMuseRoot}/ninfer-serve";
                workingDir = "${engineMuseRoot}";
                gate = gateMuse;
                memoryHigh = "14G";
                memoryMax = "15G";
                url = "https://github.com/iamwavecut/ninfer-all";
              };
            };
        };

        systemd.tmpfiles.rules = [
          "d ${llmuxHome} 0755 ayin users -"
          "d ${llmuxHome}/models 0755 ayin users -"
          "d ${llmuxHome}/adapters 0755 ayin users -"
          "d ${llmuxHome}/ngram 0755 ayin users -"
          "d ${llmuxHome}/cache 0755 ayin users -"
          "d ${llmuxHome}/logs 0755 ayin users -"
        ];

        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [llmuxPort];
      };
    };
  };
}
