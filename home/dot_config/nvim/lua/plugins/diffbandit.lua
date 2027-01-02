-- Without "build", so the optional prebuilt binary is not downloaded
return {
	{
		"CoreyKaylor/diffbandit.nvim",
		cmd = { "DiffBandit", "DiffBanditLaunch" },
		keys = {
			{ "<leader>gv", "<cmd>DiffBandit git<cr>", desc = "DiffBandit (all changes)" },
		},
		opts = {},
	},
}
