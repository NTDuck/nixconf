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
# PROFILE: profile.json next to this file is the llmux host profile, passed to
# llmux/llmuxd with `--profile` and installed at /etc/llmux/profile.json so
# the bare `llmux` CLI resolves the same profile by default. It carries the 18
# variants x 2 presets = 36 entries (`<variant>:sr` single-stream deep context,
# `<variant>:mr` 32k high concurrency), the shape ladders, aliases, and the
# default boot entry qwen4-35b-a3b:sr used by llmux-restore when state is empty.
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
      # the backend name.
      engineFor = name:
        if lib.hasPrefix "ash-" name
        then {
          engineBin = "${engineForkPkg}/bin/ninfer-serve";
          workingDir = "${engineForkPkg}";
          gate = gateAsh;
          memoryHigh = "10G";
          memoryMax = "12G";
        }
        else if name == "all"
        then {
          engineBin = "${engineAllRoot}/ninfer-serve";
          workingDir = "${engineAllRoot}";
          gate = gateAll;
          memoryHigh = "14G";
          memoryMax = "15G";
        }
        else if name == "muse"
        then {
          engineBin = "${engineMuseRoot}/ninfer-serve";
          workingDir = "${engineMuseRoot}";
          gate = gateMuse;
          memoryHigh = "14G";
          memoryMax = "15G";
        }
        else throw "llmux: no engine configured for backend ${name}";

      backendUnits = map (backend: backend.unit) profile.backends;

      backends =
        map (backend: let
          name = backend.name;
          port = portOf backend.base_url;
          engine = engineFor name;
        in {
          inherit name;
          unitKey = lib.removeSuffix ".service" backend.unit;
          service = {
            description = "llmuxd backend ${name}";
            after = ["network-online.target"];
            wants = ["network-online.target"];
            conflicts = lib.filter (unit: unit != backend.unit) backendUnits;
            serviceConfig = {
              Type = "simple";
              ExecStart = lib.escapeShellArgs [
                engine.engineBin
                "--host"
                "127.0.0.1"
                "--port"
                (toString port)
                "--models-preset"
                "${stateDir}/presets/${name}.ini"
              ];
              ExecStartPre = runtimePresetScript name;
              ExecCondition = engine.gate;
              WorkingDirectory = engine.workingDir;
              User = "ayin";
              Environment = [
                "PATH=${lib.makeBinPath [pkgs.bash pkgs.coreutils]}"
                "CUDA_VISIBLE_DEVICES=${gpuUuid}"
                "LD_LIBRARY_PATH=${lib.concatStringsSep ":" engineLibs}"
              ];
              MemoryHigh = engine.memoryHigh;
              MemoryMax = engine.memoryMax;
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
