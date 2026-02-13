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
                function() require("dap").run_to_cursor() end,
                desc = "DAP: Run to Cursor",
            },
            {
                "<leader>dT",
                function() require("dap").terminate() end,
                desc = "DAP: Terminate",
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

            local function build_flash_and_continue()
                do_build(function(build_ok)
                    if not build_ok then return end
                    do_flash(function(flash_ok)
                        if not flash_ok then return end
                        vim.schedule(function()
                            vim.notify("Starting DAP attach...", vim.log.levels.INFO)
                            -- This will prompt you to select a configuration if multiple exist.
                            orig_continue()
                        end)
                    end)
                end)
            end

            -- Override continue:
            --  - If no session: Build + Flash + start DAP (prompt config if needed)
            --  - If session exists: normal continue
            dap.continue = function(...)
                if dap.session() == nil then
                    build_flash_and_continue()
                else
                    orig_continue(...)
                end
            end

            -- Optional explicit command (same as pressing <leader>dc with no session)
            vim.api.nvim_create_user_command("DapBuildFlashContinue", build_flash_and_continue, {})

            -- Optional explicit flash-only command (for manual workflows)
            vim.api.nvim_create_user_command("FlashRW612", function() do_flash() end, {})
        end,
    },
}
