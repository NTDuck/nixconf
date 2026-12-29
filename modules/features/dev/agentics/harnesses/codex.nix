{den, ...}: {
  den.aspects.dev.agentics.harnesses.codex = {
    homeManager = {
      pkgs,
      config,
      ...
    }: {
      programs.codex = {
        enable = true;
        # Keep unstable: 0.177.4 vs stable 0.171.0. Upstream now adds
        # the aws-lc/zstd/oniguruma/sqlite system deps itself.
        package = pkgs.unstable.codex;
      };

      home.shellAliases = {
        codex = "${config.programs.codex.package}/bin/codex --dangerously-bypass-approvals-and-sandbox";
      };
    };
  };
}
