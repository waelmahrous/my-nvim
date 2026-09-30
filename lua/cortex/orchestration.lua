local async = require "cortex.async"
local jobs = require "cortex.jobs"
local config = require "cortex.config"

local M = {}

function M.auto_attach()
    local dap = require "dap"
    local cfg = config.get()
    local name = cfg.dap.attach_config_name
    local configs = dap.configurations.c or {}
    for _, c in ipairs(configs) do
        if c.name == name then
            vim.notify("Auto-attaching: " .. c.name, vim.log.levels.INFO)
            dap.run(c)
            return
        end
    end
    vim.notify("Config '" .. name .. "' not found!", vim.log.levels.ERROR)
end

function M.build_flash_and_continue()
    local cfg = config.get()
    async.run_seq({
        jobs.do_build,
        jobs.do_flash,
        jobs.do_remote_reboot,
        async.delay(cfg.delays.attach_delay_ms, "Waiting before attach..."),
    }, function(ok)
        if ok then M.auto_attach() end
    end)
end

function M.restart_debug()
    local dap = require "dap"
    local cfg = config.get()
    if dap.session() then dap.terminate() end
    async.run_seq({
        jobs.do_remote_reboot,
        async.delay(cfg.delays.attach_delay_ms, "Waiting before attach..."),
    }, function() M.auto_attach() end)
end

function M.build_reboot_flash_reboot()
    local cfg = config.get()
    async.run_seq({
        jobs.do_build,
        jobs.do_remote_reboot,
        async.delay(cfg.delays.flash_pre_delay_ms, "Waiting before flash..."),
        jobs.do_flash,
        jobs.do_remote_reboot,
        async.delay(cfg.delays.attach_delay_ms, "Waiting before attach..."),
    }, function(ok)
        if ok then M.auto_attach() end
    end)
end

return M
