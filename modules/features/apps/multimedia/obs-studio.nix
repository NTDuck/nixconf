{den, ...}: {
  den.aspects.apps.multimedia.obs-studio = {
    homeManager = {pkgs, ...}: {
      programs.obs-studio = {
        enable = true;
        # Stable pin (2026-12-04): unstable's obs 33.0.3 wrapper fails to
        # build on 26.11 — its builder does `rm -r $out/share/obs/obs-plugins`
        # unconditionally, but obs 33 no longer ships that dir. No recorded
        # reason for the old unstable pin (scaffold-era default).
        package = pkgs.obs-studio;
      };
    };
  };
}
