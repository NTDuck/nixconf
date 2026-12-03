{ den, ... }: {
  den.aspects.apps = {
    includes = [
      den.aspects.apps.browsers
      den.aspects.apps.btop
      den.aspects.apps.editors
      den.aspects.apps.file-managers
      den.aspects.apps.gaming
      den.aspects.apps.messaging
      den.aspects.apps.multimedia
      den.aspects.apps.office
      den.aspects.apps.terminals
      den.aspects.apps.torrents
      den.aspects.apps.p7zip
      den.aspects.apps.ripgrep
      den.aspects.apps.zoxide
      den.aspects.apps.rufus
      den.aspects.apps.ventoy
      den.aspects.apps.fastfetch
      den.aspects.apps.speedtest-cli
      # taskwarrior + tomato un-included (2026-11-10 user request);
      # aspects stay declared in their files.
      den.aspects.apps.mermaid
      den.aspects.apps.world-monitor
      # gemini-web2api-go un-included (2026-12-03 user request).
      den.aspects.apps.gnirehtet
      den.aspects.apps.pciutils
      den.aspects.apps.jq
      # glow (2026-11-11 user request): markdown renderer, also yazi's previewer.
      den.aspects.apps.glow
      # herdr (2026-11-27 user request): agent-terminal multiplexer; HM
      # option vendored here (upstream module is HM-master-only).
      den.aspects.apps.herdr
      # openrig (2026-11-28 user request): agent-team harness (rig CLI +
      # TUI + daemon); packaged from source in openrig.nix (not in nixpkgs).
      den.aspects.apps.openrig
    ];
  };
}
