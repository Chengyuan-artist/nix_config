{pkgs, ...}:
{
  imports = [
    ./metals.nix
    # zig
    {programs.neovim={initLua="vim.lsp.enable('zls')\n";extraPackages=[pkgs.zls pkgs.zig];};}
    # nix
    {programs.neovim={initLua="vim.lsp.enable('nixd')\n";extraPackages=[pkgs.nixd];};}
    # python
    {programs.neovim={initLua="vim.lsp.enable('pyright')\n";extraPackages=[pkgs.pyright];};}
    # veryl
    {programs.neovim={initLua="vim.lsp.enable('veryl_ls')\n";};}
    # verilog / systemverilog
    {programs.neovim={initLua="vim.lsp.enable('verible')\n";extraPackages=[pkgs.verible];};}
    # emmylua
    {
      programs.neovim = {
        initLua = /*lua*/''
          vim.lsp.config('emmylua_ls', {
            cmd = { 'emmylua_ls', '--log-path', 'none' },
          })
          vim.lsp.enable('emmylua_ls')
        '';
        extraPackages = [ pkgs.emmylua-ls ];
      };
      home.packages = [ pkgs.emmylua-check ];
    }
    # typos
    {programs.neovim={initLua="vim.lsp.enable('typos_lsp')\n";extraPackages=[pkgs.typos-lsp];};}
    # language checker
    {programs.neovim={initLua="vim.lsp.enable('harper_ls')\n";extraPackages=[pkgs.harper];};}
  ];
  programs.neovim = {
    plugins = [
      {
        plugin = pkgs.vimPlugins.nvim-lspconfig;
        type = "lua";
        config = ''
          vim.lsp.log.set_level("OFF")

          -- See `:help vim.diagnostic.*` for documentation on any of the below functions
          vim.keymap.set('n', '<leader>d', vim.diagnostic.open_float)
          vim.keymap.set('n', '[d', function() vim.diagnostic.jump({ count=-1, float=true, severity = { min = vim.diagnostic.severity.WARN } }) end)
          vim.keymap.set('n', ']d', function() vim.diagnostic.jump({ count= 1, float=true, severity = { min = vim.diagnostic.severity.WARN } }) end)
          vim.keymap.set('n', '[D', function() vim.diagnostic.jump({ count=-1, float=true, severity = { min = vim.diagnostic.severity.INFO } }) end)
          vim.keymap.set('n', ']D', function() vim.diagnostic.jump({ count= 1, float=true, severity = { min = vim.diagnostic.severity.INFO } }) end)
          -- Snacks is initialized later; resolve its pickers when invoked.
          vim.keymap.set('n', '<space>d', function() Snacks.picker.diagnostics_buffer() end)
          vim.keymap.set('n', '<space>D', function() Snacks.picker.diagnostics() end)
          vim.diagnostic.config({
            float = {
              source = true,  -- Show the source (LSP server name)
            },
         })

          -- Use LspAttach autocommand to only map the following keys
          -- after the language server attaches to the current buffer
          vim.api.nvim_create_autocmd('LspAttach', {
            callback = function(args)
              local client = vim.lsp.get_client_by_id(args.data.client_id)
              if client and client.server_capabilities.inlayHintProvider then
                -- Enable inlay hints by default on attach
                vim.lsp.inlay_hint.enable(true, { bufnr = args.buf })
              end
              vim.keymap.set('n', 'K', vim.lsp.buf.hover)
              vim.keymap.set('n', '<space>rn', vim.lsp.buf.rename)

              -- make sure lsp/vim native indent(share/nvim/runtime/indent/python.vim)
              -- don't override my setting
              vim.opt.tabstop = 2
              vim.opt.shiftwidth = 2
            end,
          })

          vim.keymap.set('n', '<leader>th', function()
            local current = vim.lsp.inlay_hint.is_enabled()
            vim.lsp.inlay_hint.enable(not current)
          end, { desc = 'Toggle Inlay Hints' })

          vim.keymap.set('n', '<leader>f', function()
            vim.lsp.buf.format({ async = true })
          end, { desc = 'Code Format' })
        '';
      }
    ];
  };
}
