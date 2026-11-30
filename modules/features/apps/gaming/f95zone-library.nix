{den, ...}: {
  # F95zone Library (https://f95zone.to/library-app/):
  # official F95zone desktop app — one library for F95 games, update
  # checks against f95zone.to, review scores, save backups, Wine/Proton
  # launching. Packaged from the upstream AppImage via
  # appimageTools.wrapType2 for non-FUSE execution on NixOS. Runs
  # alongside wlib (2026-11-30 user choice: keep both).
  den.aspects.apps.gaming.f95zone-library = {
    nixos = {
      pkgs,
      lib,
      ...
    }: let
      pname = "f95zone-library";
      version = "1.8.3";

      # Cloudflare fronts f95zone.to: plain curl gets 403, but the nix
      # daemon's fetch reaches it (verified via nix store prefetch-file,
      # 2026-11-30). The ?r=5 cache-buster is part of the official
      # download link; keep it in sync with upstream page updates.
      src = pkgs.fetchurl {
        url = "https://f95zone.to/library-app/F95zone-Library-${version}-x86_64.AppImage?r=5";
        hash = "sha256-ufQipQrqZZZL1D6mz1kjFJ6aUs6IKBhvveYUYi+K1TI=";
      };

      appimageContents = pkgs.appimageTools.extractType2 {
        inherit pname version src;
      };

      f95zone-library = pkgs.appimageTools.wrapType2 {
        inherit pname version src;

        # ldd of usr/bin/f95zone-library (2026-11-30): the webkit2gtk-4.1
        # stack — libEGL/libGL/gbm (libglvnd+mesa), wayland, X11 libs,
        # fontconfig/freetype/harfbuzz/fribidi, libz. Bundled libs cover
        # the GTK/WebKit core; these are the ones ldd could not resolve
        # inside the AppDir.
        extraPkgs = pkgs: [
          pkgs.gtk3
          pkgs.webkitgtk_4_1
          pkgs.libglvnd
          pkgs.mesa
          pkgs.libxkbcommon
          pkgs.wayland
          pkgs.fontconfig
          pkgs.freetype
          pkgs.harfbuzz
          pkgs.fribidi
          pkgs.xorg.libX11
          pkgs.xorg.libxcb
          pkgs.xorg.libXcomposite
          pkgs.xorg.libXcursor
          pkgs.xorg.libXdamage
          pkgs.xorg.libXext
          pkgs.xorg.libXfixes
          pkgs.xorg.libXi
          pkgs.xorg.libXrandr
          pkgs.xorg.libXrender
          pkgs.zstd
        ];

        extraInstallCommands = ''
          install -Dm444 "${appimageContents}/usr/share/applications/F95zone Library.desktop" \
            "$out/share/applications/f95zone-library.desktop"
          install -Dm444 "${appimageContents}/usr/share/icons/hicolor/1024x1024/apps/f95zone-library.png" \
            "$out/share/icons/hicolor/1024x1024/apps/f95zone-library.png"
          install -Dm444 "${appimageContents}/usr/share/icons/hicolor/128x128/apps/f95zone-library.png" \
            "$out/share/icons/hicolor/128x128/apps/f95zone-library.png"
        '';

        meta = {
          description = "F95zone's official desktop library app: your F95zone games, update checks, reviews, save backups and cheats";
          homepage = "https://f95zone.to/library-app/";
          # Upstream ships no license file; binary freeware. Marked
          # unfree until upstream states terms.
          license = lib.licenses.unfree;
          mainProgram = pname;
          platforms = ["x86_64-linux"];
          sourceProvenance = [lib.sourceTypes.binaryNativeCode];
        };
      };
    in {
      environment.systemPackages = [
        f95zone-library
      ];
    };
  };
}
