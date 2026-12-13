return {
  {
    "ahmedkhalf/project.nvim",
    event = "VeryLazy",
    opts = {
      detection_methods = { "pattern" },
      patterns = {
        ".git",
        "CMakeLists.txt",
        "Makefile",
        "package.json",
        "compile_commands.json",
      },
      silent_chdir = true,
      scope_chdir = "tab",
    },
    config = function(_, opts)
      require("project_nvim").setup(opts)
    end,
  },
}
