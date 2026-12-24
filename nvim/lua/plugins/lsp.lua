dir_overrides = {}

-- true if the first element of an LSP cmd is resolvable: either a bare name
-- found on $PATH, or a path (possibly relative or ~-prefixed) to an
-- executable. A cmd that is a function (like lspconfig's ruby_lsp) or whose
-- first element isn't a string can't be checked, and is assumed ok.
local function cmd_resolvable(cmd)
  if type(cmd) ~= "table" then
    return true
  end
  local name = cmd[1]
  if type(name) ~= "string" or name == "" then
    return true
  end
  local check = name
  if name:find("/") then
    check = vim.fn.fnamemodify(name, ":p")
  elseif name:sub(1, 1) == "~" then
    check = vim.fn.fnamemodify(name, ":~")
  end
  return vim.fn.executable(check) == 1
end

return {
  "neovim/nvim-lspconfig",
  dependencies = {
    "hrsh7th/cmp-nvim-lsp",
  },
  lazy = false,
  opts = function()        
    return {
      capabilities = require("cmp_nvim_lsp").default_capabilities(),
    }
  end,
  config = function(_spec, opts)
    vim.api.nvim_create_autocmd("LspAttach", { callback = function(args)
      local bufnr = args.buf
      local client = vim.lsp.get_client_by_id(args.data.client_id)
      if not client then return end

      local tb = require("telescope.builtin")

      vim.keymap.set("n", "gd", function() tb.lsp_definitions({ reuse_win = true }) end, { buffer = bufnr, desc = "Goto Definition" })

      if client.server_capabilities.referencesProvider then
        vim.keymap.set("n", "gr", function()
          vim.notify("Finding references...", vim.log.levels.INFO, { id = "lsp_refs" })
          vim.lsp.buf.references(nil, { loclist = true })
        end, { buffer = bufnr, desc = "References" })

        vim.keymap.set("n", "gR", function()
          vim.notify("Finding references...", vim.log.levels.INFO, { id = "lsp_refs" })
          tb.lsp_references()
        end, { buffer = bufnr, desc = "References (Telescope)" })
      end

      if client.server_capabilities.implementationProvider then
        vim.keymap.set("n", "gi", tb.lsp_implementations, { buffer = bufnr, desc = "Goto Implementation" })
      end

      if client.server_capabilities.typeDefinitionProvider then
        vim.keymap.set("n", "gt", tb.lsp_type_definitions, { buffer = bufnr, desc = "Type Definition" })
      end

      vim.keymap.set("n", "<leader>ss", tb.lsp_document_symbols, { buffer = bufnr, desc = "Document Symbols" })
      vim.keymap.set("n", "<leader>sS", tb.lsp_dynamic_workspace_symbols, { buffer = bufnr, desc = "Workspace Symbols" })
      vim.keymap.set("n", "<leader>sd", tb.diagnostics, { buffer = bufnr, desc = "Diagnostics" })

      vim.keymap.set("n", "K", vim.lsp.buf.hover, { buffer = bufnr, desc = "Hover" })
      vim.keymap.set("i", "<C-k>", vim.lsp.buf.signature_help, { buffer = bufnr, desc = "Signature Help" })

      vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, { buffer = bufnr, desc = "Rename" })
      vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, { buffer = bufnr, desc = "Code Action" })
      vim.keymap.set("n", "<leader>f", function()
        vim.notify("Formatting the code...", vim.log.levels.INFO, { id = "lsp_formatting" })
        vim.lsp.buf.format({ async = true })
      end, { buffer = bufnr, desc = "Format" })

      vim.keymap.set("n", "[d", vim.diagnostic.goto_prev, { buffer = bufnr, desc = "Prev Diagnostic" })
      vim.keymap.set("n", "]d", vim.diagnostic.goto_next, { buffer = bufnr, desc = "Next Diagnostic" })
      vim.keymap.set("n", "<leader>e", vim.diagnostic.open_float, { buffer = bufnr, desc = "Line Diagnostics" })
    end })
    for server, config in pairs(opts.servers) do
      config = vim.tbl_extend("force", {}, config)
      config.capabilities = vim.tbl_deep_extend(
        "force",
        {},
        opts.capabilities or {},
        config.capabilities or {}
      )
      local runtime_config = config.runtime_config
      config.runtime_config = nil
      vim.lsp.config(server, config)
      vim.api.nvim_create_autocmd("FileType", {
        pattern = vim.lsp.config[server].filetypes,
        callback = function(ev)
          local filename = vim.api.nvim_buf_get_name(ev.buf)
          local bufdir = vim.fs.normalize(vim.fs.dirname(filename))
          local bufdir_trailing_slash = bufdir .. "/"
          local new_config = vim.deepcopy(vim.lsp.config[server])

          local server_overrides = dir_overrides[server] or {}
          local overriden_dirs = vim.tbl_keys(server_overrides)
          table.sort(overriden_dirs)
          for _, dir in ipairs(overriden_dirs) do
            local override = server_overrides[dir]

            if next(override) ~= nil then
              local dir_trailing_slash = dir .. "/" 
              if bufdir_trailing_slash:sub(1, #dir_trailing_slash) == dir_trailing_slash then
                new_config = vim.tbl_extend("force", new_config, override)
              end
            end
          end
          if runtime_config then
            runtime_config(new_config)
          end

          -- Don't start a server whose (possibly exrc-overridden) command is
          -- not resolvable; warn instead.
          local cmd = new_config.cmd
          if cmd and not cmd_resolvable(cmd) then
            vim.notify("LSP binary not found: " .. tostring(cmd[1]), vim.log.levels.WARN, { id = "lsp_start" })
            return
          end

          -- A cmd that is a function (like lspconfig's ruby_lsp) starts the
          -- server itself and throws when it can't. Neovim would show that as
          -- a warning too long for one line, with a "Press ENTER" prompt, so
          -- warn here like above. Returning nil makes Neovim give up quietly.
          if type(cmd) == "function" then
            new_config.cmd = function(...)
              local ok, result = pcall(cmd, ...)
              if ok then
                return result
              end
              local err = tostring(result)
              local name = err:match('cmd: `{ "([^"]+)"')
              local msg
              if name then
                msg = "LSP binary not found: " .. name
              else
                msg = server .. " failed to start: " .. err:gsub("^.-:%d+: ", "")
              end
              vim.notify(msg, vim.log.levels.WARN, { id = "lsp_start" })
              return nil
            end
          end

          local function start_server(cfg)
            vim.lsp.start(cfg, { bufnr = ev.buf })
          end

          -- vim.lsp.start() expects a string root_dir (0.13 never calls a
          -- function one; it leaks into spawn's cwd and kills client
          -- creation). So consume the callback here and start from within
          -- it, whenever it fires: synchronously (gopls) or after an async
          -- job (rust_analyzer's `cargo metadata`). pcall: some root_dir
          -- impls shell out to external tools (gopls runs `go env`), which
          -- throws when the toolchain is missing - warn instead of breaking
          -- file opening.
          local start_later = false
          if type(new_config.root_dir) == "function" then
            start_later = true
            local ok, err = pcall(new_config.root_dir, ev.buf, function(root_dir)
              new_config.root_dir = root_dir
              vim.schedule(function()
                if vim.api.nvim_buf_is_valid(ev.buf) then
                  start_server(new_config)
                end
              end)
            end)
            if not ok then
              vim.notify(server .. " root dir resolution failed: " .. tostring(err), vim.log.levels.WARN, { id = "lsp_root_resolve" })
              return
            end
          elseif new_config.root_markers then
            new_config.root_dir = vim.fs.root(ev.buf, new_config.root_markers)
            new_config.root_markers = nil
          end
          if not start_later then
            start_server(new_config)
          end
        end,
      })
    end
  end,
  exrc_override = function(server, override_config)
    local info = debug.getinfo(2, "S")
    local source = info.source
    local filepath = source:sub(2) -- strip leading "@"
    local exrc_dir = vim.fs.dirname(vim.fs.normalize(filepath))
    dir_overrides[server] = dir_overrides[server] or {}
    dir_overrides[server][exrc_dir] = override_config
  end,
}
