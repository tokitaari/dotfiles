-- Bootstrap lazy.nvim. It then switches itself to the version in lazy-lock.json.
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
	local out = vim.fn.system({
		"git",
		"clone",
		"--filter=blob:none",
		"--branch=stable",
		"https://github.com/folke/lazy.nvim.git",
		lazypath,
	})
	if vim.v.shell_error ~= 0 then
		error("Could not clone lazy.nvim:\n" .. out)
	end
end
vim.opt.rtp:prepend(lazypath)

local function extra(name)
	return { import = "lazyvim.plugins.extras." .. name }
end

-- Written by chezmoi from the choice in install.sh
local ai = require("config.ai")

require("lazy").setup({
	spec = {
		{ "LazyVim/LazyVim", import = "lazyvim.plugins" },
		-- Lua is part of LazyVim. Bash, PowerShell and Bicep are in lua/plugins/languages.lua.
		extra("lang.ansible"),
		extra("lang.docker"),
		extra("lang.dotnet"),
		extra("lang.java"),
		extra("lang.json"),
		extra("lang.markdown"),
		extra("lang.python"),
		extra("lang.terraform"),
		extra("lang.typescript"),
		extra("lang.yaml"),
		ai.claude and extra("ai.claudecode") or {},
		ai.copilot and extra("ai.copilot") or {},
		{ import = "plugins" },
	},
	defaults = { version = false },
	install = { colorscheme = { "tokyonight", "habamax" } },
	-- Versions are pinned in lazy-lock.json. Update them with :Lazy update.
	checker = { enabled = false },
	change_detection = { notify = false },
	rocks = { enabled = false },
})
