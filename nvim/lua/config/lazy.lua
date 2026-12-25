require("core.plugin").init()
local lazy = require("lazy")

if vim.env.NVIM_COLORSCHEME == nil then vim.env.NVIM_COLORSCHEME = "catppuccin" end

-- load plugins
lazy.setup({
  spec = {
    { import = "plugin" },
    -- Home Manager provides these tools without writing into the config tree.
    { import = "cli", enabled = not require("core.utils").is_nix_managed_config() },
    -- { import = "lsp" },
  },
  defaults = { lazy = true },
  install = {
    missing = true,
    colorscheme = { vim.env.NVIM_COLORSCHEME },
  },
  checker = { enabled = false },
  concurrency = 64,
  performance = {
    cache = {
      enabled = true,
    },
    rtp = {
      disabled_plugins = {
        "gzip",
        "matchit",
        "matchparen",
        "netrwPlugin",
        "netrw",
        "tarPlugin",
        "tar",
        "tohtml",
        "tutor",
        "zipPlugin",
        "zip",
      },
    },
  },
  rocks = {
    enabled = false,
  },
})
