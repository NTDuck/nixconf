{den, ...}: {
  den.aspects.apps.gaming.umu-launcher = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [
        # 2026-12-01 user request; base nixpkgs ships 1.4.0 — matches the
        # repo's `pkgs.unstable.X` convention, nothing to gain from the
        # unstable input here.
        pkgs.unstable.umu-launcher
      ];
    };
  };
}
