{
  lib,
  pkgs,
}: let
  version = "0.17.0";
in
  # pi-antigravity (2026-10-20): Antigravity / Cloud Code Assist
  # provider extension — wire-format parity for gemini-3.8-flash
  # "Request was aborted" watchdog loops (user guideline request).
  # Ships TS SOURCE ONLY (package.json main = ./src/index.ts, no
  # dist, no build script): omp 18.12.3 loads .ts extension entries
  # directly (Bun transpiles; probe-verified against this exact
  # layout, including the .js-named symlink), so no tsc build —
  # just materialize the package + its runtime deps. Runtime deps:
  # @mixmark-io/domino 2.3.0, turndown 7.2.5 (depends on @mixmark-io/domino),
  # and turndown-plugin-gfm 1.0.2 (zero other transitive deps), copied flat
  # into a package-root node_modules. The @earendil-works/* peers are
  # omp-provided: the loader rewrites those specifiers onto its
  # bundled pi-ai/pi-coding-agent APIs (probe-verified: the full
  # antigravity.{doctor,models,accounts,refresh,search,usage,image}
  # command set registers with exactly this layout). Plugin's own
  # stream watchdogs (ANTIGRAVITY_STREAM_{HEADER,STALL}_TIMEOUT_MS)
  # default to 180s/120s — no env needed; the abort was omp's
  # generic first-event watchdog, fixed via PI_STREAM_* in the
  # shared aspect.
  #
  # Imported only by the legion host harness today (dell does not ship
  # the extension); no update-pins.sh entry — bump version + hash by
  # hand, unlike pi-reasonix.nix.
  pkgs.stdenv.mkDerivation rec {
    pname = "pi-antigravity";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/pi-antigravity/-/pi-antigravity-${version}.tgz";
      hash = "sha512-FlqMDdv0inQ4yZ4eLOvlv0cf6GRy99Bp8gGsNuXr217+3NJY01CADt0XISBFd0ukEB82+TGaPLZjS6hA7tgQDg==";
    };

    dominoSrc = pkgs.fetchurl {
      url = "https://registry.npmjs.org/@mixmark-io/domino/-/domino-2.3.0.tgz";
      hash = "sha512-O6F8Yv5+hw4yegCsSNg52Jc7r3JSL1S5ZnO6uY5AHtEMz0ujWQOwpT43l0TAzW/HoK3HokTsZD32fPqnDl0l7w==";
    };

    turndownSrc = pkgs.fetchurl {
      url = "https://registry.npmjs.org/turndown/-/turndown-7.2.5.tgz";
      hash = "sha512-EKZvCCFHh8sWttpAMs10U6niZFJ2cpz8LkCPlylxoG4JcHF50J7EHnnBW3AY1qXtUMu7kDjCp7dnggB1sIbqEQ==";
    };

    turndownPluginGfmSrc = pkgs.fetchurl {
      url = "https://registry.npmjs.org/turndown-plugin-gfm/-/turndown-plugin-gfm-1.0.2.tgz";
      hash = "sha512-vwz9tfvF7XN/jE0dGoBei3FXWuvll78ohzCZQuOb+ZjWrs3a0XhQVomJEb2Qh4VHTPNRO4GPZh0V7VRbiWwkRg==";
    };

    dontBuild = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out/lib/node_modules/pi-antigravity/node_modules/@mixmark-io
      cp -r . $out/lib/node_modules/pi-antigravity/
      # npm tarballs unpack under a package/ prefix (no strip):
      # rename to the module ids they resolve from.
      tar xzf ${dominoSrc} -C $out/lib/node_modules/pi-antigravity/node_modules/@mixmark-io
      mv $out/lib/node_modules/pi-antigravity/node_modules/@mixmark-io/package \
        $out/lib/node_modules/pi-antigravity/node_modules/@mixmark-io/domino
      tar xzf ${turndownSrc} -C $out/lib/node_modules/pi-antigravity/node_modules
      mv $out/lib/node_modules/pi-antigravity/node_modules/package \
        $out/lib/node_modules/pi-antigravity/node_modules/turndown
      tar xzf ${turndownPluginGfmSrc} -C $out/lib/node_modules/pi-antigravity/node_modules
      mv $out/lib/node_modules/pi-antigravity/node_modules/package \
        $out/lib/node_modules/pi-antigravity/node_modules/turndown-plugin-gfm
      mkdir -p $out/share/omp/extensions
      # Entry is TS; omp discovers and transpiles it regardless of
      # the .js name (probe-verified both spellings).
      ln -s $out/lib/node_modules/pi-antigravity/src/index.ts $out/share/omp/extensions/pi-antigravity.js
      runHook postInstall
    '';

    meta = {
      description = "Personal Antigravity / Cloud Code Assist provider for Pi Coding Agent";
      homepage = "https://github.com/Rahularya01/pi-antigravity";
      license = lib.licenses.mit;
    };
  }