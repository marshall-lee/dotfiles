dir_overrides = {}

-- true if the first element of an LSP cmd is resolvable: either a bare name
-- found on $PATH, or a path (possibly relative or ~-prefixed) to an
-- executable. Non-string values (e.g. dynamic cmd functions) are assumed ok.
local function cmd_resolvable(cmd)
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

          -- Resolve root_dir callback to fix E729 in healthcheck
          if type(new_config.root_dir) == "function" then
            local resolved_root = nil
            local done = false
            local pending_callbacks = {}

            -- Start resolution ONCE. pcall: some servers' root_dir callbacks
            -- shell out to external tools (e.g. gopls runs `go env`), which
            -- throws when the toolchain is missing - warn instead of breaking
            -- file opening.
            local ok, err = pcall(new_config.root_dir, ev.buf, function(root_dir)
              resolved_root = root_dir
              done = true
              -- Fire any pending callbacks
              for _, cb in ipairs(pending_callbacks) do
                cb(root_dir)
              end
              pending_callbacks = {}
            end)
            if not ok then
              vim.notify(server .. " workspace resolution failed: " .. tostring(err), vim.log.levels.WARN, { id = "lsp_root_resolve" })
              return
            end

            -- Optimistic wait (2 seconds)
            local resolved_quickly = vim.wait(2000, function() return done end, 100)

            if resolved_quickly then
              -- Fast resolution - use the string directly
              new_config.root_dir = resolved_root
            else
              -- Slow resolution - warn and wrap in lazy resolver
              vim.notify("⚠️ " .. server .. " workspace resolution is slow...", vim.log.levels.WARN, { id = "lsp_root_resolve" })
              
              -- Hijack root_dir to a wrapper that uses the SAME in-progress resolution
              new_config.root_dir = function(bufnr, on_dir)
                if done then
                  -- Already resolved
                  on_dir(resolved_root)
                else
                  -- Still resolving - queue callback (doesn't start a new resolution)
                  table.insert(pending_callbacks, on_dir)
                end
              end
            end
          elseif new_config.root_markers then
            new_config.root_dir = vim.fs.root(ev.buf, new_config.root_markers)
            new_config.root_markers = nil
          end
          vim.lsp.start(new_config, { bufnr = ev.buf })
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
