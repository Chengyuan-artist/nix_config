{ ... }: {
  programs.neovim.initLua = /*lua*/ ''
    do
      local function current_file_dir()
        if vim.b.snacks_terminal and vim.b.snacks_terminal.cwd then
          return vim.fs.normalize(vim.b.snacks_terminal.cwd)
        end
        if vim.bo.buftype ~= "" then
          return nil
        end
        local file = vim.api.nvim_buf_get_name(0)
        return file ~= "" and vim.fs.normalize(vim.fs.dirname(file)) or nil
      end

      local function project_root()
        local base = current_file_dir() or vim.fn.getcwd()
        return vim.fs.normalize(Snacks.git.get_root(base) or vim.fn.getcwd())
      end

      local function toggle_buf_dir()
        Snacks.terminal.toggle(nil, { cwd = current_file_dir() or vim.fs.normalize(vim.fn.getcwd()) })
      end

      local function toggle_project_root()
        Snacks.terminal.toggle(nil, { cwd = project_root() })
      end

      vim.keymap.set({ "n", "i", "t", "v" }, "<M-t>", toggle_buf_dir, { desc = "Terminal (buffer dir)" })
      vim.keymap.set({ "n", "i", "t", "v" }, "<M-T>", toggle_project_root, { desc = "Terminal (project root)" })
      vim.keymap.set("n", "<space>t", toggle_buf_dir, { desc = "Terminal (buffer dir)" })
      vim.keymap.set("n", "<space>T", toggle_project_root, { desc = "Terminal (project root)" })
    end
  '';
}
