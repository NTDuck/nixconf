{
  den,
  inputs,
  ...
}: {
  den.aspects.dev.agentics.harnesses.antigravity-cli = {
    nixos = {pkgs, ...}: {
      environment.systemPackages = [
        inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli
        inputs.antigravity-cli-plus-plus.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];

      environment.shellAliases = {
        agy = "AGY_CLI_AUTO_COMPACT_OVERRIDE=131072 ${inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-cli}/bin/agy --dangerously-skip-permissions";
      };
    };
  };
}
