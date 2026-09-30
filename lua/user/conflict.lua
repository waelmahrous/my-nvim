-- Conflict archaeology: who wrote each side, and when.
--
-- <leader>gC runs `git log --follow -- <file>`, which walks only HEAD. During a
-- merge the incoming side is unreachable from HEAD, so every commit that caused
-- the conflict is missing from that list. Blaming the buffer is no better: the
-- conflicted lines belong to no commit, so they all read "Not Committed Yet".
--
-- These maps ask for HEAD...<incoming> instead. `git log --merge` would do the
-- same, but only for merges -- it errors with "--merge without MERGE_HEAD?" on a
-- cherry-pick or rebase conflict, which is most of what happens on this repo.

--- Absolute git dir for `path`, or nil outside a repo.
local function git_dir(path)
    local dir = (path ~= "" and vim.fs.dirname(path)) or vim.fn.getcwd()
    local out = vim.fn.systemlist { "git", "-C", dir, "rev-parse", "--absolute-git-dir" }
    if vim.v.shell_error ~= 0 or not out[1] then return nil end
    return out[1]
end

--- Ref holding the incoming ("theirs") side of an in-progress operation.
--- Merge sets MERGE_HEAD; cherry-pick, revert and rebase each set their own.
local function incoming_ref(path)
    local gd = git_dir(path)
    if not gd then return nil end
    for _, ref in ipairs { "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "REBASE_HEAD" } do
        if vim.fn.filereadable(gd .. "/" .. ref) == 1 then return ref end
    end
    return nil
end

--- Repo toplevel. Every git call below runs from here, because the paths that
--- `git diff --name-only` reports are relative to the root, not to the buffer.
local function repo_dir(path)
    local dir = (path ~= "" and vim.fs.dirname(path)) or vim.fn.getcwd()
    local out = vim.fn.systemlist { "git", "-C", dir, "rev-parse", "--show-toplevel" }
    if vim.v.shell_error ~= 0 or not out[1] then return dir end
    return out[1]
end

--- Paths currently in conflict (git status code UU and friends).
local function conflicted(path)
    local out = vim.fn.systemlist { "git", "-C", repo_dir(path), "diff", "--name-only", "--diff-filter=U" }
    if vim.v.shell_error ~= 0 then return {} end
    return out
end

local function no_op()
    vim.notify("No merge/cherry-pick/rebase/revert in progress", vim.log.levels.WARN, { title = "Conflict" })
end

-- Commits on either side that touched THIS file, in the existing picker.
--
-- Deliberately not `current_file = true`: that path makes Snacks append its own
-- `-- <file>` after our args and run a second rename-detection `git log` that
-- would swallow the revision range as a pathspec. Passing the range and path
-- ourselves keeps the command exactly what we intend. Also deliberately no
-- `--left-right`: its `<`/`>` line prefix is parsed as the commit hash by
-- Snacks' `^(%S+) (.*) %((.*)%) <(.*)>$`. Use <leader>gX for the side markers.
local function picker_file_log()
    local file = vim.api.nvim_buf_get_name(0)
    local ref = incoming_ref(file)
    if not ref then
        no_op()
        return require("snacks").picker.git_log { current_file = true, follow = true }
    end
    require("snacks").picker.git_log {
        cwd = repo_dir(file),
        cmd_args = { "HEAD..." .. ref, "--", file },
    }
end

-- Every conflict-causing commit, both sides marked, in the quickfix list.
-- `%m` renders < for ours/HEAD and > for theirs/<incoming>.
local function quickfix_conflict_log()
    local buf = vim.api.nvim_buf_get_name(0)
    local ref = incoming_ref(buf)
    if not ref then return no_op() end

    local files = conflicted(buf)
    if #files == 0 then
        vim.notify("No conflicted paths left", vim.log.levels.INFO, { title = "Conflict" })
        return
    end

    local dir, items = repo_dir(buf), {}
    for _, f in ipairs(files) do
        local cmd = { "git", "-C", dir, "log", "--left-right", "--format=%m %h  %an  %ad  %s", "--date=short" }
        vim.list_extend(cmd, { "HEAD..." .. ref, "--", f })
        local lines = vim.fn.systemlist(cmd)
        if vim.v.shell_error == 0 and #lines > 0 then
            items[#items + 1] = { filename = f, lnum = 1, text = "──── " .. f }
            for _, l in ipairs(lines) do
                items[#items + 1] = { filename = f, lnum = 1, text = l }
            end
        end
    end

    vim.fn.setqflist({}, " ", { title = "Conflict commits (< ours / > " .. ref .. ")", items = items })
    vim.cmd "copen"
end

-- Browse both sides' commits as diffs.
local function diffview_range()
    local file = vim.api.nvim_buf_get_name(0)
    local ref = incoming_ref(file)
    if not ref then return no_op() end
    vim.cmd(("DiffviewFileHistory --range=HEAD...%s %s"):format(ref, vim.fn.fnameescape(file)))
end

local map = vim.keymap.set
map("n", "<leader>gx", picker_file_log, { desc = "Conflict commits (this file)" })
map("n", "<leader>gX", quickfix_conflict_log, { desc = "Conflict commits (all, side-marked)" })
map("n", "<leader>gv", diffview_range, { desc = "Conflict history (Diffview)" })
map("n", "<leader>gV", "<Cmd>DiffviewOpen<CR>", { desc = "Diffview / 3-way merge tool" })
