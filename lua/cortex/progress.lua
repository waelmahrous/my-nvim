local M = {}

-- Shared floating window factory
local function open_float(title, width, height)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    local win = vim.api.nvim_open_win(buf, false, {
        relative = "editor",
        width = width,
        height = height,
        row = math.floor((vim.o.lines - height) / 2),
        col = math.floor((vim.o.columns - width) / 2),
        style = "minimal",
        border = "rounded",
        title = " " .. title .. " ",
        title_pos = "center",
    })
    vim.api.nvim_set_option_value("winhl", "Normal:Normal,FloatBorder:FloatBorder", { win = win })
    return buf, win
end

-- =============================
-- PulsingBar (for flash operations)
-- =============================

function M.new_pulsing_bar()
    return {
        buf = nil,
        win = nil,
        timer = nil,
        phase = "Starting...",
        bar_width = 40,
        pulse_pos = 0,
        pulse_dir = 1,
        pulse_size = 6,
    }
end

function M.pulsing_render(pb)
    if not pb.buf or not vim.api.nvim_buf_is_valid(pb.buf) then return end
    if not pb.win or not vim.api.nvim_win_is_valid(pb.win) then return end

    local bar = {}
    for i = 1, pb.bar_width do
        if i >= pb.pulse_pos and i < pb.pulse_pos + pb.pulse_size then
            table.insert(bar, "█")
        else
            table.insert(bar, "░")
        end
    end

    vim.api.nvim_buf_set_lines(pb.buf, 0, -1, false, {
        "  " .. (pb.phase or ""),
        "",
        "  " .. table.concat(bar),
    })
end

function M.pulsing_open(pb, title)
    local width = pb.bar_width + 10
    local height = 4
    pb.buf, pb.win = open_float(title or "Flashing", width, height)
    pb.pulse_pos = 1
    pb.pulse_dir = 1
    pb.phase = "Starting..."

    pb.timer = vim.uv.new_timer()
    pb.timer:start(
        0,
        80,
        vim.schedule_wrap(function()
            pb.pulse_pos = pb.pulse_pos + pb.pulse_dir
            if pb.pulse_pos + pb.pulse_size > pb.bar_width then
                pb.pulse_dir = -1
            elseif pb.pulse_pos <= 1 then
                pb.pulse_dir = 1
            end
            M.pulsing_render(pb)
        end)
    )
end

function M.pulsing_set_phase(pb, phase) pb.phase = phase end

function M.pulsing_close(pb)
    if pb.timer then
        pb.timer:stop()
        pb.timer:close()
        pb.timer = nil
    end
    if pb.win and vim.api.nvim_win_is_valid(pb.win) then vim.api.nvim_win_close(pb.win, true) end
    pb.buf = nil
    pb.win = nil
end

-- =============================
-- PercentBar (for build operations)
-- =============================

function M.new_percent_bar()
    return {
        buf = nil,
        win = nil,
        bar_width = 40,
    }
end

function M.percent_render(pb, phase, pct)
    if not pb.buf or not vim.api.nvim_buf_is_valid(pb.buf) then return end
    if not pb.win or not vim.api.nvim_win_is_valid(pb.win) then return end

    pct = math.max(0, math.min(100, pct or 0))
    local filled = math.floor(pb.bar_width * pct / 100)
    local empty = pb.bar_width - filled
    local bar = string.rep("█", filled) .. string.rep("░", empty)
    local pct_str = string.format(" %3d%%", pct)

    vim.api.nvim_buf_set_lines(pb.buf, 0, -1, false, {
        "  " .. (phase or ""),
        "",
        "  " .. bar .. pct_str,
    })
end

function M.percent_open(pb)
    local width = pb.bar_width + 16
    local height = 4
    pb.buf, pb.win = open_float("Building", width, height)
    M.percent_render(pb, "Starting...", 0)
end

function M.percent_close(pb)
    if pb.win and vim.api.nvim_win_is_valid(pb.win) then vim.api.nvim_win_close(pb.win, true) end
    pb.buf = nil
    pb.win = nil
end

return M
