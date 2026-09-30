local progress = require "cortex.progress"
local config = require "cortex.config"

local M = {}

local building = false
local flashing = false

-- =============================
-- SSH / fw helper
-- =============================

--- Build the remote `fw` command string.
--- @param cmd string       fw subcommand (build, flash, reset, etc.)
--- @param opts? table      { target=string, args=string }
local function fw_cmd(cmd, opts, ssh_cfg)
    opts = opts or {}
    local cfg = ssh_cfg or config.get().ssh
    local parts = { "fw" }
    -- target: explicit override > config default
    local target = opts.target or (cfg.target ~= "" and cfg.target or nil)
    if target then table.insert(parts, target) end
    table.insert(parts, cmd)
    if opts.args and opts.args ~= "" then table.insert(parts, opts.args) end
    if cfg.emulator and cfg.emulator ~= "" then table.insert(parts, "--" .. cfg.emulator) end
    return table.concat(parts, " ")
end

--- Open a floating terminal running an SSH fw command.
--- Auto-closes on success after a short delay; stays open on failure.
--- @param cmd string       fw subcommand
--- @param opts? table      { target=string, args=string, on_done=function }
local function ssh_run(cmd, opts)
    opts = opts or {}
    local c = config.get()
    if not c or not c.ssh or c.ssh.host == "" or c.ssh.user == "" then
        vim.notify("[fw] SSH not configured. Check .cortex-debug.lua (ssh.host, ssh.user)", vim.log.levels.ERROR)
        return
    end
    local cfg = c.ssh
    local remote = fw_cmd(cmd, opts, cfg)

    local width = math.min(100, math.floor(vim.o.columns * 0.8))
    local height = math.min(25, math.floor(vim.o.lines * 0.6))
    local buf = vim.api.nvim_create_buf(false, true)
    local win = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        width = width,
        height = height,
        row = math.floor((vim.o.lines - height) / 2),
        col = math.floor((vim.o.columns - width) / 2),
        style = "minimal",
        border = "rounded",
        title = " fw " .. cmd .. " ",
        title_pos = "center",
    })
    vim.api.nvim_set_option_value("winhl", "Normal:Normal,FloatBorder:FloatBorder", { win = win })

    local ssh_cmd = "ssh -p " .. cfg.port .. " " .. cfg.user .. "@" .. cfg.host .. " " .. vim.fn.shellescape(remote)
    vim.fn.jobstart(ssh_cmd, {
        term = true,
        on_exit = function(_, code)
            vim.schedule(function()
                if code == 0 then
                    vim.defer_fn(function()
                        if win and vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
                        if opts.on_done then opts.on_done(true) end
                    end, config.get().delays.progress_linger_ms)
                else
                    -- Stay open on failure so user can read the error
                    vim.notify("[fw] " .. cmd .. " failed. Exit code " .. code, vim.log.levels.ERROR)
                    if opts.on_done then opts.on_done(false) end
                end
            end)
        end,
    })

    -- Start in terminal mode so output is visible immediately
    vim.cmd "startinsert"
    -- Allow closing with q in normal mode
    vim.keymap.set("n", "q", function()
        if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    end, { buffer = buf, nowait = true })
end

-- =============================
-- Build
-- =============================

function M.do_build(on_done)
    if building then
        vim.notify("Build already in progress", vim.log.levels.WARN)
        return
    end
    building = true
    local cfg = config.get()
    local bp = progress.new_percent_bar()
    progress.percent_open(bp)

    vim.fn.jobstart(cfg.build.command, {
        stdout_buffered = false,
        stderr_buffered = false,
        pty = true,
        cwd = vim.fn.getcwd(),
        on_stdout = function(_, data)
            if not data then return end
            for _, chunk in ipairs(data) do
                for line in chunk:gmatch "[^\r\n]+" do
                    local cur, total = line:match "%[(%d+)/(%d+)%]"
                    if cur and total then
                        cur = tonumber(cur)
                        total = tonumber(total)
                        local pct = math.floor(cur / total * 100)
                        local desc = line:match "%[%d+/%d+%]%s+(.-)$" or ""
                        if #desc > 40 then desc = desc:sub(1, 37) .. "..." end
                        vim.schedule(
                            function() progress.percent_render(bp, string.format("[%d/%d] %s", cur, total, desc), pct) end
                        )
                    end
                end
            end
        end,
        on_exit = function(_, code)
            building = false
            vim.schedule(function()
                if code == 0 then
                    progress.percent_render(bp, "Build complete!", 100)
                    vim.defer_fn(function()
                        progress.percent_close(bp)
                        vim.notify("Build OK.", vim.log.levels.INFO)
                        if on_done then on_done(true) end
                    end, cfg.delays.progress_linger_ms)
                else
                    progress.percent_close(bp)
                    vim.notify("Build failed. Exit code " .. code, vim.log.levels.ERROR)
                    if on_done then on_done(false) end
                end
            end)
        end,
    })
