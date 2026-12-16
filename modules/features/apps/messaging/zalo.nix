{
  den,
  inputs,
  ...
}: {
  # Zalo for Linux (VN-Linux-Family community port of the Zalo desktop
  # client). Upstream ships its own Nix flake packaging the release
  # AppImage — the DwarFS payload needs their dwarfsextract recipe (the
  # local appimageTools.wrapType2/extractType2 recipe can't read it, and
  # their runtime can't run in the build sandbox), so the aspect consumes
  # their nixosModule (programs.zalo) instead of hand-rolling the package.
  # 2026-12-16: reinstated on both hosts (user request); replaces the
  # realdtn2/zalo-linux-2026 AppImage source used before (that repo 404s —
  # see scripts/update-pins.sh pin_zalo).
  den.aspects.apps.messaging.zalo = {
    nixos = {
      imports = [
        inputs.zalo-for-linux.nixosModules.default
      ];

      # The module adds cfg.package (self.packages.<system>.zalo, variant
      # "zadark" by default) to systemPackages; knob: programs.zalo.variant /
      # commandLineArgs (e.g. [ "--hidden" ] starts in the tray).
      programs.zalo.enable = true;
    };
  };
}
