{ pkgs, ... }: {
  imports = [
    ./picker/config.nix
    ./lazygit/config.nix
    ./terminal/config.nix
    #./image/config.nix
  ];
  programs.neovim = {
    plugins = [{
      plugin = pkgs.vimPlugins.snacks-nvim.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          ./picker/git-log/commit-metadata-and-push-status.patch
          ./picker/git-log/commit-message.patch
          ./terminal/double-esc-normal.patch
          ./terminal/no-shell-exit-error.patch
        ];
      });
      type = "lua";
      config = /*lua*/ ''
        require("snacks").setup({
          ${import ./scroll/lua.nix}
          ${import ./picker/lua.nix}
          ${import ./image/lua.nix}
          ${import ./lazygit/lua.nix}
        })
        ${import ./picker/git-log/lua.nix}
      '';
    }];
  };
}
