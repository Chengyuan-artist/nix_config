{ pkgs, ... }:
{
  programs.neovim = {
    initLua = /*lua*/ ''
      local function set_metals_status(text)
        vim.g.metals_status = (text and text ~= "") and (text .. " ") or ""
        vim.cmd.redrawstatus()
      end

      vim.o.statusline = vim.o.statusline:gsub("%%=", '%%=%%{get(g:,"metals_status","")}', 1)

      vim.lsp.config("metals", {
        -- Xiangshan kuminghuv3's mill will use build.mill, so add the marker here to let metals be able to recognize
        root_markers = { "build.sbt", { "build.sc", "build.mill" }, { "build.gradle", "build.gradle.kts" }, "pom.xml" },
        init_options = {
          statusBarProvider = "on",
          icons = "unicode",
        },
        handlers = {
          ["metals/status"] = function(_, result)
            set_metals_status(result and not result.hide and result.text or "")
          end,
        },
        on_exit = function()
          vim.schedule(function() set_metals_status("") end)
        end,
      })
      vim.lsp.enable("metals")
    '';

    extraPackages = [
      ((pkgs.metals.override {
        jre = pkgs.jre;
      }).overrideAttrs (old: {
        extraJavaOpts = toString [
          old.extraJavaOpts
          # Use mill from the system when available.
          "-Dmetals.millScript=mill"
          "-Dmetals.javaHome=${pkgs.jre}"
          "-Dmetals.defaultBspToBuildTool=true"
        ];
      }))
      (pkgs.coursier.override { jre = pkgs.jre; })
    ];
  };
}
