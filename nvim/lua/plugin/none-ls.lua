local is_vscode = require("core.utils").is_vscode

---@type LazySpec
return {
  "nvimtools/none-ls.nvim",
  event = { "VeryLazy" },
  cond = not is_vscode(),
  config = function()
    local null_ls = require("null-ls")
    null_ls.setup({
      diagnostics_format = "#{m} (#{s}: #{c})",
      sources = {
        null_ls.builtins.formatting.stylua,
      },
    })
  end,
}
