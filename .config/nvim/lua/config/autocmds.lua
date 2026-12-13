-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)

local scheme_file = vim.fn.stdpath("state") .. "/colorscheme.txt"

-- Salva sempre que você troca de tema
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    local f = io.open(scheme_file, "w")
    if f then
      f:write(vim.g.colors_name or "")
      f:close()
    end
  end,
})

-- Restaura quando abrir o nvim
vim.api.nvim_create_autocmd("VimEnter", {
  callback = function()
    local f = io.open(scheme_file, "r")
    if not f then
      return
    end
    local name = f:read("*l")
    f:close()

    if name and name ~= "" then
      pcall(vim.cmd.colorscheme, name)
    end
  end,
})

-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")
