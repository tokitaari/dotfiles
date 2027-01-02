-- Run by test-nvim.sh: open one file per language and check its type and language server.
-- Mason cannot be expected to have installed the servers yet, so this checks the settings only.
local cases = {
	{ "a.cs", "cs", "roslyn_ls" },
	{ "a.tsx", "typescriptreact", "vtsls" },
	{ "a.py", "python", "pyright" },
	{ "a.java", "java", "jdtls" },
	{ "a.lua", "lua", "lua_ls" },
	{ "a.sh", "sh", "bashls" },
	{ "a.ps1", "ps1", "powershell_es" },
	{ "playbooks/a.yml", "yaml.ansible", "ansiblels" },
	{ "a.yaml", "yaml", "yamlls" },
	{ "a.tf", "terraform", "terraformls" },
	{ "a.bicep", "bicep", "bicep" },
	{ "Dockerfile", "dockerfile", "dockerls" },
	{ "a.json", "json", "jsonls" },
	{ "a.md", "markdown", "marksman" },
}
local failed = false
local function check(ok, message)
	if not ok then
		failed = true
		io.stderr:write("FAIL: " .. message .. "\n")
	end
end

local servers = LazyVim.opts("nvim-lspconfig").servers
for _, case in ipairs(cases) do
	local file, filetype, server = case[1], case[2], case[3]
	vim.fn.mkdir(vim.fs.dirname(file), "p")
	-- An empty .tf file is taken for TinyFugue
	vim.fn.writefile({ file:match("%.tf$") and 'variable "a" {}' or "" }, file)
	local ok, err = pcall(vim.cmd.edit, file)
	check(ok, file .. ": " .. tostring(err))
	check(vim.bo.filetype == filetype, file .. " has the type " .. vim.bo.filetype)
	check(servers[server] ~= nil, "no settings for " .. server)
	local config = vim.lsp.config[server]
	check(config and vim.tbl_contains(config.filetypes or {}, filetype), server .. " does not handle " .. filetype)
end

for name, plugin in pairs(require("lazy.core.config").plugins) do
	check(plugin._.installed, name .. " is not installed")
end
check(vim.fn.exists(":DiffBandit") == 2, "no :DiffBandit command")

io.stdout:write(failed and "" or "ok: nvim\n")
vim.cmd(failed and "cquit" or "qall!")
