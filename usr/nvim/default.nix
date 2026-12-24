{pkgs, ...}:
{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;

    extraConfig = /*vim*/ ''
      set expandtab
      set tabstop=2
      set shiftwidth=2
      iabbrev <expr> ddate strftime('[edit at %Y-%m-%d]')
    '';

    initLua = /*lua*/ ''
      vim.opt.number = true
      vim.opt.signcolumn = 'yes:1'      -- 决定 %s 占几格
      vim.opt.statuscolumn = '%s%=%l '  -- 左图标，行号右对齐，同一列
      
      vim.opt.clipboard = "unnamedplus"

      -- SSH 环境使用 OSC 52，将内容复制到客户端剪贴板
      if vim.env.SSH_TTY or vim.env.SSH_CONNECTION then
        local osc52 = require("vim.ui.clipboard.osc52")

        vim.g.clipboard = {
          name = "OSC 52",
          copy = {
            ["+"] = osc52.copy("+"),
            ["*"] = osc52.copy("*"),
          },
          paste = {
            ["+"] = osc52.paste("+"),
            ["*"] = osc52.paste("*"),
          },
        }
      end

      -- 默认关闭不可见字符显示
      vim.opt.list = false

      -- 自定义不可见字符的显示样式（按需删减）
      vim.opt.listchars = {
        space = "·",
        tab = "» ",
        trail = "·",
        nbsp = "␣",
        eol = "↵",
      }

      -- 仅在可视模式（v / V / <C-v>）下开启当前窗口的 list
      local group = vim.api.nvim_create_augroup("VisualListChars", { clear = true })
      vim.api.nvim_create_autocmd("ModeChanged", {
        group = group,
        pattern = "*",
        callback = function()
          local mode = vim.v.event.new_mode
          -- \x16 对应 <C-v>（可视块模式）
          vim.wo.list = mode:match("^[vV\x16]") ~= nil
        end,
      })
    '';
  };

  imports = [
    ./gitsigns
    ./snacks
    ./mini-nvim.nix
    ./blink-cmp.nix
    ./auto-sessions.nix
    ./venn-nvim.nix
  ];

  programs.neovim.extraPackages = [
    pkgs.tree-sitter
  ];

  programs.neovim.plugins = [
    pkgs.vimPlugins.vim-easy-align
    {
      plugin = pkgs.vimPlugins.tokyonight-nvim;
      type = "lua";
      config = ''
        vim.cmd[[colorscheme tokyonight-night]]
      '';
    }
    {
      plugin = pkgs.vimPlugins.nvim-treesitter.withPlugins (_:
        pkgs.vimPlugins.nvim-treesitter.allGrammars ++ [
          (pkgs.tree-sitter.buildGrammar {
            language = "veryl";
            version = "0.1.0";
            src = (import ../../npins).tree-sitter-veryl;
          })
        ]);
      type = "lua";
      config = ''
        vim.filetype.add({ extension = {
          veryl = "veryl",
          v = "verilog",
          vh = "verilog",
          sv = "systemverilog",
          svh = "systemverilog",
        } })
        vim.api.nvim_create_autocmd("FileType", {
          callback = function(args) pcall(vim.treesitter.start, args.buf) end,
        })
      '';
    }
    {
      plugin = pkgs.vimPlugins.zig-vim;
      type = "lua";
      config = ''
        -- don't show parse errors in a separate window
        vim.g.zig_fmt_parse_errors = 0
        -- disable format-on-save from `ziglang/zig.vim`
        vim.g.zig_fmt_autosave = 0
      '';
    }
    {
      plugin = pkgs.vimPlugins.todo-comments-nvim;
      type = "lua";
      config = ''
        require("todo-comments").setup({
          -- 可以在此自定义配置选项
          signs = true, -- 标语栏显示图标
          highlight = {
            after = "",
            pattern = [=[.*<(KEYWORDS)\s*[:：]]=],
            comments_only = false,
          },
          search = {
            pattern = [=[\b(KEYWORDS)[:：]]=], -- ripgrep regex
          },
        })
      '';
    }
#    {
#      plugin = pkgs.vimPlugins.nvim-tree-lua;
#      type = "lua";
#      config = ''
#        -- disable netrw at the very start of your init.lua
#        vim.g.loaded_netrw = 1
#        vim.g.loaded_netrwPlugin = 1
#
#        -- optionally enable 24-bit colour
#        vim.opt.termguicolors = true
#
#        -- empty setup using defaults
#        require("nvim-tree").setup({
#          renderer = {
#            -- 使用自定义函数来处理根目录标题的显示
#            root_folder_label = function(path)
#              -- 只截取并显示最后一级文件夹的名字
#              return vim.fs.basename(path)
#            end,
#          },
#          update_focused_file = {
#	          enable = true,
#          },
#        })
#
#        -- 使用 <leader>e 切换显示/关闭 nvim-tree
#        vim.keymap.set('n', '<leader>e', ':NvimTreeToggle<CR>', { noremap = true, silent = true })
#      '';
#    }
    {
      plugin = pkgs.vimPlugins.outline-nvim;
      type = "lua";
      config = ''
        require("outline").setup()
        vim.keymap.set('n', '<leader>o', require('outline').toggle)
      '';
    }
  ];
}