end

-- =============================
-- Flash
-- =============================

function M.do_flash(on_done)
    if flashing then
        vim.notify("Flash already in progress", vim.log.levels.WARN)
        return
    end
    flashing = true
    local cfg = config.get()
    local pb = progress.new_pulsing_bar()
    progress.pulsing_open(pb, "Flashing " .. cfg.jlink.device)

    local jlink_cmd = {
        "JLinkExe",
        "-device",
        cfg.jlink.device,
        "-if",
        cfg.jlink.interface,
        "-autoconnect",
        "1",
        "-CommandFile",
        cfg.jlink.command_file,
    }

    vim.fn.jobstart(jlink_cmd, {
        stdout_buffered = false,
        stderr_buffered = false,
        cwd = vim.fn.getcwd(),
        on_stdout = function(_, data)
            if not data then return end
            for _, line in ipairs(data) do
                if line and line ~= "" then
                    local fname = line:match "Downloading file %[(.-)%]"
                    if fname then
                        local short = fname:match "[^/]+$" or fname
                        vim.schedule(function() progress.pulsing_set_phase(pb, "Flashing: " .. short) end)
                    end
                    if line:match "Skipped" then
                        vim.schedule(function() progress.pulsing_set_phase(pb, "Skipped (contents match)") end)
                    end
                    if line:match "Erasing" then
                        vim.schedule(function() progress.pulsing_set_phase(pb, "Erasing...") end)
                    end
                    if line:match "Programming" then
                        vim.schedule(function() progress.pulsing_set_phase(pb, "Programming...") end)
                    end
                    if line:match "Verifying" then
                        vim.schedule(function() progress.pulsing_set_phase(pb, "Verifying...") end)
                    end
                end
            end
        end,
        on_exit = function(_, code)
            flashing = false
            vim.schedule(function()
                if code == 0 then
                    progress.pulsing_set_phase(pb, "Flash complete!")
                    vim.defer_fn(function()
                        progress.pulsing_close(pb)
                        vim.notify("Flash OK.", vim.log.levels.INFO)
                        if on_done then on_done(true) end
                    end, cfg.delays.progress_linger_ms)
                else
                    progress.pulsing_close(pb)
                    vim.notify("Flash failed. Exit code " .. code, vim.log.levels.ERROR)
                    if on_done then on_done(false) end
                end
            end)
        end,
    })
end

-- =============================
-- Remote fw operations
-- =============================

--- Headless SSH run for orchestration chains (no floating window).
local function ssh_run_quiet(cmd, on_done)
    local cfg = config.get().ssh
    local remote = fw_cmd(cmd)
    vim.notify("[fw] " .. remote, vim.log.levels.INFO)
    vim.fn.jobstart({
        "ssh",
        "-p",
        cfg.port,
        cfg.user .. "@" .. cfg.host,
        remote,
    }, {
        on_exit = function(_, code)
            vim.schedule(function()
                if code == 0 then
                    vim.notify("[fw] " .. cmd .. " OK.", vim.log.levels.INFO)
                    if on_done then on_done(true) end
                else
                    vim.notify("[fw] " .. cmd .. " failed. Exit code " .. code, vim.log.levels.ERROR)
                    if on_done then on_done(false) end
                end
            end)
        end,
    })
end

-- Used by orchestration (callback-compatible, headless)
function M.do_remote_reboot(on_done) ssh_run_quiet("reboot", on_done) end
function M.do_remote_reset(on_done) ssh_run_quiet("reset", on_done) end

-- Full fw command set
function M.fw_build(target) ssh_run("build", { target = target }) end
function M.fw_flash(target) ssh_run("flash", { target = target }) end
function M.fw_run(target) ssh_run("run", { target = target }) end
function M.fw_reset() ssh_run "reset" end
function M.fw_halt() ssh_run "halt" end
function M.fw_reboot() ssh_run "reboot" end
function M.fw_patch(target) ssh_run("patch", { target = target }) end
function M.fw_version() ssh_run "version" end
function M.fw_bump(part) ssh_run("bump", { args = part or "patch" }) end

return M
