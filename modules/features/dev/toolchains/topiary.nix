{den, ...}: {
  den.aspects.dev.toolchains.topiary = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [
        # Upstream now adds the aws-lc (topiary) and oniguruma (nickel)
        # system deps itself.
        pkgs.unstable.topiary
        pkgs.unstable.nickel
        pkgs.unstable.ts_query_ls # .scm
      ];
    };
  };
}
