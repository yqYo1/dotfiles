---@type LazySpec
return {
  "Bekaboo/dropbar.nvim",
  lazy = false,
  -- event = "VeryLazy",
  opts = {
    bar = {
      -- Neovim 0.13 no longer accepts BufModifiedSet.
      update_events = {
        buf = { "FileChangedShellPost", "TextChanged", "ModeChanged" },
      },
    },
  },
  config = function(_, opts)
    require("dropbar").setup(opts)
    local dropbar_api = require("dropbar.api")
    vim.keymap.set("n", "<Leader>;", dropbar_api.pick, { desc = "Pick symbols in winbar" })
    vim.keymap.set("n", "[;", dropbar_api.goto_context_start, { desc = "Go to start of current context" })
    vim.keymap.set("n", "];", dropbar_api.select_next_context, { desc = "Select next context" })
  end,
}
