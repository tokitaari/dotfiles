-- Optional AI plugins. lua/config/lazy.lua imports the LazyVim extra of each chosen one.
local ai = require("config.ai")

-- Copilot never gets these files, even when it is on
local private_names = { "^%.env", "%.env$", "%.tfvars", "%.tfstate", "%.pem$", "%.key$", "^%.npmrc$", "^%.netrc$" }
local private_paths = { "~/.ssh/", "~/.azure/", "~/.config/sops/", "~/.config/secrets/", "~/.config/shell/local.sh" }

local function is_private(path)
	-- A link can have a harmless name
	for _, file in ipairs({ path, vim.uv.fs_realpath(path) }) do
		for _, pattern in ipairs(private_names) do
			if vim.fs.basename(file):find(pattern) then
				return true
			end
		end
		for _, prefix in ipairs(private_paths) do
			if vim.startswith(file, vim.fs.normalize(prefix)) then
				return true
			end
		end
	end
	return false
end

local function toggle_copilot()
	local on
	if not package.loaded["copilot"] then
		require("lazy").load({ plugins = { "copilot.lua" } })
		on = true
	else
		on = require("copilot.client").is_disabled()
		require("copilot.command")[on and "enable" or "disable"]()
	end
	vim.notify(on and "Copilot is on and sends code while you type" or "Copilot is off")
end

-- A plugin that is not chosen stays in the list, or lazy.nvim removes it from lazy-lock.json
if not ai.copilot then
	return {
		{ "coder/claudecode.nvim", enabled = ai.claude },
		{ "zbirenbaum/copilot.lua", enabled = false },
	}
end

return {
	{ "coder/claudecode.nvim", enabled = ai.claude },
	{
		"zbirenbaum/copilot.lua",
		-- Off at every start: LazyVim would load it with the first file, and sign in after the installation
		event = function()
			return {}
		end,
		build = false,
		opts = {
			server_opts_overrides = { settings = { telemetry = { telemetryLevel = "off" } } },
			should_attach = function(buffer, path)
				return vim.bo[buffer].buflisted and vim.bo[buffer].buftype == "" and not is_private(path)
			end,
		},
	},
	{
		"folke/snacks.nvim",
		keys = {
			{ "<leader>a", "", desc = "+ai", mode = { "n", "v" } },
			{ "<leader>ap", toggle_copilot, desc = "Copilot on/off" },
		},
	},
}
