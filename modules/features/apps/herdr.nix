# herdr (https://herdr.dev): tmux-style terminal multiplexer for coding
# agents — panes marked working/blocked/idle, detach without stopping
# work, agents drive it via CLI + socket API. The HM option used to be
# vendored here (upstream module was HM-master-only, absent from the
# release-26.05 pin); release-26.11 ships modules/programs/herdr.nix and
# nixpkgs 26.11 has the package, so this is now a thin enable switch on
# the upstream option. mutableSettings stays at its default (false =
# immutable config, empty settings leave the file unmanaged) — same
# semantics as the old vendor.
{den, ...}: {
  den.aspects.apps.herdr = {
    # The aspect bundles the enable switch (glow pattern: including the
    # aspect installs the app; opt out by not including it).
    homeManager = {
      programs.herdr.enable = true;
    };
  };
}
