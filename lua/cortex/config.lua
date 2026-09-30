local M = {}

local defaults = {
    delays = {
        attach_delay_ms = 2000,
        flash_pre_delay_ms = 2000,
        progress_linger_ms = 1000,
    },
    dap = {
        attach_config_name = "Attach (no flash)",
    },
}

local template = [[
-- .cortex-debug.lua — project-specific debug configuration
-- Add this file to .gitignore (it contains credentials)
return {
  ssh = {
    host = "",
    port = "2222",
    user = "",
    target = "",    -- fw target: r3, r4, r5 (empty = fw default)
    emulator = "",  -- e2l, e2, or e20
  },
  jlink = {
    device = "",
    interface = "swd",
    command_file = "flash_images.jlink",
  },
  dap = {
    gdb_path = "/opt/arm-gcc/bin/arm-none-eabi-gdb",
    executable = "${workspaceFolder}/build/application.elf",
    cortex_device = "Cortex-M33",
  },
  build = {
    command = "",
  },
}
]]

local function deep_merge(base, override)
    local result = {}
    for k, v in pairs(base) do
        if type(v) == "table" and type(override[k]) == "table" then
            result[k] = deep_merge(v, override[k])
        else
            result[k] = override[k] ~= nil and override[k] or v
        end
    end
    for k, v in pairs(override) do
        if result[k] == nil then result[k] = v end
    end
    return result
end

function M.load()
    local path = vim.fn.getcwd() .. "/.cortex-debug.lua"
    local ok, project = pcall(dofile, path)
    if not ok or type(project) ~= "table" then return nil end
    return deep_merge(defaults, project)
end

-- Always reload: cwd may have changed between projects
function M.get() return M.load() end

function M.init_template()
    local path = vim.fn.getcwd() .. "/.cortex-debug.lua"
    if vim.fn.filereadable(path) == 1 then
        vim.notify(".cortex-debug.lua already exists in " .. vim.fn.getcwd(), vim.log.levels.WARN)
        return
    end
    local f = io.open(path, "w")
    if not f then
        vim.notify("Failed to create " .. path, vim.log.levels.ERROR)
        return
    end
    f:write(template)
    f:close()
    vim.notify("Created " .. path, vim.log.levels.INFO)
end

return M
