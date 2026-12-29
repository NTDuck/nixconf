{den, ...}: {
  # Paseo (https://paseo.sh/) — self-hosted daemon/CLI and desktop app for
  # orchestrating multiple coding agents. Both packages are available in
  # locked nixpkgs-unstable (0.21.5) and cached on cache.nixos.org.
  den.aspects.dev.agentics.paseo = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [
        pkgs.unstable.paseo
        pkgs.unstable.paseo-desktop
      ];
    };
  };
}
