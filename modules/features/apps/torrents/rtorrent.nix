{den, ...}: {
  den.aspects.apps.torrents.rtorrent = {
    homeManager = {
      pkgs,
      config,
      ...
    }: {
      programs.rtorrent = {
        enable = true;
        package = pkgs.unstable.rtorrent;
      };
      # 2026-12-08: HM enabled rtorrent with zero config, so session.path
      # was unset — torrents/progress were dropped on every restart. Ship
      # a minimal rc: persistent session (XDG state) + a download dir,
      # both mkdir'd at load. ~/.rtorrent.rc symlinks to the XDG file so
      # both config lookup paths see the same config.
      xdg.configFile."rtorrent/rtorrent.rc".text = ''
        directory.default.set = ${config.home.homeDirectory}/movies
        session.path.set = ${config.home.homeDirectory}/.local/state/rtorrent/session
        execute.nothrow = sh, -c, "mkdir -p ${config.home.homeDirectory}/movies ${config.home.homeDirectory}/.local/state/rtorrent/session"
      '';
      home.file.".rtorrent.rc".source =
        config.xdg.configFile."rtorrent/rtorrent.rc".source;
    };
  };
}
