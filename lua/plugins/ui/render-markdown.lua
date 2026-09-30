-- In-buffer live Markdown rendering (headings, bold, bullets, code, links).
-- Renders while viewing AND editing; the raw text under the cursor line is
-- revealed as you move onto it. Used for tasks.md (opened from `taskplan pick`).
---@type LazySpec
return {
    "MeanderingProgrammer/render-markdown.nvim",
    dependencies = {
        "nvim-treesitter/nvim-treesitter",
        "nvim-tree/nvim-web-devicons",
    },
    ft = { "markdown" },
    ---@module "render-markdown"
    ---@type render.md.UserConfig
    opts = {
        -- render everywhere except the exact line the cursor sits on, so
        -- editing is unobtrusive but the rest of the buffer stays pretty.
        render_modes = { "n", "c", "t" },
        anti_conceal = { enabled = true },
        heading = { sign = false },
        code = { sign = false, width = "block", left_pad = 1, right_pad = 1 },
        -- these tree-sitter parsers aren't installed and aren't needed for notes
        html = { enabled = false },
        latex = { enabled = false },
    },
}
