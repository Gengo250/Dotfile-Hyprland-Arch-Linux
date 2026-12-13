return {
  {
    "erl-koenig/theme-hub.nvim",
    lazy = false,
    priority = 1000,
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-telescope/telescope.nvim",
      "nvim-telescope/telescope-ui-select.nvim",
    },
    config = function()
      require("theme-hub").setup({
        auto_install_on_select = true,
        apply_after_install = true,
        persistent = true,
      })

      local ok, telescope = pcall(require, "telescope")
      if ok then
        telescope.load_extension("ui-select")
      end
    end,
    keys = {
      { "<leader>th", "<cmd>ThemeHub<CR>", desc = "Abrir ThemeHub" },
    },
  },
}
