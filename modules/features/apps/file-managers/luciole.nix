# luciole (https://github.com/noctalia-dev/luciole): native Wayland file
# manager (C++23, no Qt/GTK). Packaged from its upstream flake — it is not in
# nixpkgs. No `follows` on the input: upstream pins its own nixpkgs and warns
# that following the host's breaks their cachix cache hit (substituter built
# against upstream's pin).
{
  den,
  inputs,
  ...
}: {
  den.aspects.apps.file-managers.luciole = {
    includes = [
      den.aspects.desktop.settings.dconf
      den.aspects.desktop.fs.gvfs
      den.aspects.system.storage.udisks2
    ];

    nixos = {pkgs, ...}: {
      # Upstream's binary cache (same host/key as the noctalia panel aspect);
      # nix.settings extra-* merge, duplicates are harmless.
      # https://docs.noctalia.dev/noctalia/getting-started/nixos/?section=binary-cache#binary-cache
      nix.settings = {
        extra-substituters = ["https://noctalia.cachix.org"];
        extra-trusted-substituters = ["https://noctalia.cachix.org"];
        extra-trusted-public-keys = ["noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="];
      };

      environment.systemPackages = with inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}; [
        default
        # Optional helpers luciole shells out to (PACKAGING.md): media
        # thumbnails, PDF support, encrypted-7z input, terminal selection.
        # ffprobe (part of ffmpeg) is required alongside ffmpeg.
        pkgs.ffmpeg
        pkgs.ffmpegthumbnailer
        pkgs.poppler-utils
        pkgs._7zz
        pkgs.xdg-terminal-exec
      ];
    };

    homeManager = {...}: {
      # gio/xdg-mime rewrite mimeapps.list in place on GUI default-app
      # changes; force + the repo's backupFileExtension self-heals the
      # resulting backup-file collision on every switch (see nemo.nix).
      xdg.configFile."mimeapps.list".force = true;
      xdg.dataFile."applications/mimeapps.list".force = true;

      # Installing luciole does not select it as the inode/directory default
      # (upstream PACKAGING.md "D-Bus activation"); declare it here.
      xdg.mimeApps = {
        enable = true;
        defaultApplications."inode/directory" = ["dev.noctalia.luciole.desktop"];
      };
    };
  };
}
