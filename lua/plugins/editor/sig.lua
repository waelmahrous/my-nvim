return {
    "ray-x/lsp_signature.nvim",
    event = "LspAttach",
    opts = {
        floating_window = true,
        hint_enable = false, -- disable inline hints if you only want the popup
        handler_opts = { border = "rounded" },
    },
}
