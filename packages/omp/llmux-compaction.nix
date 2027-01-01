# Compaction threshold overrides for llmux `:mr` models (shared omp config).
#
# llmux `:mr` entries default to a 32768-token context. OMP's fixed system
# prompt + instruction files + skills + built-in tool schemas consume ~13-15K
# tokens. With the default legacy threshold (window minus 16K reserve =
# 16,384), the 80% recovery band is only 13,107 tokens, so automatic
# maintenance pauses immediately:
#   "Compaction cannot create headroom — ... system prompt and always-sent
#    tool schemas alone exceed the recovery band"
# 85% raises the 32K trigger to 27,852 and its recovery band to 22,281,
# leaving room for fixed context plus recent history while retaining ~4.9K
# tokens of output headroom. Larger active shapes scale proportionally.
let
  profile = builtins.fromJSON (builtins.readFile ../../modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private/dev/agentics/llmux/profile.json);

  isMr = entry: let
    id = entry.id;
    len = builtins.stringLength id;
  in
    len >= 3 && builtins.substring (len - 3) 3 id == ":mr";

  mrEntries = builtins.filter isMr profile.entries;
in {
  modelThresholds = builtins.listToAttrs (map (entry: {
      name = "llmux/${entry.id}";
      value = "85%";
    })
    mrEntries);
}
