{
  outputs = inputs:
    builtins.removeAttrs (inputs.flake-parts.lib.mkFlake {inherit inputs;} (
      inputs.import-tree ./modules
    )) ["denful"];

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Frozen pre-26.11 nixpkgs (the previous nixpkgs lock, rev-pinned so it
    # never floats). Sole consumer: the gtk2 stack in terabox.nix —
    # libbrowserengine.so links libgtkmm-2.4/libgtk-x11-2.0 and the whole
    # 2.4-series mm libs, which 26.11 culled with the GTK 2 deprecation.
    nixpkgs-2605.url = "github:NixOS/nixpkgs/94c3211b0ee8ba969a3f12eb4aff8ba0f72971dd";

    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";
    nur.url = "github:nix-community/NUR";

    stylix.url = "github:nix-community/stylix/release-26.11";
    stylix.inputs.nixpkgs.follows = "nixpkgs";

    # Kernel
    cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

    # Lix
    # https://wiki.lix.systems/books/contributing/page/running-lix-main
    # lix = {
    #   url = "https://git.lix.systems/lix-project/lix/archive/main.tar.gz";
    #   flake = false;
    # };

    # lix-module = {
    #   url = "https://git.lix.systems/lix-project/nixos-module/archive/main.tar.gz";
    #   inputs.nixpkgs.follows = "nixpkgs";
    #   inputs.lix.follows = "lix";
    # };

    # Sugars
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";
    den.url = "github:denful/den";
    # Pinned nix-effects overrides the internal fallback fetchTarball in den (nix/lib/fx.nix)
    # which fails under Lix due to curl redirects (codeload.github.com) triggering
    # "changed final destination during transfer" (Lix issue #1004).
    nix-effects.url = "github:denful/nix-effects/c3c68a45deb892d028711eeff8b80937e30a90dd";
    nix-effects.inputs.nixpkgs.follows = "nixpkgs";
    # flake-file.url = "github:vic/flake-file";

    # Secrets
    # Pinned: 0.15.0 @ 3daa710 has a rekey regression (agenix.sh DEFAULT_DECRYPT
    # accumulates a -o per edited file; rage rejects repeated --output) that fails
    # the package installCheck and runtime `agenix -r`. Drop when upstream fixes.
    agenix.url = "github:ryantm/agenix/b027ee29d959fda4b60b57566d64c98a202e0feb";
    agenix.inputs.nixpkgs.follows = "nixpkgs";

    # Compositor
    # Pinned: 99e6ba3 (2026-10-05, "Standardize all configuration formats") renames
    # config keywords (tagrule→tag_rule, exec-once→exec_once) but its HM module
    # (nix/hm-modules.nix) still emits `exec-once=`, so any config fails its
    # validator → mango-config.conf.drv → home-manager-files.drv → switch fails.
    # Unpin + migrate settings keys when upstream fixes the module.
    mangowm = {
      url = "github:mangowm/mango/74dcc153122e6707d2c027e88a2e4d88264a2d09";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # VM
    nix-vert = {
      url = "https://flakehub.com/f/AshleyYakeley/NixVirt/*.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Noctalia file manager (legion's file manager, 2026-11-30). No
    # `follows`: upstream pins its own nixpkgs and following the host's
    # breaks noctalia.cachix.org substitution (cache built from upstream's
    # pin).
    luciole.url = "github:noctalia-dev/luciole";

    # Formatter
    alejandra.url = "github:kamadorueda/alejandra/4.0.0";
    alejandra.inputs.nixpkgs.follows = "nixpkgs-unstable";

    # Rust
    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs-unstable";

    # Agentics. 2026-12-06: dropped the nixpkgs pin (was 885ba4d, numtide CI's
    # rev, chosen so omp resolved to cache.numtide.com) — omp moved to
    # download-only release bundles, so nothing here consumes that cache
    # anymore, and upstream ccusage grew a rust_1_100 arg the frozen rev
    # lacks, failing eval of the input's own checks on every --update.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # agy++ — quota-aware multi-account auto-run wrapper for Google Antigravity CLI.
    # No `follows`: upstream pins nixpkgs + rust-overlay nightly matching cargoHash.
    antigravity-cli-plus-plus.url = "gitlab:528491/antigravity-cli-plus-plus";

    # darling-lol (github:lucannez64/darling-lol) — experimental macOS League
    # 2026-12-03: upstream swap (user directive "use ashalliant's ninfer-3090
    # instead of NTDuck's") — the NTDuck fork (v0.21.0 + 35B kMaximumConcurrency
    # 8->64) was 0-behind/7-ahead of ashalliants/ninfer-3090, and no legion unit
    # exceeds the upstream 27B concurrency limit (all pin C4/C8; the fork's only
    # delta served the 35B-A3B, which this config doesn't run). Pinned to the
    # v0.22.0-rtx3090 release commit; run.sh/download-model.sh/profiles are
    # byte-identical to master beed6429 (5 post-release commits are opt-in/
    # test-side). Rev-pinned so rebuilds never float.
    # 2026-12-07 ENGINE BUMP (user request: "pull latest ashalliant ninfer,
    # add qwen4-35b"): v0.22.0 (3229fcfe) -> v0.24.0-rtx3090, flake input
    # pinned to the release commit 687dc24a (annotated tag
    # v0.24.0-rtx3090 dereferences to it — do NOT pin the tag object
    # e4d3f13e, the lock rejects it). Headline: Qwen4-35B-A3B support on
    # the 3090 (UD-Q4_K_XL, in-place K-quant expert rows, short drafter
    # vocabulary, DFlash2 drafter beside MTP), batched prefill
    # (--prefill-batch-tokens), KV value centring (--kv-value-means, on
    # by default), dashboard work. Upstream's own v0.24.0 flag-diff: no
    # flag/endpoint/launcher-variable removed — the existing six units'
    # env contracts (NINFER_SPEC, NINFER_CONCURRENCY, ...) are unchanged;
    # parity re-verified on this bump below (run.sh/download-model.sh/
    # profiles diff + engine boot).
    # 2026-12-07 SAME-DAY FOLLOW-UP (user request: qwen4 re-benchmark on
    # optimised configs): pin moved 687dc24a -> a9616fd5 (master HEAD,
    # 16 post-v0.24.0 commits, all merged 2026-12-07). Perf-relevant for
    # qwen4 on the 3090: 59426a03 int8 mixers + faster routing/register
    # gate/up (3090 decode), 9fa26cc9 n-gram copy drafting beside DFlash2
    # (+18-29% on file edits, V100; run.sh NINFER_NGRAM), a9616fd5
    # follow-up turns resume from the GPU without a Host restore,
    # 821bb412 fresh-start expert fill on slow links (1m58s -> 12.6s),
    # 551f8c51 NEW UD-IQ4_XS artifact (19.5 GiB vs 23.6 GiB — "every
    # routed expert fits in the 3090's VRAM", so no host-RAM expert
    # residency). scripts/ diff is additive only (run.sh NINFER_NGRAM
    # handling + download-model.sh qwen4-35b-a3b-iq4-xs entry); serve
    # flag surface unchanged. The pin updater (scripts/update-pins.sh)
    # tracks RELEASE tags (latest v*-rtx3090); this master pin leads the
    # next release and the updater will not move it backwards until
    # v0.25.0-rtx3090 publishes.
    # 2026-12-08 RE-BENCH (results/ninfer-qwen4-iq4xs-rebench-2026-12-08.json):
    # the pinned-updater blocker resolved — full 13-cell ladder measured
    # at 662bfb092 (same protocol, 0 refusals), 11/13 cells above the
    # a9616fd5 baseline, mean +2.9%, C2 cells +9.3..+9.7% (sm70 Q8_0
    # verify linears), 16k C8 champion agg 519.2 -> 525.4. PIN BUMPED
    # a9616fd5 -> 662bfb092. The updater still tracks release tags
    # (latest v*-rtx3090 = v0.24.0 -> 687dc24a) and will not move this
    # master pin backwards; v0.25.0-rtx3090 will take over.
    # 2026-12-13 ENGINE BUMP: v0.25.0-rtx3090 release commit 97b7e5f1.
    # 2026-12-16 ENGINE BUMP: v0.27.0-rtx3090 release commit 79e9392c (adds qwen38-27b-qad).
    ninfer-3090.url = "github:ashalliants/ninfer-3090/79e9392c51cbb23aafb0eff177e10aaecf0444ea";

    # Inference control plane + multiplexer replacing the legacy per-model
    # service stack/CLI. Private GitLab repo: git+https uses the configured
    # glab credential helper (the `gitlab:` fetcher needs an API token).
    # Rev-pinned; 3855e1b keeps author/model together in list wrapping on top of
    # d9dbf7a's status/ps, sw alias, completion, and hyperlink rendering.
    llmux.url = "git+https://gitlab.com/528491/llmux?rev=3855e1babdf0efe038cd883e7b1a8dfc260f8e9f";

    # client runtime on Linux via Darling. Supplies ONLY the launcher + FHS
    # deps (cmake/clang/X11/Vulkan/audio/pythonEnv); the ~40-50 GiB Darling
    # build + Riot client install happen per-user in the writable workspace
    # at first `darling-lol` launch (rootless user namespaces, no sudo).
    # Pinned to master HEAD rev via git+https (github: inputs resolve through
    # api.github.com and this network's shared egress IP gets API-rate-limited
    # — same reason as the omp-atom/omp-sums comment above).
    darling-lol.url = "git+https://github.com/lucannez64/darling-lol?ref=main";

    # hermes agent (NousResearch) — NixOS module + package, built via
    # uv2nix. NOT following our nixpkgs: its pm-packages.nix backports a
    # patchelf fix authored against upstream's locked nixpkgs tree; our
    # unstable ships patchelf 0.15.2 whose sources don't match (4/6 hunks
    # fail → pm ripgrep and the whole package fail to build, observed
    # 2026-11-14 with the follow in place). Without the follow, hermes
    # uses the nixpkgs rev its own lock pins — upstream's CI-tested
    # combination.
    hermes-agent.url = "github:NousResearch/hermes-agent";
    # llano V12 Ultra cooling pad control (Holtek USB-HID 374a:b101,
    # Myth.Cool protocol) — source-only input, pinned to the v0.1.4 tag
    # commit (protocol live-verified upstream; master is untested). Packaged
    # inline in modules/hosts/.../private/firmware/llano.nix. NOT in
    # nixpkgs as of 2026-10.
    llano-v12ultra-ctrl = {
      url = "github:Quahuay/llano-v12ultra-ctrl/2f2bce7ae20f452a3c4cdcb89db01c53e198023f";
      flake = false;
    };

    # Noctalia
    noctalia = {
      # https://docs.noctalia.dev/noctalia/getting-started/nixos/?section=binary-cache#binary-cache:~:text=tracking%20main%20directly%20may%20pull%20in%20a%20commit%20that%20hasn%E2%80%99t%20been%20cached%20yet%20by%20CI
      url = "github:noctalia-dev/noctalia/cachix";
      # url = "github:noctalia-dev/noctalia/v4.7.7";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Browser
    firefox-addons = {
      url = "git+https://gitlab.com/rycee/nur-expressions.git?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable";
        home-manager.follows = "home-manager";
      };
    };

    # Messaging
    # Zalo for Linux (VN-Linux-Family community port). Their flake packages
    # the release AppImage (DwarFS payload — the local wrapType2 recipe can't
    # extract it) and ships a nixosModule; follow our nixpkgs per upstream's
    # README. github: refs resolve through api.github.com, which this egress
    # IP gets rate-limited on — lock/update with the gh token in NIX_CONFIG
    # (access-tokens), same as the --update flows.
    zalo-for-linux = {
      url = "github:VN-Linux-Family/zalo-for-linux";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Telegram fork
    # ayugram = {
    #   url = "github:ndfined-crp/ayugram-desktop/release";
    #   flake = true;
    # };
  };

  # Keep evaluator policy in the flake so `nh os switch` and CI see the same settings
  # https://nix.dev/manual/nix/latest/command-ref/conf-file#available-settings
  # https://codeberg.org/Adda/nixos-config/src/commit/826b5ec6f5733e4b6bc0771dc9639e2e074358b5/flake.nix
  nixConfig = {
    accept-flake-config = true;
    allow-import-from-derivation = true;
    auto-optimise-store = true;
  };
}
