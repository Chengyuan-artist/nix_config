/*lua*/ ''
  styles = {
    lazygit = {
      width = 0, -- full
      height = 0, -- full
    },
  },
  lazygit = {
    config = {
      gui = {
        commitGraphStyle = "detailed",
      },
      os = {
        -- Quit LazyGit and open the file in the current window instead of a new tab.
        edit = 'nvim --server "$NVIM" --remote-send "q" && nvim --server "$NVIM" --remote {{filename}}',
        editAtLine = 'nvim --server "$NVIM" --remote-send "q" && nvim --server "$NVIM" --remote {{filename}} && nvim --server "$NVIM" --remote-send ":{{line}}<CR>"',
      },
    },
  },
''
