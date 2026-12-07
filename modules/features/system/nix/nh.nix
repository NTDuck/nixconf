{den, ...}: {
  den.aspects.system.nix.nh = {
    nixos = {pkgs, ...}: {
      programs.nh = {
        enable = true;
        # 2026-11-23: nh 4.5.0 passed systemd-run --output=cat, which needs
        # systemd 261 (NixOS ran 260); nh was patched to fall back to
        # --pipe. 2026-12-04: patch REMOVED — 26.11 ships nh 4.5.2 with
        # the upstream probe (remote_systemd_run_output_args queries
        # systemd-run --version, source-verified), so the patched
        # literal no longer exists and --replace-fail aborted the build.

        clean = {
          enable = true;
          dates = "daily";
          # 2026-09-14: --keep-since 4d kept every generation because heavy
          # iteration produced 27 system gens inside 4d, so the daily job
          # freed nothing from profiles. 1d + keep 5 actually reclaims; the
          # journal (daily 2-50 GiB freed) showed the timer itself was fine.
          extraArgs = "--keep-since 1d --keep 5 --optimise";
        };
      };
    };
  };
}
