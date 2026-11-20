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
    '';
  };

  imports = [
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
    {
      plugin = pkgs.vimPlugins.gitsigns-nvim;
      type = "lua";
      config = ''
        require('gitsigns').setup({
          current_line_blame = true,
          current_line_blame_opts = {
            delay = 300,
          },
          on_attach = function(bufnr)
            local gitsigns = require('gitsigns')

            local function map(mode, l, r, opts)
              opts = opts or {}
              opts.buffer = bufnr
              vim.keymap.set(mode, l, r, opts)
            end

            -- Navigation
            map('n', ']c', function()
              if vim.wo.diff then
                vim.cmd.normal({']c', bang = true})
              else
                gitsigns.nav_hunk('next')
              end
            end)

            map('n', '[c', function()
              if vim.wo.diff then
                vim.cmd.normal({'[c', bang = true})
              else
                gitsigns.nav_hunk('prev')
              end
            end)

            -- Actions
            map('n', '<leader>hs', gitsigns.stage_hunk)
            map('n', '<leader>hr', gitsigns.reset_hunk)

            map('v', '<leader>hs', function()
              gitsigns.stage_hunk({ vim.fn.line('.'), vim.fn.line('v') })
            end)

            map('v', '<leader>hr', function()
              gitsigns.reset_hunk({ vim.fn.line('.'), vim.fn.line('v') })
            end)

            map('n', '<leader>hS', gitsigns.stage_buffer)
            map('n', '<leader>hR', gitsigns.reset_buffer)
            map('n', '<leader>hp', gitsigns.preview_hunk)
            map('n', '<leader>hi', gitsigns.preview_hunk_inline)

            map('n', '<leader>hb', function()
              gitsigns.blame_line({ full = true })
            end)

            map('n', '<leader>hd', gitsigns.diffthis)

            map('n', '<leader>hD', function()
              gitsigns.diffthis('~')
            end)

            map('n', '<leader>hQ', function() gitsigns.setqflist('all') end)
            map('n', '<leader>hq', gitsigns.setqflist)

            -- Toggles
            map('n', '<leader>tb', gitsigns.toggle_current_line_blame)
            map('n', '<leader>tw', gitsigns.toggle_word_diff)

            -- Text object
            map({'o', 'x'}, 'ih', gitsigns.select_hunk)
          end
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
