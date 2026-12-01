{den, ...}: {
  den.aspects.apps.gaming.umu-launcher = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [
        # 2026-12-01 user request. unstable = 1.4.4 vs stable's 1.4.0 (umu
        # tracks Proton runtime compatibility, so newer matters); the FHS-env
        # closure (-fhsenv-*) is nixpkgs' standard umu packaging in BOTH
        # channels, so unstable adds no wrapper cost.
        pkgs.unstable.umu-launcher
      ];
    };
  };
}
