{den, ...}: {
  den.aspects.desktop.auth.gnome-keyring = {
    includes = [
      den.aspects.desktop.settings.dconf
    ];

    nixos = {
      security.pam.services.greetd.enableGnomeKeyring = true;
      security.pam.services.login.enableGnomeKeyring = true;
    };

    homeManager = {pkgs, ...}: {
      services.gnome-keyring = {
        enable = true;
        package = pkgs.unstable.gnome-keyring;
      };

      # home.sessionVariables = {
      #   SSH_AUTH_SOCK = "/run/user/$UID/keyring/ssh";
      #   GNOME_KEYRING_CONTROL = "/run/user/$UID/keyring";
      # };
    };
  };
}
