{ ... }: {
  programs.neovim = {
    initLua = /*lua*/ ''
      vim.keymap.set('n', '<leader>l', function() Snacks.lazygit() end)
      vim.keymap.set('n', '<leader>L', function() Snacks.lazygit.log_file() end)
    '';
  };
}
