-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
vim.keymap.set("n", "<C-k><C-o>", ":tcd ", { desc = "Abrir pasta (Open Folder)" })

-- Terminal integrado inferior, reutilizado por raiz de projeto.
vim.keymap.set({ "n", "t" }, "<leader>j", function()
  Snacks.terminal.toggle(nil, {
    cwd = LazyVim.root(),
    win = {
      position = "bottom",
      height = 0.35,
    },
  })
end, { desc = "Alternar terminal do projeto" })

-- Add any additional keymaps here
