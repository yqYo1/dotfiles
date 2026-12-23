local is_vscode = require("core.utils").is_vscode
local nix_managed = require("core.utils").is_nix_managed_config()

return {
  -- {
  --   import = "plugin.nvim-lspconfig.servers",
  -- },
  {
    "neovim/nvim-lspconfig",
    event = { "VeryLazy" },
    cond = not is_vscode(),
    dependencies = nix_managed and {} or { "python_tools", "node_tools" },
    init = function()
      require("core.plugin").on_attach(function(client, bufnr)
        local exclude_ft = { "oil" }
        local ft = vim.bo.filetype
        if vim.tbl_contains(exclude_ft, ft) then return end

        local on_attach = require("plugin.nvim-lspconfig.on_attach")
        on_attach(client, bufnr)

        vim.bo.omnifunc = "v:lua.vim.lsp.omnifunc"
      end)
    end,
    config = function()
      vim.lsp.config(
        "*",
        (function()
          local opts = {}
          opts.capabilities = vim.lsp.protocol.make_client_capabilities()
          opts.capabilities.textDocument.completion.completionItem.snippetSupport = true
          return opts
        end)()
      )
      if nix_managed then
        vim.lsp.config("gh_actions_ls", { cmd = { "actions-languageserver", "--stdio" } })
      end
      vim.lsp.enable({
        -- lua
        "lua_ls",

        -- python
        "ruff",
        "basedpyright",

        -- c
        "clangd",
        "arduino_language_server",

        -- nix
        "nixd",
        "nil_ls",

        -- misc
        "gh_actions_ls",
        "tombi",
        "yamlls",
        "jsonls",
        "html",
      })
    end,
  },
}
