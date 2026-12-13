-- Fundo transparente (deixa o terminal aparecer por tras)
vim.opt.termguicolors = true

-- Preserva o texto exatamente como foi escrito ao salvar.
-- A formatacao manual continua disponivel com :LazyFormat ou <leader>cf.
vim.g.autoformat = false

-- O LazyVim registra o grupo LazyFormat durante o evento VeryLazy. Remove o
-- gancho logo depois de sua criacao, preservando os comandos manuais que o
-- mesmo setup disponibiliza.
pcall(vim.api.nvim_del_augroup_by_name, "LazyFormat")
if not vim.g.lazyformat_save_hook_disabled then
  local original_format_setup = LazyVim.format.setup
  LazyVim.format.setup = function()
    original_format_setup()
    pcall(vim.api.nvim_del_augroup_by_name, "LazyFormat")
  end
  vim.g.lazyformat_save_hook_disabled = true
end

-- Torna as ferramentas gerenciadas pelo Mason visiveis desde o inicio do Neovim.
local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
if not vim.env.PATH:find(mason_bin, 1, true) then
  vim.env.PATH = mason_bin .. ":" .. vim.env.PATH
end

-- Provider Python isolado do Python do sistema e dos ambientes dos projetos.
vim.g.python3_host_prog = vim.fn.expand("~/.local/share/nvim/provider/bin/python")

-- Providers opcionais nao usados pela configuracao atual.
vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0

local transparent_groups = {
  -- editor base
  "Normal",
  "NormalNC",
  "EndOfBuffer",
  "SignColumn",
  "FoldColumn",
  "LineNr",
  "CursorLine",
  "CursorLineNr",
  "ColorColumn",
  "VertSplit",
  "WinSeparator",

  -- floating windows, menus and messages
  "MsgArea",
  "NormalFloat",
  "FloatBorder",
  "FloatTitle",
  "Pmenu",
  "PmenuSel",
  "PmenuSbar",
  "PmenuThumb",

  -- status/tab/win bars
  "StatusLine",
  "StatusLineNC",
  "TabLine",
  "TabLineFill",
  "TabLineSel",
  "WinBar",
  "WinBarNC",

  -- LazyVim/common plugin surfaces
  "NeoTreeNormal",
  "NeoTreeNormalNC",
  "NeoTreeEndOfBuffer",
  "NeoTreeFloatNormal",
  "NeoTreeFloatBorder",
  "TelescopeNormal",
  "TelescopeBorder",
  "TelescopePromptNormal",
  "TelescopePromptBorder",
  "TelescopePromptTitle",
  "TelescopePreviewNormal",
  "TelescopePreviewBorder",
  "TelescopeResultsNormal",
  "TelescopeResultsBorder",
  "WhichKey",
  "WhichKeyNormal",
  "WhichKeyBorder",
  "LazyNormal",
  "MasonNormal",
  "SnacksNormal",
  "SnacksNormalNC",
  "SnacksPicker",
  "SnacksPickerBorder",
  "SnacksPickerInput",
  "SnacksDashboardNormal",
}

local function clear_group_background(group)
  pcall(vim.cmd, ("highlight %s guibg=NONE ctermbg=NONE"):format(group))
end

local function apply_transparency()
  for _, group in ipairs(transparent_groups) do
    clear_group_background(group)
  end
end

apply_transparency()

-- Remove o destaque das "brackets" do Treesitter (C/C++)
vim.api.nvim_create_autocmd({ "ColorScheme", "UIEnter", "VimEnter" }, {
  desc = "Keep Neovim transparent after colorscheme changes",
  callback = function()
    vim.schedule(apply_transparency)

    local normal = vim.api.nvim_get_hl(0, { name = "Normal" })
    local fg = normal.fg or 0xffffff

    vim.api.nvim_set_hl(0, "@punctuation.bracket.cpp", { fg = fg })
    vim.api.nvim_set_hl(0, "@punctuation.bracket.c", { fg = fg })
  end,
})

vim.opt.swapfile = false

-- Faz o LazyVim reconhecer raiz de projeto por CMake também
vim.g.root_spec = {
  "lsp",
  { ".git", "CMakeLists.txt", "Makefile", "compile_commands.json" },
  "cwd",
}
