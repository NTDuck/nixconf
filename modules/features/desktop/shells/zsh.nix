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
        # flake.lock inputs; omp's release pin sits OUTSIDE the lock
        # (_pin.json + fetchurl, see
        # modules/features/dev/agentics/harnesses/omp/_release.nix —
        # tracking it via a flake input was proven broken 2026-11-14:
        # mutable release URLs violate the lock's narHash). nh has no
        # update hooks (nix-community/nh#336), so wrap it: on `--update`
        # bump the omp pin FIRST, then delegate unchanged — one command
        # refreshes flake inputs AND the omp release. Precondition: run
        # from the nixconf repo root (the documented
        # `nh os switch . -H ${HOSTNAME} --update` flow). Best-effort:
        # a failed pin fetch only warns; --dry/-n never writes.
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
            command nh "$@"
          }
        '';
      };
    };
  };
}
