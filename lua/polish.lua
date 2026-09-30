vim.opt.expandtab = false
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4

-- Filetypes that should still use spaces
vim.api.nvim_create_autocmd("FileType", {
    pattern = { "lua", "python", "yaml", "markdown", "json" },
    callback = function()
        vim.opt_local.expandtab = true
        vim.opt_local.shiftwidth = 4
        vim.opt_local.softtabstop = 4
        vim.opt_local.tabstop = 4
    end,
})

-- Clipboard over SSH: OSC 52 copy-only. Only applies in SSH sessions without a display.
--
-- Neovim reaches the laptop's clipboard through OSC 52 escape sequences
-- (tmux -> ssh -> kitty). Sending (a copy) is silent, but a clipboard *read*
-- makes kitty prompt for permission -- and with clipboard=unnamedplus a normal
-- `p` issues that read. So copy via OSC 52 and paste from Neovim's own unnamed
-- register instead of reading the terminal:
--   * y / "+y  -> copies to the laptop clipboard (silent OSC 52 write)
--   * p        -> pastes your last Neovim yank, no prompt
--   * to paste the LAPTOP clipboard into Neovim, use kitty's Ctrl+Shift+V
-- Reading getreg('"') (not '+') avoids recursing back into this provider.
local over_ssh = vim.env.SSH_TTY or vim.env.SSH_CONNECTION
local has_display = vim.env.DISPLAY or vim.env.WAYLAND_DISPLAY
local ok, osc52 = pcall(require, "vim.ui.clipboard.osc52")
if over_ssh and not has_display and ok then
    local function paste_from_unnamed() return { vim.fn.split(vim.fn.getreg '"', "\n"), vim.fn.getregtype '"' } end
    vim.g.clipboard = {
        name = "osc52-copy-only",
        copy = { ["+"] = osc52.copy "+", ["*"] = osc52.copy "*" },
        paste = { ["+"] = paste_from_unnamed, ["*"] = paste_from_unnamed },
    }
end
