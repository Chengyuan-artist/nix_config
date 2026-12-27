When a project requires `nix-shell`, first check whether a cached environment is already available via local `zsh-direnv`; if so, use it directly instead of starting a new `nix-shell`.
