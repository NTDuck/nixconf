{
  den,
  inputs,
  ...
}: {
  den.aspects.apps.gaming.wlib = {
    includes = [
      den.aspects.apps.gaming.wine
      den.aspects.apps.gaming.rpgmakermlinux-cicpoffs
    ];

    nixos = {
      pkgs,
      lib,
      ...
    }: let
      pname = "wlib";
      # Frozen at v0.3.4: v1.1.0 refactored api.py (2648 lines) into
      # core/api_mixins/*.py, so every hunk of
      # wlib-extension-permissions.patch fails to apply. Re-bump only
      # after regenerating the patch against the mixin layout; until
      # then update-pins.sh keeps this pin frozen (FROZEN_PINS).
      version = "0.3.4";

      src = pkgs.fetchurl {
        url = "https://github.com/kirin-3/wLib/releases/download/v${version}/wLib-v${version}-linux-x86_64.AppImage";
        hash = "sha256-TC66OKZkpgCGh/PtLntqze7zq2Gar4ypX6QC8pfvMz0=";
      };

      appimageContents = pkgs.appimageTools.extractType2 {
        inherit pname version src;
        postExtract = ''
          ${pkgs.patch}/bin/patch -p1 -d $out < ${inputs.self}/modules/features/apps/gaming/wlib-extension-permissions.patch
        '';
      };

      wlib = pkgs.appimageTools.wrapAppImage {
        inherit pname version;
        src = appimageContents;

        extraPkgs = pkgs: [
          pkgs.cabextract
          pkgs.gtk3
          pkgs.libglvnd
          pkgs.libxcb
          pkgs.libxcb-cursor
          pkgs.libxcb-image
          pkgs.libxcb-keysyms
          pkgs.libxcb-render-util
          pkgs.libxcb-wm
          pkgs.libxkbcommon
          pkgs.mesa-demos
          pkgs.p7zip
          pkgs.unzip
          pkgs.wayland
          pkgs.wineWow64Packages.stableFull
          pkgs.winetricks
        ];

        extraInstallCommands = ''
          install -Dm444 "${appimageContents}/wlib.desktop" "$out/share/applications/wlib.desktop"
          install -Dm444 "${appimageContents}/wlib.svg" "$out/share/icons/hicolor/scalable/apps/wlib.svg"
          install -Dm444 "${appimageContents}/usr/bin/wlib.png" "$out/share/icons/hicolor/256x256/apps/wlib.png"
        '';

        meta = {
          # https://github.com/kirin-3/wLib
          description = "wLib is a native Linux desktop application for managing, launching, and updating your F95Zone game library.";
          homepage = "https://github.com/kirin-3/wLib";
          license = lib.licenses.gpl3Plus;
          mainProgram = pname;
          platforms = ["x86_64-linux"];
          sourceProvenance = [
            lib.sourceTypes.binaryNativeCode
          ];
        };
      };
    in {
      environment.systemPackages = [
        wlib
      ];
    };
  };
}
