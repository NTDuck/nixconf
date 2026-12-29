{den, ...}: {
  den.aspects.system.virtualization.waydroid = {
    includes = [
      den.aspects.system.network.nftables
    ];

    nixos = {pkgs, ...}: {
      virtualisation.waydroid = {
        # Module default resolves to the nftables variant.
        enable = true;
      };
    };
  };
}
