-- Run from the repo root: nvim --headless -u NONE -i NONE -n -l nvim/tests/retab.lua
vim.opt.runtimepath:prepend(vim.fn.fnamemodify(arg[0], ":p:h:h"))
package.loaded["lazy.core.util"] = { info = function() end, warn = function() end }
local attach, fmt = require("plugin.nvim-lspconfig.on_attach"), require("plugin.nvim-lspconfig.on_attach.format")
local prov = { name = "fake-provider", server_capabilities = { documentFormattingProvider = true } }
local nocap = { name = "fake-nocap", server_capabilities = {} }
local counts = {}

-- Count calls, not clients, so a duplicated save hook fails the test.
vim.lsp.buf.format = function(opts)
  assert(opts.bufnr == vim.api.nvim_get_current_buf() and opts.timeout_ms == 5000)
  assert(opts.filter(prov) and not opts.filter(nocap))
  counts[opts.bufnr] = (counts[opts.bufnr] or 0) + 1
end

local function buffer(client, times)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, vim.fn.tempname())
  vim.api.nvim_set_current_buf(buf)
  vim.bo.expandtab, vim.bo.tabstop = true, 4
  for _ = 1, times do
    attach(client, buf)
  end
  return buf
end

local L, E = 's = "a\tb"', 's = "a  b"'
local function set(buf)
  vim.api.nvim_buf_call(buf, function()
    vim.api.nvim_set_current_line(L)
  end)
end
local function line(buf)
  return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
end
local function disk(buf)
  return vim.fn.readfile(vim.api.nvim_buf_get_name(buf))[1]
end
local function eq(got, want, msg)
  assert(got == want, msg .. ": expected " .. vim.inspect(want) .. ", got " .. vim.inspect(got))
end
local function reset()
  counts = {}
end
local function autocmds(buf)
  return #vim.api.nvim_get_autocmds({ event = "BufWritePre", buffer = buf })
end
local function write(buf, want, calls, msg)
  set(buf)
  vim.api.nvim_set_current_buf(buf)
  reset()
  vim.cmd("silent write")
  eq(counts[buf] or 0, calls, msg .. " format calls")
  eq(line(buf), want, msg .. " line")
  eq(disk(buf), want, msg .. " disk")
end
local function run(buf, cmd, want, calls, msg)
  set(buf)
  vim.api.nvim_set_current_buf(buf)
  reset()
  vim.cmd(cmd)
  eq(counts[buf] or 0, calls, msg .. " format calls")
  eq(line(buf), want, msg .. " line")
end

local a, b = buffer(prov, 2), buffer(prov, 2)
local function wall(want, ca, cb, msg) -- :wall with active a, inactive b
  set(a)
  set(b)
  vim.api.nvim_set_current_buf(a)
  reset()
  vim.cmd("wall")
  eq(counts[a] or 0, ca, msg .. " a format calls")
  eq(counts[b] or 0, cb, msg .. " b format calls")
  eq(disk(a), want, msg .. " a disk")
  eq(disk(b), want, msg .. " b disk")
end

eq(fmt.retab, true, "default retab")
eq(fmt.autoformat, true, "default autoformat")
for _, buf in ipairs({ a, b }) do
  eq(autocmds(buf), 1, "double-attach BufWritePre autocmds")
end

write(a, E, 1, "default write")
wall(E, 1, 1, "wall default")

vim.cmd.RetabDisable()
wall(L, 1, 1, "wall retab-off") -- global, incl. pre-existing inactive b
run(b, "Format", L, 1, "manual Format retab-off")
run(b, "retab", E, 0, "builtin retab unaffected")
eq(disk(b), L, "builtin retab disk untouched")

local c = buffer(prov, 1) -- attached after RetabDisable
write(c, L, 1, "new buffer retab-off")
vim.api.nvim_buf_delete(c, { force = true })

vim.cmd.FormatDisable()
write(a, L, 0, "format-off write")
run(a, "Format", L, 1, "format-off manual Format retab-off")
vim.cmd.RetabEnable()
run(a, "Format", E, 1, "format-off manual Format retab-on")
eq(disk(a), L, "manual Format does not write disk")
wall(L, 0, 0, "wall format-off retab-on")

vim.cmd.FormatEnable()
wall(E, 1, 1, "wall restored")
vim.cmd.RetabToggle()
wall(L, 1, 1, "wall toggle-off")
vim.cmd.RetabToggle()
wall(E, 1, 1, "wall toggle-on")

vim.b[b].autoformat = false -- per-buffer guard blocks format+retab for b only
write(b, L, 0, "vim.b gate write")
run(b, "Format", L, 0, "vim.b gate manual Format")
write(a, E, 1, "vim.b gate other buffer")
vim.b[b].autoformat = nil
write(b, E, 1, "vim.b gate cleared")

vim.cmd.FormatToggle()
write(a, L, 0, "FormatToggle off")
vim.cmd.FormatToggle()
write(a, E, 1, "FormatToggle on")

local d = buffer(nocap, 1)
eq(autocmds(d), 0, "non-provider BufWritePre autocmds")
write(d, L, 0, "non-provider write")

print("retab.lua: all checks passed")
