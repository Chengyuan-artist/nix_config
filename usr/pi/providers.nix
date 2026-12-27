{ config, lib, ... }:
lib.mkIf config.my.pi.enable {
  # Pure endpoint & model catalog metadata (zero secrets; API keys live in
  # ~/Gist/Vault/pi/auth.json via out-of-store symlink in ./sync.nix).
  yq-merge.".pi/agent/models.json" = {
    generator = builtins.toJSON;
    expr.providers = {
      deepseek-jw = {
        baseUrl = "https://i.ai901.top/v1";
        api = "openai-completions";
        models = [
          {
            id = "deepseek-flash";
            name = "DeepSeek V4.1 Flash";
            reasoning = true;
            thinkingLevelMap = {
              minimal = null;
              low = "low";
              medium = null;
              high = "high";
              max = "max";
            };
            input = [ "text" "image" ];
            cost = {
              input = 0.3;
              output = 1.2;
              cacheRead = 0.006;
              cacheWrite = 0;
            };
            contextWindow = 1000000;
            maxTokens = 384000;
            compat = {
              supportsStore = false;
              supportsDeveloperRole = false;
              maxTokensField = "max_tokens";
              requiresReasoningContentOnAssistantMessages = true;
              thinkingFormat = "deepseek";
            };
          }
          {
            id = "deepseek-v4-pro";
            name = "DeepSeek V4 Pro";
            reasoning = true;
            input = [ "text" ];
            cost = {
              input = 1.32;
              output = 3.96;
              cacheRead = 0.044;
              cacheWrite = 0;
            };
            contextWindow = 1000000;
            maxTokens = 384000;
            compat = {
              supportsStore = false;
              supportsDeveloperRole = false;
              maxTokensField = "max_tokens";
              requiresReasoningContentOnAssistantMessages = true;
              thinkingFormat = "deepseek";
              supportsMidConvoSystemMessages = true;
            };
            thinkingLevelMap = {
              minimal = null;
              low = null;
              medium = null;
              high = "high";
              max = "max";
            };
          }
        ];
      };
      openai.baseUrl = "https://i.ai901.top/v1";
      kimi-coding.baseUrl = "https://i.ai901.top";
      google.baseUrl = "https://i.ai901.top/antigravity/v1beta";
    };
  };
}
