-- Generic DAP setup, active in every workspace.
-- AstroNvim already maps <leader>db/dc/du etc.; project-specific flows live in cortex_debug.lua.
return {
    {
        "mfussenegger/nvim-dap",
        keys = {
            { "<leader>dT", function() require("dap").terminate() end, desc = "DAP: Terminate" },
        },
    },

    {
        "theHamsta/nvim-dap-virtual-text",
        dependencies = { "mfussenegger/nvim-dap" },
        opts = {},
    },

    {
        "jay-babu/mason-nvim-dap.nvim",
        opts = {
            ensure_installed = {
                "codelldb",
                "bash",
                "python",
                "cortex-debug",
            },
            automatic_installation = true,
        },
    },
}
