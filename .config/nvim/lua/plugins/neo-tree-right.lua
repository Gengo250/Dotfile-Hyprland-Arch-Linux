return {
  {
    "nvim-mini/mini.icons",
    opts = {
      directory = {
        scripts = { glyph = "󰌃", hl = "MiniIconsGreen" },
        assets = { glyph = "󰂏", hl = "MiniIconsPurple" },
        config = { glyph = "", hl = "MiniIconsGrey" },
        public = { glyph = "󰜟", hl = "MiniIconsBlue" },
        build = { glyph = "󰃗", hl = "MiniIconsOrange" },
        dist = { glyph = "󰃗", hl = "MiniIconsOrange" },
      },
    },
  },
  {
    "nvim-neo-tree/neo-tree.nvim",
    opts = function(_, opts)
      opts = opts or {}
      opts.window = opts.window or {}

      -- 👇 Neo-tree na DIREITA
      opts.window.position = "right"

      -- opcional: largura
      opts.window.width = opts.window.width or 35

      -- Usa os icones de diretorio do mini.icons (docs, tests, src, .github etc.)
      -- sem substituir o provider padrao usado para arquivos.
      opts.default_component_configs = opts.default_component_configs or {}
      opts.default_component_configs.icon = opts.default_component_configs.icon or {}

      local icon_config = opts.default_component_configs.icon

      icon_config.provider = function(icon, node)
        if node.type == "directory" then
          local ok, mini_icons = pcall(require, "mini.icons")
          if ok then
            local glyph, highlight = mini_icons.get("directory", node.path or node.name)
            icon.text = glyph or icon.text
            icon.highlight = highlight or icon.highlight
          end
          return
        end

        if node.type == "file" or node.type == "terminal" then
          local ok, devicons = pcall(require, "nvim-web-devicons")
          if ok then
            local name = node.type == "terminal" and "terminal" or node.name
            local glyph, highlight = devicons.get_icon(name)
            icon.text = glyph or icon.text
            icon.highlight = highlight or icon.highlight
          end
        end
      end

      return opts
    end,
  },
}
