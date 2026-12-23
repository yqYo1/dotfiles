local parser_list = {
  "bash",
  "c",
  "cpp",
  "css",
  "diff",
  "dockerfile",
  "git_config",
  "git_rebase",
  "gitattributes",
  "gitcommit",
  "gitignore",
  "html",
  "lua",
  "luadoc",
  "markdown",
  "markdown_inline",
  "nix",
  "powershell",
  "printf",
  "python",
  "query",
  "regex",
  "rust",
  "ssh_config",
  "toml",
  "vim",
  "vimdoc",
  "xml",
  "yaml",
}

---@type LazySpec
return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main",
  build = function()
    vim.cmd("TSUpdate")
    require("nvim-treesitter").install(parser_list)
  end,
  lazy = false,
  config = function()
    require("nvim-treesitter").setup({})

    vim.treesitter.language.register("bash", { "sh", "zsh" })
    vim.treesitter.language.register("git_config", { "gitconfig" })

    vim.api.nvim_create_autocmd("FileType", {
      group = vim.api.nvim_create_augroup("nvim-treesitter_star", {}),
      callback = function(args)
        local lang = vim.treesitter.language.get_lang(vim.bo[args.buf].filetype)
        if not lang or not vim.tbl_contains(parser_list, lang) then return end
        if not vim.treesitter.language.add(lang) then return end
        vim.treesitter.start(args.buf, lang)
        vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
      end,
    })
  end,
}
