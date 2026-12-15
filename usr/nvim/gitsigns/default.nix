{ pkgs, ... }:
let
  # TODO: npins tracks gitsigns.nvim main only for the unified diff view
  # (`:Gitsigns diffthis unified=true`) and `:Gitsigns diff --commit --unified`,
  # which nixpkgs 2.1.0-1 does not ship yet. Switch back to
  # pkgs.vimPlugins.gitsigns-nvim once nixpkgs includes them.
  gitsignsSrc = (import ../../../npins { input = ./sources.json; }).gitsigns;
  gitsignsPlugin = pkgs.vimUtils.buildVimPlugin {
    name = "gitsigns.nvim";
    src = gitsignsSrc;
    patches = [ ./unified/main.patch ];
    doCheck = false;
  };
in
{
  programs.neovim.plugins = [
    {
      plugin = gitsignsPlugin;
      type = "lua";
      config = /*lua*/ ''
        require('gitsigns').setup({
          current_line_blame = true,
          current_line_blame_opts = {
            delay = 300,
          },
          diffthis = {
            unified = true,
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

            map('n', '<leader>hd', function()
              gitsigns.diffthis(nil, { unified = true })
            end)

            map('n', '<leader>hD', function()
              gitsigns.diffthis(nil, { unified = false })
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

        -- Gitsigns derives inline word-diff groups from TermCursor (reverse video in
        -- tokyonight-night). Link them to DiffText to match split diff mode, and reapply
        -- on ColorScheme since gitsigns re-derives defaults there.
        local function use_diff_text_inline()
          for _, hl_name in ipairs({
            'GitSignsAddInline',
            'GitSignsChangeInline',
            'GitSignsDeleteInline',
            'GitSignsDeleteVirtLnInLine',
          }) do
            vim.api.nvim_set_hl(0, hl_name, { link = 'DiffText' })
          end
        end
        use_diff_text_inline()
        vim.api.nvim_create_autocmd('ColorScheme', { callback = use_diff_text_inline })
      '';
    }
  ];
}
