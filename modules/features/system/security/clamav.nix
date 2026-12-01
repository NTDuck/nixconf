{den, ...}: {
  den.aspects.system.security.clamav = {
    nixos = {
      services.clamav = {
        updater.enable = true;
        # daily DB check; hourly (module default) is pointless wakeups on a
        # workstation (same tradeoff as fstrim.nix)
        updater.interval = "daily";

        daemon.enable = true;
        scanner.enable = true;
        # /var/lib excluded: docker/podman/qemu storage on this host would
        # make the nightly clamdscan multi-hour; nix store is immutable so
        # /etc + store need no scanning.
        scanner.scanDirectories = ["/home" "/tmp"];
      };
    };
  };
}
