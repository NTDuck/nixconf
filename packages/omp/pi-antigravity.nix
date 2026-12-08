{
  lib,
  pkgs,
}: let
  version = "0.16.0";
in
  # pi-antigravity (2026-10-20): Antigravity / Cloud Code Assist
  # provider extension — wire-format parity for gemini-3.8-flash
  # "Request was aborted" watchdog loops (user guideline request).
  # Ships TS SOURCE ONLY (package.json main = ./src/index.ts, no
  # dist, no build script): omp 18.12.3 loads .ts extension entries
  # directly (Bun transpiles; probe-verified against this exact
  # layout, including the .js-named symlink), so no tsc build —
  # just materialize the package + its ONE runtime dep. Runtime
  # deps: undici 8.14.1 (zero transitive deps), copied flat into a
  # package-root node_modules. The @earendil-works/* peers are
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
      hash = "sha512-VQkHHAWwrFpTwAfyn2+6MqEBYD5Iq5nHTGdajQAFOC/A8x8tElx3ktQI92gq2ltFRukNhJnbc8jCXZJqEkT16g==";
    };

    undiciSrc = pkgs.fetchurl {
      url = "https://registry.npmjs.org/undici/-/undici-8.14.1.tgz";
      hash = "sha512-mZ8eZekRw1Cv94xAigmXNwZJqvLz8VSt4w61TYkf61twqjTMog818vNzOIbnnuUeyWE5VrKQHG3607WVwRHEGQ==";
    };

    dontBuild = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out/lib/node_modules/pi-antigravity/node_modules
      cp -r . $out/lib/node_modules/pi-antigravity/
      # npm tarballs unpack under a package/ prefix (no strip):
      # rename to the module id undici resolves from.
      tar xzf ${undiciSrc} -C $out/lib/node_modules/pi-antigravity/node_modules
      mv $out/lib/node_modules/pi-antigravity/node_modules/package \
        $out/lib/node_modules/pi-antigravity/node_modules/undici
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
