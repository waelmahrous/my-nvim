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

            local function notify_lines(prefix, hl, data)
                -- if not data then return end
                --
                -- local lines = {}
                -- for _, line in ipairs(data) do
                --     if line and line ~= "" then table.insert(lines, prefix .. line) end
                -- end
                -- if #lines == 0 then return end
                --
                -- vim.schedule(function() vim.api.nvim_echo({ { table.concat(lines, "\n"), hl } }, false, {}) end)
            end

            local function do_flash(on_done)
                if flashing then
                    vim.notify("Flash already in progress", vim.log.levels.WARN)
                    return
                end
                flashing = true
                vim.notify("Flashing via JLinkExe script...", vim.log.levels.INFO)

                -- Adjust these if needed:
                local jlink_cmd = {
                    "west",
                    "flash",
                    "-r",
                    "jlink",
                }

                vim.fn.jobstart(jlink_cmd, {
                    stdout_buffered = true,
                    stderr_buffered = true,
                    cwd = vim.fn.getcwd(),
                    on_stdout = function(_, data) notify_lines("[JLink] ", "None", data) end,
                    on_stderr = function(_, data) notify_lines("[JLink] ", "WarningMsg", data) end,
                    on_exit = function(_, code)
                        flashing = false
                        if code == 0 then
                            vim.schedule(function()
                                vim.notify("Flash OK.", vim.log.levels.INFO)
                                if on_done then on_done(true) end
                            end)
                        else
                            vim.schedule(function()
                                vim.notify("Flash failed. Exit code " .. code, vim.log.levels.ERROR)
                                if on_done then on_done(false) end
                            end)
                        end
                    end,
                })
            end

            local function do_build(on_done)
                if building then
                    vim.notify("Build already in progress", vim.log.levels.WARN)
                    return
                end
                building = true
                vim.notify("Building (west)...", vim.log.levels.INFO)

                vim.fn.jobstart({
                    "sh",
                    "-c",
                    "west build application -b lifeline7_ep1 --config debug",
                }, {
                    stdout_buffered = true,
                    stderr_buffered = true,
                    cwd = vim.fn.getcwd(),
                    on_stdout = function(_, data) notify_lines("[Build] ", "None", data) end,
                    on_stderr = function(_, data) notify_lines("[Build] ", "WarningMsg", data) end,
                    on_exit = function(_, code)
                        building = false
                        if code == 0 then
                            vim.schedule(function()
                                vim.notify("Build OK.", vim.log.levels.INFO)
                                if on_done then on_done(true) end
                            end)
                        else
                            vim.schedule(function()
                                vim.notify("Build failed. Exit code " .. code, vim.log.levels.ERROR)
                                if on_done then on_done(false) end
                            end)
                        end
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
