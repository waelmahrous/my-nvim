-- Debugging with Cortex-Debug in AstroNvim
-- File: lua/plugins/dap-cortex.lua
return {
    {
        "mfussenegger/nvim-dap",
        keys = {
            {
                "<leader>db",
                function() require("dap").toggle_breakpoint() end,
                desc = "DAP: Toggle Breakpoint",
            },
            {
                "<leader>dc",
                function() require("dap").continue() end,
                desc = "DAP: Continue",
            },
            {
                "<leader>dC",
                "<cmd>DapBuildRebootFlashReboot<cr>",
                desc = "DAP: Build → Reboot → Flash → Reboot",
            },
            {
                "<leader>dT",
                function() require("dap").terminate() end,
                desc = "DAP: Terminate",
            },
            {
                "<leader>dr",
                "<cmd>DapRestart<cr>",
                desc = "DAP: Restart (remote reboot + attach)",
            },
            {
                "<leader>dR",
                "<cmd>DapHardReset<cr>",
                desc = "DAP: Hard Reset (remote reset)",
            },
        },
    },

    {
        "rcarriga/nvim-dap-ui",
        dependencies = {
            "mfussenegger/nvim-dap",
            "nvim-neotest/nvim-nio",
        },
        opts = {},
        keys = {
            {
                "<leader>du",
                function() require("dapui").toggle {} end,
                desc = "DAP: Toggle UI",
            },
        },
    },

    {
        "theHamsta/nvim-dap-virtual-text",
        dependencies = { "mfussenegger/nvim-dap" },
        opts = {},
    },

    {
        "jay-babu/mason-nvim-dap.nvim",
        dependencies = {
            "williamboman/mason.nvim",
            "mfussenegger/nvim-dap",
        },
        opts = {
            handlers = {},
            ensure_installed = {
                "codelldb",
                "bash",
                "python",
                "cortex-debug",
            },
            automatic_installation = true,
        },
    },

    {
        "jedrzejboczar/nvim-dap-cortex-debug",
        dependencies = { "mfussenegger/nvim-dap", "rcarriga/nvim-dap-ui" },
        config = function()
            require("dap-cortex-debug").setup {
                dapui_rtt = true,
                node_path = "node",
            }

            local dap = require "dap"
            local cortex = require "dap-cortex-debug"

            local function load_rtt_ranges()
                local path = (vim and vim.fn and vim.fn.getcwd() or ".") .. "/rtt_ranges.lua"
                local ok, ranges = pcall(dofile, path)
                if ok and type(ranges) == "table" then
                    vim.notify("Found ranges.", vim.log.levels.INFO)
                    return ranges
                end
            end

            -- =========================
            -- DAP CONFIGS
            -- =========================
            dap.configurations.c = {
                -- Original attach config
                cortex.jlink_config {
                    name = "RW612 Attach (no flash)",
                    cwd = "${workspaceFolder}",
                    executable = "${workspaceFolder}/build/application.elf",
                    device = "RW612",
                    interface = "swd",
                    gdbPath = "/opt/arm-gcc/bin/arm-none-eabi-gdb",
                    runToEntryPoint = "main",
                    resetAfterLoad = false,
                    preLaunchCommands = {
                        "monitor halt",
                    },
                    postLaunchCommands = {
                        "continue",
                    },
                    rttConfig = {
                        enabled = true,
                        address = "auto",
                        searchRanges = function() return load_rtt_ranges() end,
                    },
                },
                -- New launch config (matches VSCode)
                cortex.jlink_config {
                    name = "RW612 Launch (VSCode style)",
                    request = "launch",
                    cwd = "${workspaceFolder}",
                    executable = "${workspaceFolder}/build/application.elf",
                    device = "Cortex-M33",
                    servertype = "jlink",
                    gdbPath = "/opt/arm-gcc/bin/arm-none-eabi-gdb",
                    runToEntryPoint = "main",
                    rttConfig = {
                        enabled = true,
                        address = "auto",
                        searchRanges = function() return load_rtt_ranges() end,
                    },
                },
            }
            dap.configurations.cpp = dap.configurations.c

            -- =========================
            -- DAP-UI: MANUAL ONLY
            -- =========================
            local dapui = require "dapui"
            dap.listeners.after.event_initialized["dapui_config"] = nil
            dap.listeners.before.event_terminated["dapui_config"] = function() dapui.close() end
            dap.listeners.before.event_exited["dapui_config"] = function() dapui.close() end

            -- =========================
            -- BUILD + FLASH + ATTACH
            -- =========================
            local building = false
            local flashing = false
            local orig_continue = dap.continue

            local function notify_lines(_, _, _) end

            -- Pulsing progress bar floating window for flash operations
            local flash_progress = {
                buf = nil,
                win = nil,
                timer = nil,
                phase = "Starting...",
                bar_width = 40,
                pulse_pos = 0,
                pulse_dir = 1,
                pulse_size = 6,
            }

            local function progress_render()
                local fp = flash_progress
                if not fp.buf or not vim.api.nvim_buf_is_valid(fp.buf) then return end
                if not fp.win or not vim.api.nvim_win_is_valid(fp.win) then return end

                local bar = {}
                for i = 1, fp.bar_width do
                    if i >= fp.pulse_pos and i < fp.pulse_pos + fp.pulse_size then
                        table.insert(bar, "█")
                    else
                        table.insert(bar, "░")
                    end
                end

                vim.api.nvim_buf_set_lines(fp.buf, 0, -1, false, {
                    "  " .. (fp.phase or ""),
                    "",
                    "  " .. table.concat(bar),
                })
            end

            local function progress_open(title)
                local fp = flash_progress
                local buf = vim.api.nvim_create_buf(false, true)
                vim.bo[buf].bufhidden = "wipe"
                local width = fp.bar_width + 10
                local height = 4
                local win = vim.api.nvim_open_win(buf, false, {
                    relative = "editor",
                    width = width,
                    height = height,
                    row = math.floor((vim.o.lines - height) / 2),
                    col = math.floor((vim.o.columns - width) / 2),
                    style = "minimal",
                    border = "rounded",
                    title = " " .. (title or "Flashing") .. " ",
                    title_pos = "center",
                })
                vim.api.nvim_set_option_value("winhl", "Normal:Normal,FloatBorder:FloatBorder", { win = win })
                fp.buf = buf
                fp.win = win
                fp.pulse_pos = 1
                fp.pulse_dir = 1
                fp.phase = "Starting..."

                -- Animate the pulse every 80ms
                fp.timer = vim.uv.new_timer()
                fp.timer:start(0, 80, vim.schedule_wrap(function()
                    fp.pulse_pos = fp.pulse_pos + fp.pulse_dir
                    if fp.pulse_pos + fp.pulse_size > fp.bar_width then
                        fp.pulse_dir = -1
                    elseif fp.pulse_pos <= 1 then
                        fp.pulse_dir = 1
                    end
                    progress_render()
                end))
            end

            local function progress_set_phase(phase)
                flash_progress.phase = phase
            end

            local function progress_close()
                local fp = flash_progress
                if fp.timer then
                    fp.timer:stop()
                    fp.timer:close()
                    fp.timer = nil
                end
                if fp.win and vim.api.nvim_win_is_valid(fp.win) then vim.api.nvim_win_close(fp.win, true) end
                fp.buf = nil
                fp.win = nil
            end

            local function do_flash(on_done)
                if flashing then
                    vim.notify("Flash already in progress", vim.log.levels.WARN)
                    return
                end
                flashing = true
                progress_open("Flashing RW612")

                local jlink_cmd = {
                    "JLinkExe",
                    "-device",
                    "RW612",
                    "-if",
                    "SWD",
                    "-speed",
                    "4000",
                    "-autoconnect",
                    "1",
                    "-CommandFile",
                    "flash_images.jlink",
                }

                vim.fn.jobstart(jlink_cmd, {
                    stdout_buffered = false,
                    stderr_buffered = false,
                    cwd = vim.fn.getcwd(),
                    on_stdout = function(_, data)
                        if not data then return end
                        for _, line in ipairs(data) do
                            if line and line ~= "" then
                                local fname = line:match("Downloading file %[(.-)%]")
                                if fname then
                                    local short = fname:match("[^/]+$") or fname
                                    vim.schedule(function() progress_set_phase("Flashing: " .. short) end)
                                end
                                if line:match("Skipped") then
                                    vim.schedule(function() progress_set_phase("Skipped (contents match)") end)
                                end
                                if line:match("Erasing") then
                                    vim.schedule(function() progress_set_phase("Erasing...") end)
                                end
                                if line:match("Programming") then
                                    vim.schedule(function() progress_set_phase("Programming...") end)
                                end
                                if line:match("Verifying") then
                                    vim.schedule(function() progress_set_phase("Verifying...") end)
                                end
                            end
                        end
                    end,
                    on_stderr = function(_, _) end,
                    on_exit = function(_, code)
                        flashing = false
                        vim.schedule(function()
                            if code == 0 then
                                progress_set_phase("Flash complete!")
                                vim.defer_fn(function()
                                    progress_close()
                                    vim.notify("Flash OK.", vim.log.levels.INFO)
                                    if on_done then on_done(true) end
                                end, 1000)
                            else
                                progress_close()
                                vim.notify("Flash failed. Exit code " .. code, vim.log.levels.ERROR)
                                if on_done then on_done(false) end
                            end
                        end)
                    end,
                })
            end

            -- Build progress bar (percentage-based from [N/Total] output)
            local build_progress = {
                buf = nil,
                win = nil,
                bar_width = 40,
            }

            local function build_progress_render(phase, pct)
                local bp = build_progress
                if not bp.buf or not vim.api.nvim_buf_is_valid(bp.buf) then return end
                if not bp.win or not vim.api.nvim_win_is_valid(bp.win) then return end

                pct = math.max(0, math.min(100, pct or 0))
                local filled = math.floor(bp.bar_width * pct / 100)
                local empty = bp.bar_width - filled
                local bar = string.rep("█", filled) .. string.rep("░", empty)
                local pct_str = string.format(" %3d%%", pct)

                vim.api.nvim_buf_set_lines(bp.buf, 0, -1, false, {
                    "  " .. (phase or ""),
                    "",
                    "  " .. bar .. pct_str,
                })
            end

            local function build_progress_open()
                local bp = build_progress
                local buf = vim.api.nvim_create_buf(false, true)
                vim.bo[buf].bufhidden = "wipe"
                local width = bp.bar_width + 16
                local height = 4
                local win = vim.api.nvim_open_win(buf, false, {
                    relative = "editor",
                    width = width,
                    height = height,
                    row = math.floor((vim.o.lines - height) / 2),
                    col = math.floor((vim.o.columns - width) / 2),
                    style = "minimal",
                    border = "rounded",
                    title = " Building ",
                    title_pos = "center",
                })
                vim.api.nvim_set_option_value("winhl", "Normal:Normal,FloatBorder:FloatBorder", { win = win })
                bp.buf = buf
                bp.win = win
                build_progress_render("Starting...", 0)
            end

            local function build_progress_close()
                local bp = build_progress
                if bp.win and vim.api.nvim_win_is_valid(bp.win) then vim.api.nvim_win_close(bp.win, true) end
                bp.buf = nil
                bp.win = nil
            end

            local function do_build(on_done)
                if building then
                    vim.notify("Build already in progress", vim.log.levels.WARN)
                    return
                end
                building = true
                build_progress_open()

                vim.fn.jobstart("west build application -b lifeline7_ep1 --config debug", {
                    stdout_buffered = false,
                    stderr_buffered = false,
                    pty = true,
                    cwd = vim.fn.getcwd(),
                    on_stdout = function(_, data)
                        if not data then return end
                        for _, chunk in ipairs(data) do
                            -- pty output uses \r\n or \r for line breaks
                            for line in chunk:gmatch("[^\r\n]+") do
                                local cur, total = line:match("%[(%d+)/(%d+)%]")
                                if cur and total then
                                    cur = tonumber(cur)
                                    total = tonumber(total)
                                    local pct = math.floor(cur / total * 100)
                                    local desc = line:match("%[%d+/%d+%]%s+(.-)$") or ""
                                    if #desc > 40 then desc = desc:sub(1, 37) .. "..." end
                                    vim.schedule(function()
                                        build_progress_render(string.format("[%d/%d] %s", cur, total, desc), pct)
                                    end)
                                end
                            end
                        end
                    end,
                    on_exit = function(_, code)
                        building = false
                        vim.schedule(function()
                            if code == 0 then
                                build_progress_render("Build complete!", 100)
                                vim.defer_fn(function()
                                    build_progress_close()
                                    vim.notify("Build OK.", vim.log.levels.INFO)
                                    if on_done then on_done(true) end
                                end, 1000)
                            else
                                build_progress_close()
                                vim.notify("Build failed. Exit code " .. code, vim.log.levels.ERROR)
                                if on_done then on_done(false) end
                            end
                        end)
                    end,
                })
            end

            local function do_remote_reset(on_done)
                vim.notify("Running remote flash_and_run.sh via SSH (reboot)...", vim.log.levels.INFO)
                vim.fn.jobstart({
                    "ssh",
                    "-p",
                    "2222",
                    "wam@10.135.53.205",
                    "flash_and_run.sh x reboot E20",
                }, {
                    stdout_buffered = true,
                    stderr_buffered = true,
                    on_stdout = function(_, data) notify_lines("[SSH] ", "None", data) end,
                    on_stderr = function(_, data) notify_lines("[SSH] ", "WarningMsg", data) end,
                    on_exit = function(_, code)
                        if code == 0 then
                            vim.schedule(function()
                                vim.notify("Remote reboot OK.", vim.log.levels.INFO)
                                if on_done then on_done(true) end
                            end)
                        else
                            vim.schedule(function()
                                vim.notify("Remote reboot failed. Exit code " .. code, vim.log.levels.ERROR)
                                if on_done then on_done(false) end
                            end)
                        end
                    end,
                })
            end

            local function do_remote_hard_reset(on_done)
                vim.notify("Running remote flash_and_run.sh via SSH (reset)...", vim.log.levels.INFO)
                vim.fn.jobstart({
                    "ssh",
                    "-p",
                    "2222",
                    "wam@10.135.53.205",
                    "flash_and_run.sh x reset E20",
                }, {
                    stdout_buffered = true,
                    stderr_buffered = true,
                    on_stdout = function(_, data) notify_lines("[SSH] ", "None", data) end,
                    on_stderr = function(_, data) notify_lines("[SSH] ", "WarningMsg", data) end,
                    on_exit = function(_, code)
                        if code == 0 then
                            vim.schedule(function()
                                vim.notify("Remote reset OK.", vim.log.levels.INFO)
                                if on_done then on_done(true) end
                            end)
                        else
                            vim.schedule(function()
                                vim.notify("Remote reset failed. Exit code " .. code, vim.log.levels.ERROR)
                                if on_done then on_done(false) end
                            end)
                        end
                    end,
                })
            end

            local function auto_attach()
                local configs = dap.configurations.c or {}
                for _, cfg in ipairs(configs) do
                    if cfg.name == "RW612 Attach (no flash)" then
                        vim.notify("Auto-attaching: RW612 Attach (no flash)", vim.log.levels.INFO)
                        dap.run(cfg)
                        return
                    end
                end
                vim.notify("Config 'RW612 Attach (no flash)' not found!", vim.log.levels.ERROR)
            end

            local function build_flash_and_continue()
                do_build(function(build_ok)
                    if not build_ok then return end
                    do_flash(function(flash_ok)
                        if not flash_ok then return end
                        do_remote_reset(function(reset_ok)
                            if not reset_ok then return end
                            vim.schedule(function()
                                vim.notify("Waiting 2s before attaching...", vim.log.levels.INFO)
                                vim.defer_fn(auto_attach, 2000)
                            end)
                        end)
                    end)
                end)
            end

            local function restart_debug()
                if dap.session() then dap.terminate() end
                do_remote_reset(function(reset_ok)
                    -- if not reset_ok then return end
                    vim.schedule(function()
                        vim.notify("Waiting 2s before attaching...", vim.log.levels.INFO)
                        vim.defer_fn(auto_attach, 2000)
                    end)
                end)
            end

            local function build_reboot_flash_reboot()
                do_build(function(build_ok)
                    if not build_ok then return end
                    do_remote_reset(function(reset_ok)
                        if not reset_ok then return end
                        vim.schedule(function()
                            vim.notify("Waiting 2s before flashing...", vim.log.levels.INFO)
                            vim.defer_fn(function()
                                do_flash(function(flash_ok)
                                    if not flash_ok then return end
                                    do_remote_reset(function(reset2_ok)
                                        if not reset2_ok then return end
                                        vim.schedule(function()
                                            vim.notify("Waiting 2s before attaching...", vim.log.levels.INFO)
                                            vim.defer_fn(auto_attach, 2000)
                                        end)
                                    end)
                                end)
                            end, 2000)
                        end)
                    end)
                end)
            end

            -- Override continue:
            --  - If no session: Build + Flash + remote reset + auto-attach
            --  - If session exists: normal continue
            dap.continue = function(...)
                if dap.session() == nil then
                    build_flash_and_continue()
                else
                    orig_continue(...)
                end
            end

            -- Explicit commands
            vim.api.nvim_create_user_command("DapBuildFlashContinue", build_flash_and_continue, {})
            vim.api.nvim_create_user_command("DapRestart", restart_debug, {})
            vim.api.nvim_create_user_command("FlashRW612", function() do_flash() end, {})
            vim.api.nvim_create_user_command("DapHardReset", function() do_remote_hard_reset() end, {})
            vim.api.nvim_create_user_command("DapBuildRebootFlashReboot", build_reboot_flash_reboot, {})
        end,
    },
}
