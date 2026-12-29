# DELL omp client: models.yml points ninfer at LEGION over the tailnet.
#
# Why: DELL has no GPU worth loading 27B on (Intel HD 520); legion serves
# llmux on 0.0.0.0:8092 with the tailscale0-only firewall open
# (modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private/dev/agentics/llmux/default.nix,
# 2026-10-10 main-engine switch). MagicDNS resolves the host
# (lenovo-legion-16iah7h-pf3xj8sp.taild3be63.ts.net, verified 2026-09-20),
# but the bare name is enough and keeps working if the tailnet is renamed.
#
# MODELS.YML ON ALL SPECS (2026-10-16 user request): ninfer entry is
# active on the default generation too (previously gated to "remote"
# specialisation), enabling Dell clients to access Qwen 3.8 27B on legion
# over tailnet across all sessions, including ssh.
#
# PROVIDERS (2026-10-16): models.yml carries both the NetMind codev models
# (MiniMax M3, GLM 5.3 Flash) and the legion ninfer provider (Qwen 3.8 / 35B).
# sessionVariables/pi-reasonix extension come from the shared
# dev.agentics.harnesses.oh-my-pi aspect; this file pins models and windows.
#
# 2026-10-19: `ompl` added on Dell host with parity to Legion's ompl,
# pointing to the remote ninfer models on Legion over Tailscale / ssh.
{
  den,
  inputs,
  lib,
  ...
}: {
  den.aspects.dell-latitude-E7270-H836QF2 = {
    homeManager = {
      osConfig,
      pkgs,
      lib,
      ...
    }: let
      yaml = pkgs.formats.yaml {};

      # omp release binary (2026-11-09): upstream omp-linux-x64, hash-
      # pinned in packages/omp/release.nix, interpreter-only patchelf to the
      # store glibc.
      # Download-only on bumps — no more llm-agents source build.
      ompBinPath =
        import "${inputs.self}/packages/omp/release.nix" {inherit pkgs lib inputs;};

      # Caps Gemini models from default 1M to 256k contextWindow across all active
      # Gemini-bearing providers (2026-10-18 user request).
      geminiOverrides = import "${inputs.self}/packages/omp/gemini-overrides.nix";

      # Consolidated llmux router on legion (port 8092 over tailscale0).
      # Single provider hosting all canonical model variants. Legion's
      # llmux router on :8092 serves whichever entry is active. 2026-11-11:
      # ids synced with legion's `ninfer list` contract (bonsai2 ->
      # Ternary-Bonsai-2-27B, alphabetical). 2026-11-11: coder390 re-added —
      # reconverted from official HF BF16 (old pin was gguf_blocks_v1,
      # see llmux/default.nix + conversion-assessment.md).
      ninferProvider = {
        baseUrl = "http://lenovo-legion-16iah7h-pf3xj8sp:8092/v1";
        api = "openai-completions";
        auth = "none";

        models = [
          {
            id = "bonsai2.5-27b-pq2";
            name = "Ternary-Bonsai-2.5-27B-PQ2_0";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 262144;
            maxTokens = 65536;
          }
          {
            id = "bonsai2.5-27b-pq2+abl";
            name = "Ternary-Bonsai-2.5-27B-PQ2_0 (AtomicChat Abliteration LoRA)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 262144;
            maxTokens = 65536;
          }
          {
            id = "bonsai2.5-27b-pq2+loop";
            name = "Ternary-Bonsai-2.5-27B-PQ2_0 (Loop 3)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 262144;
            maxTokens = 65536;
          }
          {
            id = "bonsai2.5-27b-pq2+loop2";
            name = "Ternary-Bonsai-2.5-27B-PQ2_0 (Loop 2)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen3.8-27b";
            name = "Qwen3.8-27B";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 262144;
            maxTokens = 65536;
          }
          {
            id = "qwen3.8-27b+abl";
            name = "Qwen3.8-27B (mrfakename Rank-1 Abliteration LoRA)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 262144;
            maxTokens = 65536;
          }
          {
            id = "qwen3.8-27b+pi";
            name = "Qwen3.8-27B (Harness Hub Pi LoRA)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 131072;
            maxTokens = 65536;
          }
          {
            id = "qwen3.8-27b+think-pi";
            name = "Qwen3.8-27B (Harness Hub Think-Pi LoRA)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen3.8-27b+loop";
            name = "Qwen3.8-27B (Loop 3)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 131072;
            maxTokens = 65536;
          }
          {
            id = "qwen3.8-27b+loop2";
            name = "Qwen3.8-27B (Loop 2)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen3.8-27b+loop4";
            name = "Qwen3.8-27B (Loop 4)";
            reasoning = true;
            input = ["text" "image"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen4-35b-a3b";
            name = "Qwen4-35B-A3B-UD-IQ4_XS";
            reasoning = true;
            input = ["text"];
            contextWindow = 131072;
            maxTokens = 65536;
          }
          {
            id = "qwen4-35b-a3b+abl";
            name = "Qwen4-35B-A3B-UD-IQ4_XS (OpenUncensored)";
            reasoning = true;
            input = ["text"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen4-35b-a3b+loop";
            name = "Qwen4-35B-A3B-UD-IQ4_XS (Loop 3)";
            reasoning = true;
            input = ["text"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen4-35b-a3b+loop2";
            name = "Qwen4-35B-A3B-UD-IQ4_XS (Loop 2)";
            reasoning = true;
            input = ["text"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "qwen4-35b-a3b+loop4";
            name = "Qwen4-35B-A3B-UD-IQ4_XS (Loop 4)";
            reasoning = true;
            input = ["text"];
            contextWindow = 65536;
            maxTokens = 32768;
          }
          {
            id = "muse-glimmer-1.5";
            name = "Muse Glimmer 1.5 30B NVFP4";
            reasoning = true;
            input = ["text"];
            contextWindow = 131072;
            maxTokens = 32768;
          }
          {
            id = "muse-glimmer-1.5+abl";
            name = "Muse Glimmer 1.5 30B NVFP4 (OpenUncensored)";
            reasoning = true;
            input = ["text"];
            contextWindow = 131072;
            maxTokens = 32768;
          }
        ];
      };

      models = {
        providers =
          lib.recursiveUpdate {
            # NetMind CodeV gateway (restored 2026-10-16 per user request).
            codev = {
              baseUrl = "https://netmind.viettel.vn/gateway/v1";
              api = "openai-completions";
              apiKey = "CODEV_API_KEY";
              authHeader = true;

              models = [
                {
                  id = "MiniMax/MiniMax-M3";
                  name = "MiniMax M3 (NetMind)";
                  contextWindow = 196608;
                  maxTokens = 65536;
                }
                {
                  id = "zai-org/GLM-5.3-Flash";
                  name = "GLM 5.3 Flash (NetMind)";
                  contextWindow = 1048576;
                  maxTokens = 131072;
                }
              ];
            };

            ninfer = ninferProvider;
          }
          geminiOverrides;
      };

      # `ompl` = a Qwen3.8-27B-ONLY harness mirroring Legion's ompl profile
      # (~/.omp/profiles/ompl/agent): every chat role pinned to the remote
      # llmux router on Legion (:8092), running under an isolated profile dir.
      omplOverlay = {
        modelRoles = {
          default = "ninfer/qwen4-35b-a3b:high";
          smol = "ninfer/qwen3.8-27b+pi:high";
          slow = "ninfer/qwen3.8-27b+pi:high";
          vision = "ninfer/qwen3.8-27b+pi:high";
          plan = "ninfer/qwen3.8-27b+pi:high";
          commit = "ninfer/qwen3.8-27b+pi:high";
          task = "ninfer/qwen3.8-27b+pi:high";
          advisor = "ninfer/qwen3.8-27b+pi:high";
          judge = "ninfer/qwen3.8-27b+pi:high";
        };

        enabledModels = [
          "ninfer/bonsai2.5-27b-pq2"
          "ninfer/bonsai2.5-27b-pq2+abl"
          "ninfer/bonsai2.5-27b-pq2+loop"
          "ninfer/bonsai2.5-27b-pq2+loop2"
          "ninfer/qwen3.8-27b"
          "ninfer/qwen3.8-27b+abl"
          "ninfer/qwen3.8-27b+pi"
          "ninfer/qwen3.8-27b+think-pi"
          "ninfer/qwen3.8-27b+loop"
          "ninfer/qwen3.8-27b+loop2"
          "ninfer/qwen3.8-27b+loop4"
          "ninfer/qwen4-35b-a3b"
          "ninfer/qwen4-35b-a3b+abl"
          "ninfer/qwen4-35b-a3b+loop"
          "ninfer/qwen4-35b-a3b+loop2"
          "ninfer/qwen4-35b-a3b+loop4"
          "ninfer/muse-glimmer-1.5"
          "ninfer/muse-glimmer-1.5+abl"
        ];
        disabledProviders = [
          # implicit keyless local probes
          "llama.cpp"
          "lm-studio"
          "apple"
          # env-var/stored-credential cloud ids observed on this host
          "codev"
          "litellm"
          "openrouter"
          "opencode-go"
          "opencode-zen"
          "google-antigravity"
          "openai-codex"
        ];

        retry.modelFallback = false;

        memory.backend = "off";
        autolearn.enabled = false;
      };

      # Profile-local qwen-only models.yml for Dell: points to Legion's
      # remote llmux endpoint over Tailscale.
      omplModels = {
        providers = {
          ninfer = ninferProvider;
        };
      };

      # `omprp` = roleplaying harness on Dell (2026-11-01): runs under `--profile omprp`
      # (~/.omp/profiles/omprp/agent) wired to Legion's remote llmux router over Tailscale.
      # Tuned for roleplay and creative prose:
      #   hideThinkingBlock: true      - suppress reasoning/thinking logs in output
      #   memory.backend: mnemopi      - persistent SQLite memory across sessions
      #   autolearn.enabled: true      - persist learnings and memories
      #   vibe.defaultOnStartup: false - vibe mode disabled
      #   advisor.enabled: false       - advisor runtime disabled (no passive turns/notes)
      #   personality: "none"          - omit engineering personality constraints
      #   git.enabled: false           - suppress git branch/status checks and UI indicators
      omprpOverlay = {
        modelRoles = {
          default = "ninfer/qwen4-35b-a3b:high";
          smol = "ninfer/qwen3.8-27b+abl:high";
          slow = "ninfer/qwen3.8-27b+abl:high";
          vision = "ninfer/qwen3.8-27b+abl:high";
          plan = "ninfer/qwen3.8-27b+abl:high";
          commit = "ninfer/qwen3.8-27b+abl:high";
          task = "ninfer/qwen3.8-27b+abl:high";
          advisor = "ninfer/qwen3.8-27b+abl:high";
          judge = "ninfer/qwen3.8-27b+abl:high";
        };

        enabledModels = [
          "ninfer/bonsai2.5-27b-pq2"
          "ninfer/bonsai2.5-27b-pq2+abl"
          "ninfer/bonsai2.5-27b-pq2+loop"
          "ninfer/bonsai2.5-27b-pq2+loop2"
          "ninfer/qwen3.8-27b"
          "ninfer/qwen3.8-27b+abl"
          "ninfer/qwen3.8-27b+pi"
          "ninfer/qwen3.8-27b+think-pi"
          "ninfer/qwen3.8-27b+loop"
          "ninfer/qwen3.8-27b+loop2"
          "ninfer/qwen3.8-27b+loop4"
          "ninfer/qwen4-35b-a3b"
          "ninfer/qwen4-35b-a3b+abl"
          "ninfer/qwen4-35b-a3b+loop"
          "ninfer/qwen4-35b-a3b+loop2"
          "ninfer/qwen4-35b-a3b+loop4"
          "ninfer/muse-glimmer-1.5"
          "ninfer/muse-glimmer-1.5+abl"
        ];
        disabledProviders = [
          # implicit keyless local probes
          "llama.cpp"
          "lm-studio"
          "apple"
          # env-var/stored-credential cloud ids observed on this host
          "codev"
          "litellm"
          "openrouter"
          "opencode-go"
          "opencode-zen"
          "google-antigravity"
          "openai-codex"
        ];

        retry.modelFallback = false;

        hideThinkingBlock = true;
        memory.backend = "mnemopi";
        autolearn.enabled = true;

        vibe.defaultOnStartup = false;
        advisor.enabled = false;
        personality = "none";
        git.enabled = false;
      };

      omprpModels = omplModels;

      # Reasonix extension package (cache-first prefix stabilization)
      # isolated inside the ompl profile. Shared derivation — one copy,
      # see packages/omp/pi-reasonix.nix.
      reasonixPkg = import "${inputs.self}/packages/omp/pi-reasonix.nix" {inherit pkgs lib;};
    in {
      # force = true (2026-10-16): self-heal over any pre-existing unmanaged
      # models.yml on disk (e.g. manual symlinks) so HM activation does not fail.
      home.file.".omp/agent/models.yml" = {
        source = yaml.generate ".omp.agent.models.yml" models;
        force = true;
      };

      # PI_CONFIG_FILES overlay (merged OVER config.yml/config.default.yml; later overlays win).
      home.file.".omp/agent/ompl.yml" = {
        source = yaml.generate ".omp.agent.ompl.yml" omplOverlay;
        force = true;
      };
      home.file.".omp/agent/omprp.yml" = {
        source = yaml.generate ".omp.agent.omprp.yml" omprpOverlay;
        force = true;
      };

      # --- omprp profile support files (~/.omp/profiles/omprp/agent/) ---
      home.file.".omp/profiles/omprp/agent/models.yml" = {
        source = yaml.generate ".omp.agent.omprp-models.yml" omprpModels;
        force = true;
      };
      home.file.".omp/profiles/omprp/agent/keybindings.yml" = {
        text = ''
          keybindings:
            app.clipboard.pasteImage: "alt+v"
        '';
        force = true;
      };

      home.file.".omp/profiles/omprp/agent/extensions/pi-reasonix.js" = {
        source = "${reasonixPkg}/share/omp/extensions/pi-reasonix.js";
        force = true;
      };

      # --- ompl profile support files (~/.omp/profiles/ompl/agent/) ---
      home.file.".omp/profiles/ompl/agent/models.yml" = {
        source = yaml.generate ".omp.agent.ompl-models.yml" omplModels;
        force = true;
      };
      home.file.".omp/profiles/ompl/agent/keybindings.yml" = {
        text = ''
          keybindings:
            app.clipboard.pasteImage: "alt+v"
        '';
        force = true;
      };

      home.file.".omp/profiles/ompl/agent/extensions/pi-reasonix.js" = {
        source = "${reasonixPkg}/share/omp/extensions/pi-reasonix.js";
        force = true;
      };

      # omp wrapper alias (2026-10-16): inject CODEV_API_KEY from agenix decrypted secret
      home.shellAliases = {
        omp = lib.mkForce (lib.removeSuffix "\n" ''
          CODEV_API_KEY="$(cat ${osConfig.age.secrets."codev-api-key".path} 2>/dev/null || cat ~/.codev/auth.json 2>/dev/null | ${pkgs.jq}/bin/jq -r '.api_key // empty')" \
          PI_CONFIG_FILES="$HOME/.omp/agent/config.default.yml" \
          ${ompBinPath}/bin/omp
        '');

        ompl = lib.removeSuffix "\n" ''
          # Active model alias comes from the legion llmux /health response
          # `.entry` (canonical entry id, or null); the engine /props does not
          # reliably expose model_alias. Live served context still comes from
          # /props `.default_generation_settings.n_ctx`. Both are fetched once
          # per launch (2026-11-14 user fix for ctx, 2026-12-29 llmux
          # migration for the alias): models.yml pins contextWindow=262144 per
          # model, but llmux serves whatever shape the active entry applies,
          # and /health reports the canonical strategy-tagged entry (e.g.
          # qwen4-35b-a3b-sr) which is stripped back to the bare variant id.
          # omp reads modelOverrides ONLY from models.yml (a PI_CONFIG_FILES
          # overlay block is ignored), so the HM-managed symlink is atomically
          # replaced by a patched copy (yq-go) on every launch. If /props is
          # unreachable the file is left untouched, the 262k pin stands, and
          # if /health is unreachable or reports null/empty the active model
          # falls back to qwen4-35b-a3b.
          health_json="$( ${pkgs.curl}/bin/curl -s -m 0.5 http://lenovo-legion-16iah7h-pf3xj8sp:8092/health 2>/dev/null || true )"
          props_json="$( ${pkgs.curl}/bin/curl -s -m 0.5 http://lenovo-legion-16iah7h-pf3xj8sp:8092/props 2>/dev/null || true )"
          active_model="$(printf '%s' "$health_json" | ${pkgs.jq}/bin/jq -r '.entry // empty' 2>/dev/null || true )"
          case "$active_model" in ""|null|"<nil>") active_model="qwen4-35b-a3b" ;; esac
          active_model="''${active_model%-sr}"
          active_model="''${active_model%-mr}"
          live_ctx="$(printf '%s' "$props_json" | ${pkgs.jq}/bin/jq -r '.default_generation_settings.n_ctx // empty' 2>/dev/null || true )"
          runtime_dir="''${XDG_RUNTIME_DIR:-/tmp}/omp"
          mkdir -p "$runtime_dir"
          active_overlay="$runtime_dir/ompl-active.yml"
          {
            echo "modelRoles:"
            for role in default smol slow vision plan commit task advisor judge; do
              echo "  $role: ninfer/$active_model:high"
            done
          } > "$active_overlay"
          if [ -n "$live_ctx" ]; then
            models_yml="$HOME/.omp/profiles/ompl/agent/models.yml"
            models_src="$(readlink -f "$models_yml" || echo "$models_yml")"
            cp "$models_src" "''${models_yml}.tmp"
            chmod +w "''${models_yml}.tmp"
            ${pkgs.yq-go}/bin/yq -i ".providers.ninfer.modelOverrides.\"$active_model\".contextWindow = $live_ctx" "''${models_yml}.tmp"
            mv "''${models_yml}.tmp" "$models_yml"
          fi
          PI_CONFIG_FILES="$HOME/.omp/agent/config.default.yml:$HOME/.omp/agent/ompl.yml:$active_overlay" \
          ${ompBinPath}/bin/omp --profile ompl
        '';

        omprp = lib.removeSuffix "\n" ''
          # Active model alias comes from /health `.entry`; live served context
          # still comes from /props `.default_generation_settings.n_ctx` — see
          # the ompl alias comment above for the full rationale and fallbacks.
          health_json="$( ${pkgs.curl}/bin/curl -s -m 0.5 http://lenovo-legion-16iah7h-pf3xj8sp:8092/health 2>/dev/null || true )"
          props_json="$( ${pkgs.curl}/bin/curl -s -m 0.5 http://lenovo-legion-16iah7h-pf3xj8sp:8092/props 2>/dev/null || true )"
          active_model="$(printf '%s' "$health_json" | ${pkgs.jq}/bin/jq -r '.entry // empty' 2>/dev/null || true )"
          case "$active_model" in ""|null|"<nil>") active_model="qwen4-35b-a3b" ;; esac
          active_model="''${active_model%-sr}"
          active_model="''${active_model%-mr}"
          live_ctx="$(printf '%s' "$props_json" | ${pkgs.jq}/bin/jq -r '.default_generation_settings.n_ctx // empty' 2>/dev/null || true )"
          runtime_dir="''${XDG_RUNTIME_DIR:-/tmp}/omp"
          mkdir -p "$runtime_dir"
          active_overlay="$runtime_dir/omprp-active.yml"
          {
            echo "modelRoles:"
            for role in default smol slow vision plan commit task advisor judge; do
              echo "  $role: ninfer/$active_model:high"
            done
          } > "$active_overlay"
          if [ -n "$live_ctx" ]; then
            models_yml="$HOME/.omp/profiles/omprp/agent/models.yml"
            models_src="$(readlink -f "$models_yml" || echo "$models_yml")"
            cp "$models_src" "''${models_yml}.tmp"
            chmod +w "''${models_yml}.tmp"
            ${pkgs.yq-go}/bin/yq -i ".providers.ninfer.modelOverrides.\"$active_model\".contextWindow = $live_ctx" "''${models_yml}.tmp"
            mv "''${models_yml}.tmp" "$models_yml"
          fi
          PI_CONFIG_FILES="$HOME/.omp/agent/config.default.yml:$HOME/.omp/agent/omprp.yml:$active_overlay" \
          ${ompBinPath}/bin/omp --profile omprp
        '';
      };
    };
  };
}
