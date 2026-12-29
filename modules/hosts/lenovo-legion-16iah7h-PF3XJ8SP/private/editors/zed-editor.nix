{...}: {
  den.aspects.lenovo-legion-16iah7h-PF3XJ8SP = {
    homeManager = {
      programs.zed-editor.userSettings = {
        agent = {
          default_model = {
            # llmux router (OpenAI-compat endpoint,
            # ../dev/agentics/llmux/default.nix). llmux serves
            # /v1/chat/completions; the ninfer provider entry in
            # dev/agentics/harnesses/oh-my-pi.nix pins the real context
            # window for this model.
            provider = "openai";
            model = "qwen4-35b-a3b";
            api_url = "http://127.0.0.1:8092/v1";
          };
          dock = "right";
          favourite_models = [];
          model_parameters = [];
        };
      };
    };
  };
}
