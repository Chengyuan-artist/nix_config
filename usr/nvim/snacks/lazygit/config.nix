{ ... }: {
  programs.neovim = {
    initLua = /*lua*/ ''
      vim.keymap.set('n', '<space>l', function() Snacks.lazygit() end)
      vim.keymap.set('n', '<space>L', function() Snacks.lazygit.log_file() end)
    '';
  };
}
