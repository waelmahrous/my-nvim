local M = {}

--- Run a sequence of async steps. Each step is function(done) that calls done(ok).
--- If any step passes false, the chain aborts.
function M.run_seq(steps, on_complete)
    local co = coroutine.create(function()
        for _, step in ipairs(steps) do
            local ok = coroutine.yield(step)
            if not ok then
                if on_complete then on_complete(false) end
                return
            end
        end
        if on_complete then on_complete(true) end
    end)

    local function resume(ok)
        local alive, next_step = coroutine.resume(co, ok)
        if alive and next_step then next_step(resume) end
    end

    resume(true)
end

--- Create a delay step for use in run_seq.
function M.delay(ms, message)
    return function(done)
        if message then vim.schedule(function() vim.notify(message, vim.log.levels.INFO) end) end
        vim.defer_fn(function() done(true) end, ms)
    end
end

return M
