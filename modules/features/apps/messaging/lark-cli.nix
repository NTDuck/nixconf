{den, ...}: {
  # Official Lark/Feishu CLI. Now in nixpkgs-unstable (1.0.100 at pin;
  # hand-rolled version was 1.0.101) — upstream fetchurl/mkDerivation dropped.
  den.aspects.apps.messaging.lark-cli = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.unstable.lark-cli];
    };
  };
}
