{den, ...}: {
  den.hosts.x86_64-linux.lenovo-legion-16iah7h-PF3XJ8SP = {
    users.ayin = {};
  };

  den.aspects.lenovo-legion-16iah7h-PF3XJ8SP = {
    includes = [
      den.aspects.apps.browsers.chromium
      den.aspects.apps.browsers.zen-browser
      den.aspects.apps.btop
      den.aspects.apps.p7zip
      den.aspects.apps.ripgrep
      den.aspects.apps.tmux
      den.aspects.apps.zoxide
      den.aspects.apps.rufus
      # ventoy (2026-11-18 user request): multi-boot USB toolkit; hosts
      # enumerate aspects explicitly, so it must be listed here too.
      den.aspects.apps.ventoy
      den.aspects.apps.pciutils
      den.aspects.apps.jq
      den.aspects.apps.editors.helix
      den.aspects.apps.editors.zed-editor
      den.aspects.apps.editors.openidea
      # luciole (2026-11-30 user request): replaces nemo as the legion
      # file manager (nemo removed from this host list; other hosts
      # still get it via the file-managers umbrella).
      den.aspects.apps.file-managers.luciole
      den.aspects.apps.file-managers.tfm
      den.aspects.apps.file-managers.yazi
      # glow (2026-11-11 user request): markdown renderer (also yazi previewer).
      den.aspects.apps.glow
      # herdr (2026-11-27 user request): terminal multiplexer for coding
      # agents; legion is the agent workstation.
      den.aspects.apps.herdr
      # openrig (2026-11-28 user request): agent-team harness (rig CLI +
      # TUI + daemon); legion is the agent workstation.
      den.aspects.apps.openrig
      # terabox (2026-11-25 user request): official TeraBox desktop client.
      den.aspects.apps.terabox
      den.aspects.apps.gaming.itch
      den.aspects.apps.gaming.mangohud
      # wlib umbrella: includes gaming.wine + rpgmakermlinux-cicpoffs
      # den.aspects.apps.gaming.wlib
      # f95zone-library (2026-11-30 user request): official F95zone
      # Library app, alongside wlib (user chose to keep both).
      den.aspects.apps.gaming.f95zone-library
      den.aspects.apps.gaming.roleplaying.risuai
      den.aspects.apps.gaming.roleplaying.sillytavern
      den.aspects.apps.gaming.roleplaying.rp
      den.aspects.apps.gaming.steam
      # umu-launcher (2026-12-01 user request): umu-run Proton launcher.
      den.aspects.apps.gaming.umu-launcher
      den.aspects.apps.gaming.romi
      # darling-lol un-included (2026-11-15 user request, hours after
      # install — upstream README: the environment currently triggers
      # 3-day "UNSUPPORTED_THIRD_PARTY_TOOLS" suspensions).
      # lemonhunt un-included (2026-11-10 user request).
      den.aspects.remote-desktop.sunshine
      den.aspects.system.network.tailscale
      den.aspects.system.network.wait-online
      # clamav (2026-12-01 user request): antivirus — freshclam daily, clamd
      # + nightly clamdscan over /home and /tmp.
      den.aspects.system.security.clamav
      den.aspects.apps.messaging.discord
      # lark-cli un-included (2026-11-10 user request).
      den.aspects.apps.messaging.telegram
      den.aspects.apps.multimedia.ffmpeg
      den.aspects.apps.multimedia.gallery-dl
      den.aspects.apps.multimedia.imv
      den.aspects.apps.multimedia.mpv
      den.aspects.apps.multimedia.obs-studio
      den.aspects.apps.multimedia.yt-dlp
      den.aspects.apps.multimedia.youtube-music
      den.aspects.apps.multimedia.vlc
      den.aspects.apps.office.libreoffice
      den.aspects.apps.office.pandoc
      den.aspects.apps.office.texlive
      den.aspects.apps.office.zathura
      # Rust Office suite (2026-11-07 user request): WordCraft, GridCraft, DeckCraft
      den.aspects.apps.office.wordcraft
      den.aspects.apps.office.gridcraft
      den.aspects.apps.office.deckcraft
      den.aspects.apps.mermaid
      den.aspects.apps.editors.obsidian
      # emeraldian, taskwarrior, tomato un-included (2026-11-10 user
      # request).
      # SQL clients moved dev.toolchains.sql → apps.sql (2026-11-10);
      # re-listed explicitly since the dev umbrella no longer carries
      # the app clients.
      den.aspects.apps.sql.dbeaver
      den.aspects.apps.sql.tabularis
      den.aspects.apps.world-monitor
      den.aspects.apps.gods-eye-view
      # gemini-web2api-go un-included (2026-12-03 user request).
      den.aspects.apps.gnirehtet
      den.aspects.apps.fastfetch
      den.aspects.apps.speedtest-cli
      # Zalo reinstated 2026-12-16 (user request); un-included 2026-11-10.
      den.aspects.apps.messaging.zalo
      den.aspects.apps.terminals.ghostty
      # terminals: foot/kitty deliberately EXCLUDED — ghostty is the
      # terminal (user rule of thumb: keep every feature except where a
      # better alternative exists; ghostty > foot/kitty).
      den.aspects.apps.torrents.rtorrent
      den.aspects.apps.torrents.torrent-tui
      den.aspects.apps.torrents.webtorrent
      # learnharness un-included (2026-11-10 user request).
      den.aspects.dev
      # hermes agent un-included (2026-12-22 user request); aspect remains
      # declared in hermes.nix and is not in the harnesses umbrella.
      # den.aspects.dev.agentics.harnesses.hermes
      # openhands un-included (2026-12-29 user request); aspect remains
      # declared in openhands.nix and is not in the agentics umbrella.
      # den.aspects.dev.agentics.openhands
      den.aspects.dev.agentics.paseo
      den.aspects.dev.gitlab-runner
      den.aspects.system.bluetooth
      den.aspects.system.boot.systemd
      den.aspects.system.hardware.openrgb
      den.aspects.system.kernel.cachyos-kernel
      den.aspects.system.network.cloudflare-warp
      den.aspects.system.network.nftables
      den.aspects.system.network.protonvpn
      den.aspects.system.network.resolved
      den.aspects.system.network.ssh
      den.aspects.system.nix
      den.aspects.system.nix.lix
      den.aspects.system.secrets.agenix
      den.aspects.system.settings
      den.aspects.system.storage.udisks2
      den.aspects.system.storage.fstrim
      den.aspects.system.swap.zram
      # power-profiles-daemon/thermald/throttled/tlp/powertop deliberately
      # EXCLUDED. PPD's profile set (low-power/balanced/performance)
      # cannot represent legion's "custom" profile and its reassertion
      # overwrites a custom-mode write seconds later — legion_gui's
      # custom mode "jumps back" with PPD running (proven 2026-09-15:
      # custom sticks indefinitely with PPD stopped, reverts ~2s with it
      # active). thermald/throttled/tlp fight custom platform_profile
      # writes the same way; powertop's USB autosuspend breaks the eGPU
      # link and input devices mid-session. legion_laptop drives
      # platform_profile itself; upower arrives via noctalia's includes.
      den.aspects.system.virtualization.docker
      den.aspects.system.virtualization.kubernetes
      den.aspects.system.virtualization.qemu
      den.aspects.system.virtualization.waydroid
      den.aspects.system.virtualization.podman
      (den.aspects.desktop.compositors.mangowm {
        terminal = pkgs: "${pkgs.unstable.ghostty}/bin/ghostty";
      })
      den.aspects.desktop.audio.pipewire
      den.aspects.desktop.audio.visualization.cava
      den.aspects.desktop.auth.gnome-keyring
      den.aspects.desktop.auth.polkit
      den.aspects.desktop.clipboard.cliphist
      den.aspects.desktop.fs.gvfs
      (den.aspects.desktop.greeters.tuigreet {
        session = config: "${config.programs.mango.package}/bin/mango";
        autologin = true;
      })
      den.aspects.desktop.input.keyd
      # kanshi: display geometry is owned by mango's monitorrules (host
      # private/compositors/mangowm) — they mirror HDMI externals onto
      # eDP-1's position and re-assert on hotplug. A bare include of the
      # parameterized kanshi aspect is silently inert (its required args
      # are never fed by sibling list entries), so it is deliberately NOT
      # included here.
      den.aspects.desktop.launchers.dmenu
      den.aspects.desktop.panels.noctalia
      # panels: waybar/quickshell deliberately EXCLUDED on legion — noctalia
      # is the shell here (its own notification daemon replaces mako too;
      # enable_daemon = true). waybar/quickshell remain DELL/labwc aspects.
      den.aspects.desktop.screenshots.flameshot
      den.aspects.desktop.screenshots.gpu-screen-recorder
      den.aspects.desktop.settings.dconf
      den.aspects.desktop.shells.prompts.starship
      den.aspects.desktop.shells.zsh
      den.aspects.desktop.theming.stylix
      # Wayland extras: mango has native xwayland (xwayland_ignore_scale),
      # so the standalone xwayland-satellite user service (HM) is redundant
      # here; it stays for labwc hosts if needed.
    ];
  };
}
