-- Languages without a LazyVim extra, and working servers for C# and Java. Mason installs all but the Java one.

-- The Roslyn server finds projects by itself, but 5.12 does not load them.
-- Without a loaded project, it reports syntax errors only.
local function open_dotnet_project(client)
	local solution, projects = nil, {}
	for name, kind in vim.fs.dir(client.root_dir) do
		local uri = vim.uri_from_fname(vim.fs.joinpath(client.root_dir, name))
		if kind == "file" and name:match("%.slnx?$") then
			solution = solution or uri
		elseif kind == "file" and name:match("%.csproj$") then
			projects[#projects + 1] = uri
		end
	end
	if solution then
		client:notify("solution/open", { solution = solution })
	elseif #projects > 0 then
		client:notify("project/open", { projects = projects })
	end
end

return {
	{
		"neovim/nvim-lspconfig",
		opts = {
			servers = {
				bashls = {},
				-- C#: Microsoft's Roslyn server instead of OmniSharp, whose Mason download is broken
				roslyn_ls = { on_init = open_dotnet_project },
				omnisharp = { enabled = false },
				fsautocomplete = { enabled = false },
				-- Java: from Homebrew. Mason loads a snapshot, which Eclipse deletes after a while.
				jdtls = { mason = false },
				-- Needs the .NET runtime, which mise provides. Mason sets cmd too late for the first file.
				bicep = { cmd = { "bicep-lsp" } },
				-- Needs pwsh. Mason sets bundle_path too late for the first file.
				powershell_es = {
					enabled = vim.fn.executable("pwsh") == 1,
					bundle_path = vim.fn.stdpath("data") .. "/mason/packages/powershell-editor-services",
				},
			},
		},
	},
	{
		"mfussenegger/nvim-jdtls",
		opts = function(_, opts)
			-- LazyVim adds Lombok from Mason's package. Java does not start if that file is missing.
			if vim.fn.filereadable(vim.fn.expand("$MASON/share/jdtls/lombok.jar")) == 0 then
				opts.cmd = { vim.fn.exepath("jdtls") }
			end
		end,
	},
	{
		"nvim-treesitter/nvim-treesitter",
		opts = { ensure_installed = { "bash", "bicep", "powershell" } },
	},
	{
		"mason-org/mason.nvim",
		opts = { ensure_installed = { "shellcheck", "shfmt" } },
	},
}
