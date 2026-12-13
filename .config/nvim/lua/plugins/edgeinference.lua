local repo_root = "/home/gengo/Workspace/Herdian/EdgeInference"
local app_root = repo_root .. "/FarrowingMonitorEdgeProcessing"
local model_root = repo_root .. "/qualcomm_edgeai"
local host_venv = "/home/gengo/.local/share/edgeinference/venvs/host"
local host_python = host_venv .. "/bin/python"

local function normalize(path)
  return vim.fs.normalize(path or "")
end

local function is_under(path, root)
  path = normalize(path)
  root = normalize(root)
  return path == root or vim.startswith(path, root .. "/")
end

local function current_path()
  local name = vim.api.nvim_buf_get_name(0)
  return name ~= "" and name or vim.fn.getcwd()
end

local function host_env()
  return {
    VIRTUAL_ENV = host_venv,
    PATH = host_venv .. "/bin:" .. vim.env.PATH,
    PYTHONDONTWRITEBYTECODE = "1",
  }
end

local function run_host(args)
  Snacks.terminal(args, {
    cwd = app_root,
    env = host_env(),
    win = { position = "bottom", height = 0.35 },
  })
end

local function remote_root()
  return vim.env.RB5_PATH or "/opt/herdian/gengo/EdgeInference-remote"
end

local function local_debug_config()
  return {
    type = "python",
    request = "launch",
    name = "EdgeInference: arquivo Python atual",
    program = "${file}",
    cwd = app_root,
    pythonPath = host_python,
    console = "integratedTerminal",
    justMyCode = false,
  }
end

local function remote_debug_config()
  return {
    type = "python",
    request = "attach",
    name = "EdgeInference: anexar ao RB5 em localhost:5679",
    connect = { host = "127.0.0.1", port = 5679 },
    pathMappings = {
      {
        localRoot = repo_root,
        remoteRoot = remote_root(),
      },
    },
    justMyCode = false,
  }
end

local function configure_dap()
  local dap = require("dap")
  dap.configurations.python = dap.configurations.python or {}

  for _, config in ipairs({ local_debug_config(), remote_debug_config() }) do
    local duplicate = false
    for _, existing in ipairs(dap.configurations.python) do
      if existing.name == config.name then
        duplicate = true
        break
      end
    end
    if not duplicate then
      table.insert(dap.configurations.python, 1, config)
    end
  end
end

local function configure_buffer(buf)
  local path = vim.api.nvim_buf_get_name(buf)
  if not is_under(path, repo_root) then
    return
  end

  local opts = { buffer = buf, silent = true }
  vim.keymap.set("n", "<leader>ei", function()
    vim.cmd("EdgeInferenceInfo")
  end, vim.tbl_extend("force", opts, { desc = "EdgeInference: ambiente" }))

  vim.keymap.set("n", "<leader>et", function()
    run_host({ host_python, "-m", "pytest", "-p", "no:cacheprovider" })
  end, vim.tbl_extend("force", opts, { desc = "EdgeInference: testes host" }))

  vim.keymap.set("n", "<leader>ef", function()
    local file = vim.api.nvim_buf_get_name(0)
    run_host({ host_python, "-m", "pytest", "-p", "no:cacheprovider", file })
  end, vim.tbl_extend("force", opts, { desc = "EdgeInference: testar arquivo" }))

  vim.keymap.set("n", "<leader>eD", function()
    require("dap").run(remote_debug_config())
  end, vim.tbl_extend("force", opts, { desc = "EdgeInference: anexar RB5" }))

  if vim.bo[buf].filetype == "python" then
    vim.keymap.set("n", "<F5>", function()
      require("dap").continue()
    end, vim.tbl_extend("force", opts, { desc = "EdgeInference: iniciar/continuar debug" }))
  end
end

return {
  {
    "LazyVim/LazyVim",
    init = function()
      vim.api.nvim_create_user_command("EdgeInferenceInfo", function()
        local clients = {}
        for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
          clients[#clients + 1] = client.name .. " (" .. tostring(client.root_dir) .. ")"
        end

        vim.notify(
          table.concat({
            "Repo: " .. repo_root,
            "Python host: " .. host_python,
            "Ambiente host: " .. (vim.fn.executable(host_python) == 1 and "pronto" or "ausente"),
            "Area atual: " .. (is_under(current_path(), model_root) and "model-conversion" or "farrowing-monitor"),
            "LSPs: " .. (#clients > 0 and table.concat(clients, ", ") or "nenhum anexado"),
            "RB5_PATH: " .. (vim.env.RB5_PATH and "fornecido pela sessao" or "fallback local sem segredo"),
          }, "\n"),
          vim.log.levels.INFO,
          { title = "EdgeInference" }
        )
      end, { desc = "Mostra o ambiente externo do EdgeInference sem revelar segredos" })

      local group = vim.api.nvim_create_augroup("edgeinference_environment", { clear = true })
      vim.api.nvim_create_autocmd({ "BufEnter", "FileType" }, {
        group = group,
        pattern = "*",
        callback = function(event)
          configure_buffer(event.buf)
        end,
      })
    end,
  },

  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        pyright = {
          before_init = function(_, config)
            if is_under(config.root_dir, app_root) and vim.fn.executable(host_python) == 1 then
              config.settings = config.settings or {}
              config.settings.python = config.settings.python or {}
              config.settings.python.pythonPath = host_python
              config.settings.python.analysis = vim.tbl_deep_extend(
                "force",
                config.settings.python.analysis or {},
                {
                  autoSearchPaths = true,
                  diagnosticMode = "openFilesOnly",
                  typeCheckingMode = "off",
                  useLibraryCodeForTypes = true,
                  diagnosticSeverityOverrides = {
                    reportMissingImports = "none",
                    reportMissingModuleSource = "none",
                  },
                }
              )
            end
          end,
        },
        ruff = {
          before_init = function(_, config)
            if is_under(config.root_dir, repo_root) then
              config.init_options = config.init_options or {}
              config.init_options.settings = config.init_options.settings or {}
              config.init_options.settings.lint = vim.tbl_deep_extend(
                "force",
                config.init_options.settings.lint or {},
                { enable = false }
              )
            end
          end,
        },
      },
    },
  },

  {
    "mason-org/mason.nvim",
    opts = {
      ensure_installed = {
        "bash-language-server",
        "debugpy",
        "shellcheck",
        "yaml-language-server",
      },
    },
  },

  {
    "nvim-neotest/neotest",
    opts = {
      adapters = {
        ["neotest-python"] = {
          runner = "pytest",
          python = host_python,
          dap = { justMyCode = false },
        },
      },
    },
  },

  {
    "mfussenegger/nvim-dap",
    optional = true,
    init = function()
      LazyVim.on_load("nvim-dap", configure_dap)
    end,
  },
}
