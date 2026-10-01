return {
    -- Gitsigns
    {
        "lewis6991/gitsigns.nvim",
        opts = {
            signs = {
                add = { text = "▌" }, -- full block
                change = { text = "▌" }, -- dense shaded block
                delete = { text = "▌" }, -- low block (bottom line)
                topdelete = { text = "▀" }, -- high block (top line)
                changedelete = { text = "▌" }, -- medium shaded block
            },
        },
    },
}
