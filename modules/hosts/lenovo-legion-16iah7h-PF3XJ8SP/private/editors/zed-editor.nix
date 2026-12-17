{...}: {
  den.aspects.lenovo-legion-16iah7h-PF3XJ8SP = {
    homeManager = {
      programs.zed-editor.userSettings = {
        agent = {
          default_model = {
            # ninfer 0.15.0 DFlash2 (OpenAI-compat endpoint,
            # ../dev/agentics/ninfer/default.nix). ninfer serves
            # /v1/chat/completions; the ninfer provider entry in
            # dev/agentics/harnesses/oh-my-pi.nix pins the real context
            # window (262144, NINFER_FALLBACK=off keeps it exact).
            provider = "openai";
            model = "qwen4-35b-a3b-gsq-q3k";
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
