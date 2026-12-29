{den, ...}: {
  # DeckCraft (https://github.com/storytold/deckcraft):
  # Open-source presentation software in pure Rust.
  # nixpkgs-unstable at 0.20.0; stable is older, so keep pkgs.unstable.
  den.aspects.apps.office.deckcraft = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [pkgs.unstable.deckcraft];
    };
  };
}
