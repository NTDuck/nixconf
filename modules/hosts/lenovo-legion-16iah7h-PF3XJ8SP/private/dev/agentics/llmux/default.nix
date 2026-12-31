# llmux (RTX 3090 engines) — controller and backend units for local models.
#
# 2026-12-29: the legacy one-unit-per-variant stack (bash CLI, per-unit
# EnvironmentFile shape overrides, polkit rule, restore unit) is replaced by
# llmux + backend daemons (llmuxd-<backend>.service). llmux owns state dir,
# polkit and boot restore; this module supplies artifact paths and the
# backends, and installs the policy rule for llmux's systemd unit management.
#
# BACKEND SPLIT (one daemon per engine distribution, so the per-variant
# sets keep their benchmarked binaries):
#   ash  — ninfer-3090 flake package (fork parser: no `--spec none`),
#          serves qwen3.8-27b base/+pi/+think-pi SR and +pi/+think-pi MR.
#          The fork router rejects a preset with two sections pointing at
#          the same artifact file, so ash uses single-entry daemons, named
#          ash-{base,pi,think-pi}-{sr,mr} on ports 8102-8107.
#   all  — ninfer-all release 2026-12-16.6, serves bonsai2.5 base/+loop/
#          +loop2 SR entries.
#   muse — ninfer-all 2026-12-30.4 (newer runtime required by GSQ-RCO MR
#          quants and Muse v4 / OpenUncensored / direct-SSD adapters, and by
#          the --qsa-indexer-dtype flag used by qwen4 loop variants), serves
#          Bonsai SR +abl and PTQ1 MR entries, Qwen3.8 SR +abl/+loop* and
#          Swift-1.5 IQ2_S MR entries, Qwen4 SR and UD-IQ1_S MR entries, and
#          Muse Glimmer SR and IQ2_S host-embedding MR entries.
#   minicpm — llama.cpp b13762 prebuilt CUDA 12.8 (text+vision only; NInfer
#          has no sm86 build for MiniCPM-o 5.5), serves MiniCPM-o 5.5
#          Q3_K_M + mmproj on port 8096.
#
# PROFILE: profile.json next to this file is the llmux host profile, passed to
# llmux/llmuxd with `--profile` and installed at /etc/llmux/profile.json so
# the bare `llmux` CLI resolves the same profile by default. It carries the 19
# variants x 2 presets = 38 entries (`<variant>:sr` single-stream deep context,
# `<variant>:mr` 32k high concurrency), the shape ladders, aliases, and the
# default boot entry qwen4-35b-a3b:sr used by llmux-restore when state is empty.
# 2026-12-30: MR entries use smaller quants on the newer muse engine; SR
# keeps the original quants. 2026-12-31: MR further hyperoptimized for
# concurrency: Bonsai PTQ1_0 with host embedding/prefill-chunk 128, Qwen3.8
# Swift-1.5 IQ2_S, Qwen4 UD-IQ1_S, and Muse IQ2_S with host embedding, plus
# sk2v2 KV and device-only snapshots; measured 32K caps reach 64.
# MiniCPM-o 5.5 is text+vision (llama.cpp does not support audio/TTS).
# Model weights, adapters, n-gram tables and runtime state live under the
# per-user llmux root /home/ayin/.llmux (models/, adapters/, ngram/, state/);
# they are not Nix-store derivations or part of the system closure. Engine
# binaries still come from their pinned Nix packages. Gates only wait for the
# eGPU and check home-file existence (no runtime hash).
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
      llmuxPkg = inputs.llmux.packages.${pkgs.stdenv.hostPlatform.system}.default;

      profileFile = "${inputs.self}/modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private/dev/agentics/llmux/profile.json";
      profile = builtins.fromJSON (builtins.readFile profileFile);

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

      # Muse GSQ-RCO IQ2_S (WaveCut release) requires NInfer-all >= 2026-12-23.1;
      # pin the latest 2026-12-30 build, which also keeps the v4 direction
      # adapter path used by the other Muse entries.
      engineVersionMuse = "2026-12-30.4";
      engineMuseTarball = pkgs.fetchurl {
        url = "https://github.com/iamwavecut/ninfer-all/releases/download/${engineVersionMuse}/ninfer-linux-x64-cuda13.4-sm75-80-86-89-120a-9547c8a821a8.tar.zst";
        hash = "sha256-/eSpTIsnFFIXvyASyyIG5ygH4cPU/YZ95hExio6gguE=";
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

      # 2026-12-30: NInfer does not support MiniCPM-o 5.5 on sm86; llama.cpp
      # b13762 provides text+vision only (audio/TTS unsupported on the 3090
      # path), so this non-ninfer backend is a deliberate exception.
      llamaCppTarball = pkgs.fetchurl {
        url = "https://github.com/ggml-org/llama.cpp/releases/download/b13762/llama-b13762-bin-ubuntu-cuda-12.8-x64.tar.gz";
        hash = "sha256-4sOZdUqD9E7VthrPxbCQ1YSZFuQcKGXE7/+CGpMJaKE=";
      };
      llamaCudartTarball = pkgs.fetchurl {
        url = "https://github.com/ggml-org/llama.cpp/releases/download/b13762/cudart-llama-b13762-bin-ubuntu-cuda-12.8-x64.tar.gz";
        hash = "sha256-ZLE37tC/wexxzOd87n4ZXzZ3buqet840yTFOw21opDY=";
      };
      llamaCppRoot = pkgs.runCommand "llama.cpp-b13762-cuda12.8" {} ''
        mkdir -p "$out/cudart"
        tar -xzf ${llamaCppTarball} -C "$out" --strip-components=1
        tar -xzf ${llamaCudartTarball} -C "$out/cudart" --strip-components=1
        test -x "$out/llama-server"
        test -e "$out/cudart/libcudart.so.12"
      '';
      llamaServerBin = pkgs.writeShellScriptBin "llama-server-minicpm" ''
        export LD_LIBRARY_PATH="${llamaCppRoot}:${llamaCppRoot}/cudart:${pkgs.stdenv.cc.cc.lib}/lib:${pkgs.openssl.out}/lib:/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        exec ${llamaCppRoot}/llama-server "$@"
      '';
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
      qwen38SwiftIq2sModel = "${llmuxHome}/models/qwen3.8-27b-swift1.5-iq2s/swift15_iq2s_mtp.ninfer";
      bonsai25Ptq1Model = "${llmuxHome}/models/bonsai2.5-27b-ptq1/ptq1_0_mtp.ninfer";
      qwen4Iq1sModel = "${llmuxHome}/models/qwen4-35b-a3b-iq1s/Qwen4-35B-A3B-UD-IQ1_S-ninfer-v3.ninfer";
      museIq2sModel = "${llmuxHome}/models/muse-glimmer-1.5-gsq-rco-iq2s/gsq_rco_iq2_s.ninfer";
      minicpmModel = "${llmuxHome}/models/minicpm-o-5.5/MiniCPM-o-5_5.Q3_K_M.gguf";
      minicpmMmproj = "${llmuxHome}/models/minicpm-o-5.5/MiniCPM-o-5_5.mmproj-q8_0.gguf";

      stateDir = "${llmuxHome}/state";
      llmuxPort = lib.toInt (lib.last (lib.splitString ":" profile.listen));

      engineLibs = [
        "/run/opengl-driver/lib"
      ];
      gpuUuid = "GPU-a4e36250-873d-62c5-912e-fde18d238a6c";

      portOf = baseUrl: lib.toInt (lib.last (lib.splitString ":" baseUrl));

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
        "${qwen38SwiftIq2sModel}"
        "${bonsai25Ptq1Model}"
        "${qwen4Iq1sModel}"
        "${museIq2sModel}"
      ];
      gateMiniCpm = mkGate "minicpm" [
        "${minicpmModel}"
        "${minicpmMmproj}"
      ];

      runtimePresetScript = name:
        pkgs.writeShellScript "llmux-runtime-preset-${name}" ''
          set -eu
          tmp=${lib.escapeShellArg "${stateDir}/presets/${name}.ini.tmp"}
          ${llmuxPkg}/bin/llmux --profile ${profileFile} __render-preset --state ${lib.escapeShellArg name} > "$tmp"
          mv -f -- "$tmp" ${lib.escapeShellArg "${stateDir}/presets/${name}.ini"}
        '';

      # Profile backends decide unit names, ports and which entries they
      # serve; the engine distribution (binary, gate, memory bounds) follows
      # the backend name. Every engine receives explicit --host/--port from
      # the profile backend base_url: preset-mode ninfer-serve otherwise
      # defaults to 127.0.0.1:8080 and llmuxd gets connection refused.
      engineFor = name: port:
        if lib.hasPrefix "ash-" name
        then {
          engineBin = "${engineForkPkg}/bin/ninfer-serve";
          workingDir = "${engineForkPkg}";
          gate = gateAsh;
          preset = true;
          extraArgs = ["--host" "127.0.0.1" "--port" (toString port)];
          memoryHigh = "10G";
          memoryMax = "12G";
        }
        else if name == "all"
        then {
          engineBin = "${engineAllRoot}/ninfer-serve";
          workingDir = "${engineAllRoot}";
          gate = gateAll;
          preset = true;
          extraArgs = ["--host" "127.0.0.1" "--port" (toString port)];
          memoryHigh = "14G";
          memoryMax = "15G";
        }
        else if name == "muse"
        then {
          engineBin = "${engineMuseRoot}/ninfer-serve";
          workingDir = "${engineMuseRoot}";
          gate = gateMuse;
          preset = true;
          extraArgs = ["--host" "127.0.0.1" "--port" (toString port)];
          memoryHigh = "14G";
          memoryMax = "15G";
        }
        else if name == "minicpm"
        then {
          engineBin = "${llamaServerBin}/bin/llama-server-minicpm";
          workingDir = "/home/ayin/.llmux/models/minicpm-o-5.5";
          gate = gateMiniCpm;
          preset = false;
          extraArgs = [
            "--host"
            "127.0.0.1"
            "--port"
            (toString port)
            "--model"
            minicpmModel
            "--mmproj"
            minicpmMmproj
            "--alias"
            "minicpm-o-5.5,minicpm-o-5.5:sr,minicpm-o-5.5:mr"
            "--ctx-size"
            "262144"
            "--parallel"
            "1"
            "--gpu-layers"
            "99"
            "--flash-attn"
            "on"
            "--cache-type-k"
            "q8_0"
            "--cache-type-v"
            "q8_0"
            "--jinja"
          ];
        }
        else throw "llmux: no engine configured for backend ${name}";

      backendUnits = map (backend: backend.unit) profile.backends;

      backends =
        map (backend: let
          name = backend.name;
          port = portOf backend.base_url;
          engine = engineFor name port;
        in {
          inherit name;
          unitKey = lib.removeSuffix ".service" backend.unit;
          service = {
            description = "llmuxd backend ${name}";
            after = ["network-online.target"];
            wants = ["network-online.target"];
            conflicts = lib.filter (unit: unit != backend.unit) backendUnits;
            serviceConfig =
              {
                Type = "simple";
                ExecStart = lib.escapeShellArgs ([engine.engineBin] ++ engine.extraArgs ++ lib.optionals engine.preset ["--models-preset" "${stateDir}/presets/${name}.ini"]);
                ExecCondition = engine.gate;
                WorkingDirectory = engine.workingDir;
                User = "ayin";
                Environment = [
                  "PATH=${lib.makeBinPath [pkgs.bash pkgs.coreutils]}"
                  "CUDA_VISIBLE_DEVICES=${gpuUuid}"
                  "LD_LIBRARY_PATH=${lib.concatStringsSep ":" engineLibs}"
                ];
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
              }
              // lib.optionalAttrs engine.preset {
                ExecStartPre = runtimePresetScript name;
                MemoryHigh = engine.memoryHigh;
                MemoryMax = engine.memoryMax;
              };
          };
        })
        profile.backends;

      stateEntry = "${stateDir}/active-entry";
      stateShape = "${stateDir}/active-shape";
      restoreCli = "${llmuxPkg}/bin/llmux --profile ${profileFile}";

      restoreScript = pkgs.writeShellScript "llmux-restore" ''
        if [ -s ${lib.escapeShellArg stateEntry} ]; then
          entry="$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg stateEntry})"
          if [ -s ${lib.escapeShellArg stateShape} ]; then
            shape="$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg stateShape})"
            ${restoreCli} switch "$entry" "$shape"
          else
            ${restoreCli} switch "$entry"
          fi
        else
          ${restoreCli} switch qwen4-35b-a3b:sr
        fi || echo "llmux-restore failed" >&2
        exit 0
      '';

      polkitRule = ''
        polkit.addRule(function(action, subject) {
          if (action.id === "org.freedesktop.systemd1.manage-units") {
            var units = [${lib.concatMapStringsSep ", " (unit: ''"${unit}"'') backendUnits}];
            var users = ["ayin"];
            var unit = action.lookup("unit");
            if (units.indexOf(unit) >= 0 && users.indexOf(subject.user) >= 0) {
              return polkit.Result.YES;
            }
          }
        });
      '';
    in {
      specialisation.homelab.configuration = {
        environment.systemPackages = [llmuxPkg];
        environment.etc."llmux/profile.json".source = profileFile;

        systemd.services =
          lib.listToAttrs (map (backend: lib.nameValuePair backend.unitKey backend.service) backends)
          // {
            llmuxd = {
              description = "llmuxd model multiplexer";
              wantedBy = ["multi-user.target"];
              after = ["network-online.target" "llmux-restore.service"];
              wants = ["network-online.target" "llmux-restore.service"];
              serviceConfig = {
                ExecStart = "${llmuxPkg}/bin/llmuxd --profile ${profileFile}";
                Restart = "on-failure";
                User = "root";
                Group = "root";
                ProtectSystem = "full";
                ProtectHome = false;
                PrivateTmp = true;
                NoNewPrivileges = true;
                ReadWritePaths = [stateDir];
              };
            };
            llmux-restore = {
              description = "Restore the llmuxd backend active at last shutdown";
              wantedBy = ["multi-user.target"];
              after = ["network-online.target"];
              wants = ["network-online.target"];
              serviceConfig = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = restoreScript;
              };
            };
          };

        security.polkit.extraConfig = polkitRule;

        systemd.tmpfiles.rules = [
          "d ${llmuxHome} 0755 ayin users -"
          "d ${llmuxHome}/models 0755 ayin users -"
          "d ${llmuxHome}/adapters 0755 ayin users -"
          "d ${llmuxHome}/ngram 0755 ayin users -"
          "d ${llmuxHome}/cache 0755 ayin users -"
          "d ${llmuxHome}/logs 0755 ayin users -"
          "d ${stateDir} 0755 ayin users -"
          "d ${stateDir}/presets 0755 ayin users -"
        ];

        networking.firewall.interfaces.tailscale0.allowedTCPPorts = [llmuxPort];
      };
    };
  };
}
