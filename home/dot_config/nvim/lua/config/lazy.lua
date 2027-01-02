-- Bootstrap lazy.nvim and LazyVim in the versions from lazy-lock.json. lazy.nvim alone is not enough:
-- it forgets the pinned versions of plugins it does not know yet, and LazyVim lists most of them.
local root = vim.fn.stdpath("data") .. "/lazy/"
local lazypath = root .. "lazy.nvim"
local lock = vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath("config") .. "/lazy-lock.json"), "\n"))
for name, owner in pairs({ ["lazy.nvim"] = "folke", LazyVim = "LazyVim" }) do
	local path = root .. name
	if not vim.uv.fs_stat(path) then
		local url = ("https://github.com/%s/%s.git"):format(owner, name)
		local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=" .. lock[name].branch, url, path })
		if vim.v.shell_error == 0 then
			out = vim.fn.system({ "git", "-C", path, "checkout", "--quiet", lock[name].commit })
		end
		if vim.v.shell_error ~= 0 then
			vim.fn.delete(path, "rf")
			error("Could not install " .. name .. ":\n" .. out)
		end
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
