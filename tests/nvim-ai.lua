-- Run by test-nvim.sh with both AI tools chosen: Copilot stays off until the key is pressed.
-- Nothing is sent: there is no account here.
local failed = false
local function check(ok, message)
	if not ok then
		failed = true
		io.stderr:write("FAIL: " .. message .. "\n")
	end
end

-- Headless Neovim does not draw, so LazyVim's VeryLazy event needs a push
vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
vim.fn.writefile({ "x = 1" }, "a.py")
vim.cmd.edit("a.py")
vim.api.nvim_exec_autocmds("InsertEnter", {})
vim.wait(1000)
local plugins = require("lazy.core.config").plugins
check(plugins["claudecode.nvim"] and plugins["claudecode.nvim"]._.installed, "claudecode.nvim is not installed")
check(plugins["copilot.lua"] and plugins["copilot.lua"]._.installed, "copilot.lua is not installed")
check(not package.loaded["copilot"], "Copilot is on without the key")
check(vim.fn.maparg("<leader>ac", "n", false, true).desc == "Toggle Claude", "no key for Claude Code")

local options = LazyVim.opts("copilot.lua")
check(options.server_opts_overrides.settings.telemetry.telemetryLevel == "off", "Copilot telemetry is on")
vim.fn.writefile({ "SECRET=1" }, ".env.local")
vim.uv.fs_symlink(".env.local", "harmless.sh")
-- .ssh exists, .azure is a link to another place, and .config/sops is missing
vim.fn.mkdir(vim.env.HOME .. "/.ssh", "p")
vim.fn.mkdir(vim.env.HOME .. "/elsewhere", "p")
vim.uv.fs_symlink("elsewhere", vim.env.HOME .. "/.azure")
for file, allowed in pairs({
	["a.py"] = true,
	["environment.py"] = true,
	[".env"] = false,
	[".env.local"] = false,
	["harmless.sh"] = false,
	["prod.tfvars"] = false,
	["terraform.tfstate.backup"] = false,
	[vim.env.HOME .. "/.ssh/config"] = false,
	[vim.env.HOME .. "/.azure/config"] = false,
	[vim.env.HOME .. "/.sshnotes/a.py"] = true,
	[vim.env.HOME .. "/.config/shell/local.sh"] = false,
}) do
	vim.cmd.edit(file)
	check(options.should_attach(0, vim.api.nvim_buf_get_name(0)) == allowed, file .. " is not handled as expected")
end

vim.cmd.edit("a.py")
local toggle = vim.fn.maparg("<leader>ap", "n", false, true)
check(toggle.callback ~= nil, "no key for Copilot")
if toggle.callback then
	toggle.callback()
	check(package.loaded["copilot"] and not require("copilot.client").is_disabled(), "the key does not turn Copilot on")
	if vim.env.TEST_COPILOT_SERVER then
		-- Downloads the language server
		local function attached()
			return require("copilot.client").buf_is_attached(0)
		end
		check(vim.wait(60000, attached), "Copilot does not attach to a.py")
		vim.cmd.edit(".env.local")
		vim.wait(1000)
		check(not attached(), "Copilot attaches to .env.local")
		vim.cmd.edit("a.py")
	end
	toggle.callback()
	vim.wait(500)
	check(require("copilot.client").is_disabled(), "the key does not turn Copilot off")
	check(#vim.lsp.get_clients({ name = "copilot" }) == 0, "the Copilot server still runs")
end

io.stdout:write(failed and "" or "ok: nvim with AI tools\n")
vim.cmd(failed and "cquit" or "qall!")
