{ pkgs, ... }:

{
  programs.opencode = {
    enable = true;
    package = pkgs.llm-agents.opencode;
    settings = {
      provider.litellm = {
        npm = "@ai-sdk/openai-compatible";
        name = "LiteLLM";
        options = {
          baseURL = "https://litellm.yqyoi.dev/v1";
          apiKey = "{env:LITELLM_API_KEY}";
        };
        models = {
          "deepseek-v4-flash" = {
            name = "DeepSeek V4 Flash";
          };
          "deepseek-v4-pro" = {
            name = "DeepSeek V4 Pro";
          };
          "glm-5.1" = {
            name = "GLM 5.1";
          };
          "glm-5.2" = {
            name = "GLM 5.2";
          };
          "qwen3.6-plus" = {
            name = "Qwen 3.6 Plus";
          };
          "qwen3.7-plus" = {
            name = "Qwen 3.7 Plus";
          };
          "qwen3.7-max" = {
            name = "Qwen 3.7 Max";
          };
          "kimi-k2.6" = {
            name = "Kimi K2.6";
          };
          "kimi-k2.7-code" = {
            name = "Kimi K2.7 Code";
          };
          "mimo-v2.5-pro" = {
            name = "MiMo-V2.5-Pro";
          };
          "mimo-v2.5" = {
            name = "MiMo-V2.5";
          };
        };
      };
      provider.opencode = {
        models = {
          "glm-5.3-flash-free" = {
            limit = {
              context = 1000000;
              output = 32000;
            };
            options.reasoningEffort = "max";
          };
          "deepseek-v4.1-flash-free" = {
            limit = {
              context = 1000000;
              output = 32000;
            };
            options.reasoningEffort = "max";
          };
        };
      };
      small_model = "opencode/glm-5.3-flash-free";
      model = "opencode/deepseek-v4.1-flash-free";
      default_agent = "build";
      autoupdate = false;
      permission = {
        edit = "allow";
        bash = {
          "*" = "ask";
          "pwd" = "allow";
          "ls" = "allow";
          "ls *" = "allow";
          "git status" = "allow";
          "git status *" = "allow";
          "git diff" = "allow";
          "git diff *" = "allow";
          "git push *" = "ask";
        };
      };
    };
  };
}
