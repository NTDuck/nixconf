# openrig (https://openrig.dev) — agent-team harness: `rig` CLI + TUI +
# self-daemonizing control plane (HTTP 127.0.0.1:7433). Not in nixpkgs
# (26.05 pin nor unstable, checked 2026-11-28), no upstream flake; npm-only
# distribution. Built from the GitHub tag v0.7.24 (repo monorepo HAS a
# package-lock.json; the npm tarball ships none) with buildNpmPackage.
#
# WHY source, not the npm tarball: the published @openrig/cli tarball needs
# node_modules beside it (bare ESM imports of commander/yaml/zod/…), and
# npmInstallHook would mis-install the multi-bin bundle. The repo's
# build-package.sh assembles the exact npm layout (cli/dist + cli/daemon/
# {dist,assets,specs,context-packs,policies,docs} + cli/ui/dist +
# cli/tui/dist + import rewrite); postInstall reproduces it — see the
# comments on each step there. Verified end-to-end outside the sandbox
# (2026-11-28): `rig --version`, `rig daemon start/stop`, `rig status`,
# `rig context list` (58 builtin packs served), `rig tui` and the bare-TTY
# front door all work from the assembled layout.
#
# Vendored lockfile (openrig-lock.json next to this file): byte-identical
# package SET with the repo's package-lock.json (same versions/resolved
# URLs); it differs only in dev/peer flag metadata because it was
# regenerated with `npm install --package-lock-only` on a machine without
# the darwin-only fsevents tree (flag semantics only, no resolution
# change). A postPatch copies it over the source's so the npmDeps FOD and
# `npm ci` agree; bump = regenerate that file, then update npmDepsHash.
#
# better-sqlite3 strategy: the npm tarball ships PREBUILT glibc bindings
# (prebuilds/linux-x64.node, NAPI — works on any Node >= 22, verified
# loading under this host's Nix glibc) and its loader chain is
# lib/index.js -> lib/binding.js -> prebuilds/<platform>.node, falling
# back to build/Release/better_sqlite3.node. npm ci runs with
# --ignore-scripts, so no prebuild-install download is attempted (that
# would need network); the tarball's own prebuilds/ dir is used as-is.
# The bin-wrapper only re-execs a sibling node if the binding fails to
# load, so no re-exec happens with a loading binding.
{
  den,
  inputs,
  lib,
  ...
}: let
  version = "0.8.4";
  srcHash = "sha256-viKA6QoE9D144JP3B7I7So/lzuQgr5d7/+gIG3Gqjv4=";
  npmDepsHash = "sha256-Mu8Wjh6t/HgrW8kUTkJpf/wv9OicOBqGaoUykExKJD8=";
