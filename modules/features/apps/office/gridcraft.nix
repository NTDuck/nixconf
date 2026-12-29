{den, ...}: {
  # GridCraft (https://github.com/storytold/gridcraft):
  # Open-source spreadsheet software in pure Rust.
  # nixpkgs-unstable at 0.20.0; stable is older, so keep pkgs.unstable.
  den.aspects.apps.office.gridcraft = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.unstable.gridcraft];
    };
  };
}
