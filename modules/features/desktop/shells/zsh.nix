{den, ...}: {
  den.aspects.desktop.shells.zsh = {
    nixos = {...}: {
      programs.zsh.enable = true;
    };

    homeManager = {pkgs, ...}: {
      programs.zsh = {
        enable = true;
        package = pkgs.unstable.zsh;

        enableCompletion = true;
        autosuggestion.enable = true;
        syntaxHighlighting.enable = true;

        # 2026-12-07 (user request): `nh --update` only refreshes the
        # flake.lock inputs; some pins sit OUTSIDE the lock. Two
        # pre-steps, both best-effort (a failure only warns, then
        # continues with the existing pins; --dry/-n never writes):
        #   1. omp's release pin (_pin.json + fetchurl, see
        #      modules/features/dev/agentics/harnesses/omp/_release.nix
        #      — tracking it via a flake input was proven broken
        #      2026-11-14: mutable release URLs violate the lock's
        #      narHash).
        #   2. the repo-wide URL pins (scripts/update-pins.sh): npm
        #      dist-tags, GitHub releases via the redirect trick,
        #      HuggingFace LFS oids — all hash-free or version-only, no
        #      artifact downloads.
        # nh has no update hooks (nix-community/nh#336), so wrap it:
        # on `--update` run both pre-steps FIRST, then delegate
        # unchanged — one command refreshes flake inputs AND the
        # out-of-lock pins. Precondition: run from the nixconf repo
        # root (the documented
        # `nh os switch . -H ${HOSTNAME} --update` flow).
        initContent = ''
          nh() {
            local -a args=("$@")
            local want=0 dry=0 a
            for a in "''${args[@]}"; do
              [[ "$a" == "--update" || "$a" == "-u" ]] && want=1
              [[ "$a" == "--dry" || "$a" == "-n" ]] && dry=1
            done
            local updater="modules/features/dev/agentics/harnesses/omp/_update.sh"
            if ((want && !dry)) && [[ -f "$updater" ]]; then
              print -u2 -- "nh: bumping omp release pin first..."
              if ! "$updater" >&2; then
                print -u2 -- "nh: omp pin update failed; continuing with the existing pin"
              fi
            fi
            local pins="scripts/update-pins.sh"
            if ((want && !dry)) && [[ -f "$pins" ]]; then
              print -u2 -- "nh: refreshing URL pins (scripts/update-pins.sh)..."
              if ! "$pins" >&2; then
                print -u2 -- "nh: pin update had failures; continuing with existing pins"
              fi
            fi
            command nh "$@"
          }
        '';
      };
    };
  };
}