in {
  den.aspects.apps.openrig = {
    homeManager = {
      config,
      lib,
      pkgs,
      ...
    }: let
      cfg = config.programs.openrig;

      # The vendored lockfile (see header) copied over the source's before
      # both fetchNpmDeps and the build see it.
      vendorLock = ''
        cp ${inputs.self}/modules/features/apps/openrig-lock.json package-lock.json
        chmod +w package-lock.json
      '';

      # The node interpreter the wrappers exec (host nodejs 24.22.3
      # satisfies openrig's engines node>=22 and better-sqlite3 13).
      nodejs = pkgs.nodejs;

      openrig = pkgs.buildNpmPackage {
        pname = "openrig";
        inherit version;

        # codeload serves a directory-named top folder ("openrig-<ver>/"),
        # so stripRoot = false (this fetchzip has no sourceRoot arg; it
        # strips the single top-level dir by default).
        src = pkgs.fetchzip {
          url = "https://codeload.github.com/mvschwarz/openrig/tar.gz/refs/tags/v${version}";
          hash = srcHash;
          # codeload's final URL segment ("v0.7.24") has no archive
          # extension; without this unpack refuses the downloaded file.
          extension = "tar.gz";
          # default stripRoot removes the "openrig-<ver>/" top folder, so
          # the derivation works on /build/source (what buildNpmPackage
          # and fetchNpmDeps expect).
          stripRoot = true;
        };

        inherit npmDepsHash;

        # better-sqlite3's prebuilt binding is in its npm tarball (see
        # header); --ignore-scripts (npm-config-hook default) skips both
        # its prebuild-install download and esbuild's platform-binary
        # install (the @esbuild/linux-x64 optional dep is already in the
        # lock and loaded directly at build time), so no native rebuilds
        # and no network access beyond the FOD are needed.
        dontNpmBuild = false;

        # build the workspaces in dependency order matching scripts/build-package.sh
        buildPhase = ''
          runHook preBuild
          npm run build -w packages/work-rules
          npm run build -w packages/daemon
          npm run build -w packages/ui
          npm run build -w packages/studio
          npm run build -w packages/cli
          npm run build -w packages/tui
          runHook postBuild
        '';

        # esbuild (vite 6's bundler for the ui workspace) runs its install
        # script during `npm rebuild`; it only validates the platform
        # binary that is already present. The `|| true` is in postPatch
        # instead, so the hook itself is untouched.

        postPatch = vendorLock;

        # build-package.sh's step 6 (assemble + rewrite) reproduced in the
        # custom installPhase below — upstream assembles AFTER the
        # workspaces' tsc/vite, from the same inputs.
        #
        # WHY a custom installPhase: the stock npmInstallHook runs
        # `npm pack --dry-run` at the ROOT and copies the resulting
        # workspace-relative paths from ${npmWorkspace-.} (= repo root),
        # so the daemon workspace's `assets/...` entries fail with
        # "cannot stat './assets/claude-hook-bridge.cjs'" — the hook's
        # base-dir handling doesn't fit a multi-workspace package. The
        # phase below installs the same tree the hook would have: the
        # root package.json + assembled workspaces, with bins wrapped.
        # (node_modules ARE copied into the package below: the CLI's
        # compiled dist imports bare specifiers (commander, yaml, zod,
        # …), and node_modules/better-sqlite3 carries the prebuilt
        # prebuilds/linux-x64.node binding — see header.)
        installPhase = ''
          runHook preInstall

          # build-package.sh also stamps build-info.js with the git commit;
          # from the tag tarball there is no commit, so keep the compile-time
          # stubs (packages/*/src/build-info.ts) — `rig --version` reads the
          # package.json version either way.
          rm -rf packages/cli/daemon packages/cli/ui packages/cli/tui packages/cli/work-rules packages/cli/studio

          mkdir -p packages/cli/daemon/dist packages/cli/ui/dist packages/cli/tui/dist packages/cli/work-rules/dist
          cp packages/daemon/package.json   packages/cli/daemon/package.json
          cp -r packages/daemon/dist/.      packages/cli/daemon/dist/
          cp -r packages/daemon/assets/.    packages/cli/daemon/assets/
          cp -r packages/daemon/specs/.     packages/cli/daemon/specs/
          cp -r packages/daemon/policies/.  packages/cli/daemon/policies/
          cp -r packages/ui/dist/.          packages/cli/ui/dist/
          cp -r packages/tui/dist/.         packages/cli/tui/dist/
          cp -r packages/work-rules/dist/.  packages/cli/work-rules/dist/

          # Studio UI + release bundle (matching scripts/build-package.sh)
          node --input-type=module -e '
            import { cp } from "node:fs/promises";
            import { relative, sep } from "node:path";
            const [from, to] = process.argv.slice(1);
            const left = new Set(["test", "e2e", "node_modules"]);
            await cp(from, to, {
              recursive: true,
              verbatimSymlinks: true,
              filter: (source) => !left.has(relative(from, source).split(sep)[0]),
            });
          ' packages/studio packages/cli/studio
          node scripts/build-studio-release.mjs \
            --out packages/cli/daemon/assets/studio \
            --core-version ${version}

          # context-packs are GENERATED at package time by
          # scripts/generate-context-packs.mjs (never committed). Running
          # it here keeps the served pack bytes tied to this package
          # (rig context get resolves them relative to the binary).
          node scripts/generate-context-packs.mjs --version=${version}
          cp -r packages/daemon/context-packs packages/cli/daemon/context-packs

          # the daemon imports @openrig/daemon/<subpath> and @openrig/work-rules/<subpath>,
          # which are not published; rewrite to the shipped dist copies (fails the
          # build on any unmapped specifier — upstream's own gate).
          node scripts/rewrite-daemon-imports.mjs

          # codex plugin subdir (built from the shared folder; upstream
          # step, keep for the daemon's codex seat wiring)
          node scripts/build-codex-plugin.mjs \
            packages/daemon/assets/plugins/openrig \
            packages/cli/daemon/assets/plugins/openrig-codex

          # the upstream substance-surfaces inventory of the staged roots
          echo '{"schemaVersion":1,"roots":["daemon/assets","daemon/context-packs","daemon/policies","daemon/specs","studio"]}' \
            > packages/cli/daemon/substance-surfaces.json

          mkdir -p packages/cli/daemon/docs
          cp -r docs/reference/. packages/cli/daemon/docs/reference/

          # Install the assembled package (root manifest + cli + bundled
          # daemon/ui/tui/work-rules/studio) into $out/lib/node_modules/@openrig/cli.
          local packageOut=$out/lib/node_modules/@openrig/cli
          mkdir -p "$packageOut"
          cp package.json "$packageOut/"
          cp LICENSE "$packageOut/" 2>/dev/null || true
          # the cli workspace IS the package root the bins resolve from;
          # copy its compiled dist + bundled siblings + mcp entrypoints.
          cp -r packages/cli/dist/.     "$packageOut/dist/"
          cp -r packages/cli/daemon     "$packageOut/daemon"
          cp -r packages/cli/ui         "$packageOut/ui"
          cp -r packages/cli/tui        "$packageOut/tui"
          cp -r packages/cli/work-rules "$packageOut/work-rules"
          cp -r packages/cli/studio     "$packageOut/studio"
          cp packages/cli/mcp.js        "$packageOut/mcp.js"
          cp packages/cli/mcp.d.ts      "$packageOut/mcp.d.ts"
          # node_modules from the `npm ci --ignore-scripts` step: bare
          # imports resolve from here, and better-sqlite3 ships its
          # prebuilt prebuilds/linux-x64.node inside (copied verbatim —
          # verified to load under this host's Nix glibc; see header).
          # npm linked the @openrig/* workspaces into it as relative
          # symlinks to ../../packages/*; the compiled dist no longer
          # imports @openrig/daemon or @openrig/work-rules (rewrite above)
          # and the published npm package never ships them, so remove the
          # workspace symlinks instead of dragging the whole workspaces tree
          # into the store path.
          cp -r node_modules         "$packageOut/node_modules"
          rm -f "$packageOut"/node_modules/@openrig/cli \
                "$packageOut"/node_modules/@openrig/daemon \
                "$packageOut"/node_modules/@openrig/ui \
                "$packageOut"/node_modules/@openrig/tui \
                "$packageOut"/node_modules/@openrig/work-rules \
                "$packageOut"/node_modules/@openrig/studio-ui
          rmdir "$packageOut/node_modules/@openrig" 2>/dev/null || true

          # bin/rig + bin/openrig-tui (package.json "bin"), as executables
          # with the store node shebang (bin-wrapper's resolveBinEntry
          # walks realpath($0)/.. → packageRoot, so the layout must keep
          # dist/ beside the bin — it does).
          mkdir -p $out/bin
          makeWrapper ${nodejs}/bin/node $out/bin/rig \
            --prefix PATH : ${lib.makeBinPath [pkgs.lsof]} \
            --add-flags "$packageOut/dist/bin-wrapper.js"
          makeWrapper ${nodejs}/bin/node $out/bin/openrig-tui \
            --add-flags "$packageOut/tui/dist/main.js"

          runHook postInstall
        '';

        passthru = {
          inherit npmDepsHash;
          updateScript = [
            "manual"
            "bump version + srcHash + npmDepsHash; regenerate modules/features/apps/openrig-lock.json with: npm install --package-lock-only --ignore-scripts (after clearing node_modules)"
          ];
        };

        meta = with lib; {
          description = "Build your own network of agents from Claude Code, Codex and Pi: persistent teams with roles, shared context and owned work";
          homepage = "https://openrig.dev";
          license = licenses.asl20;
          mainProgram = "rig";
          platforms = platforms.linux;
        };
      };
    in {
      options.programs.openrig = {
        enable = lib.mkEnableOption "openrig (agent-team harness: rig CLI + TUI + daemon)";

        package = lib.mkOption {
          type = lib.types.package;
          default = openrig;
          defaultText = lib.literalExpression "openrig";
          description = "The openrig package to use.";
        };

        daemon = {
          enable = lib.mkOption {
            type = lib.types.bool;
            # A daemon without any agent CLI would fail seats; the
            # 2026-11-28 user decision keeps claude/codex UN-included and
            # only oh-my-pi (pi/omp) present, so the user opts in.
            default = false;
            description = ''
              Run `rig daemon start` as a systemd USER service (upstream
              supervisor pattern: docs/reference/getting-started.md).
            '';
          };
        };
      };

      # The aspect bundles the module AND the enable switch (herdr/glow
      # pattern: including the aspect installs the app; opt out by not
      # including it). Without this line mkEnableOption's default false
      # made the whole config block inert — the host carried the aspect
      # but no `rig` was ever built or linked (2026-11-30 user report:
      # "openrig not accessible").
      config = {
        programs.openrig.enable = true;

        home.packages = [cfg.package];

        systemd.user.services.openrig-daemon = lib.mkIf cfg.daemon.enable {
          Unit = {
            Description = "openrig daemon (agent-team control plane)";
            After = ["graphical-session.target"];
            PartOf = ["graphical-session.target"];
          };
          Service = {
            # `rig daemon start`, not a daemon entry: the CLI self-daemonizes
            # (spawns the real daemon child from the bundled daemon/dist),
            # owns the readiness wait (up to 180s) and writes the state files
            # under $OPENRIG_HOME. Upstream supervisor pattern.
            ExecStart = "${lib.getExe cfg.package} daemon start";
            # FOD-free build but the daemon can still be slower than a
            # plain process; upstream asks for >= 200s (readiness wait
            # alone is up to 180s).
            TimeoutStartSec = "300";
            # 69 = bind failure (port taken): do not fight another
            # instance; systemd should not restart-loop it.
            RestartPreventExitStatus = 69;
            Restart = "on-failure";
            RestartSec = 5;
            # never wipe ~/.openrig/daemon-start.lock (upstream warning):
            # an interrupted start's reservation is archived automatically
            # on the next boot; the file stays user state.
            RuntimeDirectory = "openrig";
            RuntimeDirectoryPreserve = true;
            # Seats spawn agent CLIs (pi/omp here; claude/codex are
            # un-included on this host) plus tmux and git — the daemon's
            # launchPath must carry them, which is PATH for its children.
            Environment = [
              "OPENRIG_HOME=%h/.openrig"
            ];
            ExecStartPre =
              # a missing $OPENRIG_HOME makes the compile-cache helper a
              # no-op and `rig setup` refuses to run non-interactively; the
              # user runs `rig setup` once (interactive, makes agent CLI
              # checks and seeds config) — this only ensures the dir exists
              # so the service can start after a fresh home wipe.
              "${pkgs.coreutils}/bin/mkdir -p %h/.openrig";
          };
          # tmux/git for seats; pi/omp referenced the same way the omp
          # harness module installs them (system packages, so they are on
          # the user PATH already; nothing to add here beyond the wrappers
          # the daemon needs from $PATH).
          Install.WantedBy = ["default.target"];
        };
      };
    };
  };
}
