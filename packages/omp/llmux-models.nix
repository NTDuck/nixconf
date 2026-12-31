# Canonical OMP model catalog for the Legion llmux router.
#
# Derived from Legion's llmux profile.json so the OMP models.yml ids stay in
# lockstep with llmux's `<variant>:sr` / `<variant>:mr` entries (38 total).
# Friendly names, modalities, and base maxTokens live here once; MR entries
# are capped to their 32768 contextWindow (profile-reported contexts win).
{lib}: let
  profile = builtins.fromJSON (builtins.readFile ../../modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private/dev/agentics/llmux/profile.json);

  variants = {
    "bonsai2.5-27b-pq2" = {
      name = "Ternary-Bonsai-2.5-27B-PQ2_0";
      mrName = "Ternary-Bonsai-2.5-27B-PTQ1_0";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "bonsai2.5-27b-pq2+abl" = {
      name = "Ternary-Bonsai-2.5-27B-PQ2_0 (AtomicChat Abliteration LoRA)";
      mrName = "Ternary-Bonsai-2.5-27B-PTQ1_0 (AtomicChat Abliteration LoRA)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "bonsai2.5-27b-pq2+loop" = {
      name = "Ternary-Bonsai-2.5-27B-PQ2_0 (Loop 3)";
      mrName = "Ternary-Bonsai-2.5-27B-PTQ1_0 (Loop 3)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "bonsai2.5-27b-pq2+loop2" = {
      name = "Ternary-Bonsai-2.5-27B-PQ2_0 (Loop 2)";
      mrName = "Ternary-Bonsai-2.5-27B-PTQ1_0 (Loop 2)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 32768;
    };
    "qwen3.8-27b" = {
      name = "Qwen3.8-27B";
      mrName = "Qwen3.8-27B Swift-1.5 IQ2_S";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "qwen3.8-27b+abl" = {
      name = "Qwen3.8-27B (mrfakename Rank-1 Abliteration LoRA)";
      mrName = "Qwen3.8-27B Swift-1.5 IQ2_S (mrfakename Rank-1 Abliteration LoRA)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "qwen3.8-27b+pi" = {
      name = "Qwen3.8-27B (Harness Hub Pi LoRA)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "qwen3.8-27b+think-pi" = {
      name = "Qwen3.8-27B (Harness Hub Think-Pi LoRA)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 32768;
    };
    "qwen3.8-27b+loop" = {
      name = "Qwen3.8-27B (Loop 3)";
      mrName = "Qwen3.8-27B Swift-1.5 IQ2_S (Loop 3)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 65536;
    };
    "qwen3.8-27b+loop2" = {
      name = "Qwen3.8-27B (Loop 2)";
      mrName = "Qwen3.8-27B Swift-1.5 IQ2_S (Loop 2)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 32768;
    };
    "qwen3.8-27b+loop4" = {
      name = "Qwen3.8-27B (Loop 4)";
      mrName = "Qwen3.8-27B Swift-1.5 IQ2_S (Loop 4)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 32768;
    };
    "qwen4-35b-a3b" = {
      name = "Qwen4-35B-A3B-UD-IQ4_XS";
      mrName = "Qwen4-35B-A3B-UD-IQ1_S";
      reasoning = true;
      input = ["text"];
      maxTokens = 65536;
    };
    "qwen4-35b-a3b+abl" = {
      name = "Qwen4-35B-A3B-UD-IQ4_XS (OpenUncensored)";
      mrName = "Qwen4-35B-A3B-UD-IQ1_S (OpenUncensored)";
      reasoning = true;
      input = ["text"];
      maxTokens = 32768;
    };
    "qwen4-35b-a3b+loop" = {
      name = "Qwen4-35B-A3B-UD-IQ4_XS (Loop 3)";
      mrName = "Qwen4-35B-A3B-UD-IQ1_S (Loop 3)";
      reasoning = true;
      input = ["text"];
      maxTokens = 32768;
    };
    "qwen4-35b-a3b+loop2" = {
      name = "Qwen4-35B-A3B-UD-IQ4_XS (Loop 2)";
      mrName = "Qwen4-35B-A3B-UD-IQ1_S (Loop 2)";
      reasoning = true;
      input = ["text"];
      maxTokens = 32768;
    };
    "qwen4-35b-a3b+loop4" = {
      name = "Qwen4-35B-A3B-UD-IQ4_XS (Loop 4)";
      mrName = "Qwen4-35B-A3B-UD-IQ1_S (Loop 4)";
      reasoning = true;
      input = ["text"];
      maxTokens = 32768;
    };
    "muse-glimmer-1.5" = {
      name = "Muse Glimmer 1.5 30B NVFP4";
      mrName = "Muse Glimmer 1.5 30B GSQ-RCO IQ2_S";
      reasoning = true;
      input = ["text"];
      maxTokens = 32768;
    };
    "muse-glimmer-1.5+abl" = {
      name = "Muse Glimmer 1.5 30B NVFP4 (OpenUncensored)";
      mrName = "Muse Glimmer 1.5 30B GSQ-RCO IQ2_S (OpenUncensored)";
      reasoning = true;
      input = ["text"];
      maxTokens = 32768;
    };
    "minicpm-o-5.5" = {
      name = "MiniCPM-o 5.5 Q3_K_M (text+vision)";
      reasoning = true;
      input = ["text" "image"];
      maxTokens = 32768;
    };
  };

  toModel = entry: let
    isMr = lib.hasSuffix ":mr" entry.id;
    suffix = if isMr then "mr" else "sr";
    baseId = lib.removeSuffix ":${suffix}" entry.id;
    base = variants.${baseId};
    contextWindow = entry.context;
  in {
    id = entry.id;
    name = "${if isMr && base ? mrName then base.mrName else base.name} (${lib.toUpper suffix})";
    reasoning = base.reasoning;
    input = base.input;
    contextWindow = contextWindow;
    maxTokens =
      if base.maxTokens > contextWindow
      then contextWindow
      else base.maxTokens;
  };

  models = map toModel profile.entries;
in {
  inherit models;
  enabledModels = map (model: "llmux/${model.id}") models;
}
