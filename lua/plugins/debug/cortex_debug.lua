-- Embedded C/C++ debugging: build -> JLink flash -> remote fw reboot -> Cortex-Debug attach.
-- Only active in projects with a .cortex-debug.lua in cwd (create one with :CortexDebugInit).
local function has_cortex_project() return vim.uv.fs_stat(vim.fn.getcwd() .. "/.cortex-debug.lua") ~= nil end

vim.api.nvim_create_user_command("CortexDebugInit", function() require("cortex.config").init_template() end, {})

return {
    {
        "jedrzejboczar/nvim-dap-cortex-debug",
        cond = has_cortex_project,
        dependencies = { "mfussenegger/nvim-dap", "rcarriga/nvim-dap-ui" },
        config = function()
            require("dap-cortex-debug").setup {
                dapui_rtt = true,
                node_path = "node",
            }

            local dap = require "dap"

            -- DAP-UI: manual toggle only, auto-close on terminate/exit
            local dapui = require "dapui"
            dap.listeners.after.event_initialized["dapui_config"] = nil
            dap.listeners.before.event_terminated["dapui_config"] = function() dapui.close() end
            dap.listeners.before.event_exited["dapui_config"] = function() dapui.close() end

            local cfg = require("cortex.config").load()
            if not cfg then return end

            local cortex = require "dap-cortex-debug"
            local orchestration = require "cortex.orchestration"
            local jobs = require "cortex.jobs"

            local function load_rtt_ranges()
                local path = vim.fn.getcwd() .. "/rtt_ranges.lua"
                local ok, ranges = pcall(dofile, path)
                if ok and type(ranges) == "table" then
                    vim.notify("Found RTT ranges.", vim.log.levels.INFO)
                    return ranges
                end
            end

            -- DAP configurations
            dap.configurations.c = {
                cortex.jlink_config {
                    name = cfg.dap.attach_config_name,
                    cwd = "${workspaceFolder}",
                    executable = cfg.dap.executable,
                    device = cfg.jlink.device,
                    interface = cfg.jlink.interface,
                    gdbPath = cfg.dap.gdb_path,
                    runToEntryPoint = "main",
                    resetAfterLoad = false,
                    preLaunchCommands = { "monitor halt" },
                    postLaunchCommands = { "continue" },
                    rttConfig = {
                        enabled = true,
                        address = "auto",
                        searchRanges = function() return load_rtt_ranges() end,
                    },
                },
                cortex.jlink_config {
                    name = cfg.jlink.device .. " Launch (VSCode style)",
                    request = "launch",
                    cwd = "${workspaceFolder}",
                    executable = cfg.dap.executable,
                    device = cfg.dap.cortex_device,
                    servertype = "jlink",
                    gdbPath = cfg.dap.gdb_path,
                    runToEntryPoint = "main",
                    rttConfig = {
                        enabled = true,
                        address = "auto",
                        searchRanges = function() return load_rtt_ranges() end,
                    },
                },
            }
            dap.configurations.cpp = dap.configurations.c

            -- Override continue: no session → full build+flash+attach flow
            local orig_continue = dap.continue
            dap.continue = function(...)
                if dap.session() == nil then
                    orchestration.build_flash_and_continue()
                else
                    orig_continue(...)
                end
            end

            -- These replace AstroNvim's <leader>dC/dr/dR defaults in cortex projects only
            local map = vim.keymap.set
            map("n", "<leader>da", orchestration.auto_attach, { desc = "DAP: Attach (no build/flash)" })
            map(
                "n",
                "<leader>dC",
                "<cmd>DapBuildRebootFlashReboot<cr>",
                { desc = "DAP: Build → Reboot → Flash → Reboot" }
            )
            map("n", "<leader>dr", "<cmd>DapRestart<cr>", { desc = "DAP: Restart (remote reboot + attach)" })
            map("n", "<leader>dR", "<cmd>FwReset<cr>", { desc = "DAP: Hard Reset (remote reset)" })

            -- DAP orchestration commands
            vim.api.nvim_create_user_command("DapBuildFlashContinue", orchestration.build_flash_and_continue, {})
            vim.api.nvim_create_user_command("DapRestart", orchestration.restart_debug, {})
            vim.api.nvim_create_user_command("DapBuildRebootFlashReboot", orchestration.build_reboot_flash_reboot, {})
            vim.api.nvim_create_user_command("FlashDevice", function() jobs.do_flash() end, {})

            -- Remote fw commands (over SSH)
            vim.api.nvim_create_user_command(
                "FwBuild",
                function(o) jobs.fw_build(o.args ~= "" and o.args or nil) end,
                { nargs = "?" }
            )
            vim.api.nvim_create_user_command(
                "FwFlash",
                function(o) jobs.fw_flash(o.args ~= "" and o.args or nil) end,
                { nargs = "?" }
            )
            vim.api.nvim_create_user_command(
                "FwRun",
                function(o) jobs.fw_run(o.args ~= "" and o.args or nil) end,
                { nargs = "?" }
            )
            vim.api.nvim_create_user_command(
                "FwPatch",
                function(o) jobs.fw_patch(o.args ~= "" and o.args or nil) end,
                { nargs = "?" }
            )
            vim.api.nvim_create_user_command("FwReset", function() jobs.fw_reset() end, {})
            vim.api.nvim_create_user_command("FwHalt", function() jobs.fw_halt() end, {})
            vim.api.nvim_create_user_command("FwReboot", function() jobs.fw_reboot() end, {})
            vim.api.nvim_create_user_command("FwVersion", function() jobs.fw_version() end, {})
            vim.api.nvim_create_user_command(
                "FwBump",
                function(o) jobs.fw_bump(o.args ~= "" and o.args or nil) end,
                { nargs = "?" }
            )
        end,
    },
}
