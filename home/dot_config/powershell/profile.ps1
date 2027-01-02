# Shared profile for pwsh on Windows, macOS and Linux
function Test-Tool([string]$Name) { [bool](Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue) }

$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:AZURE_CORE_COLLECT_TELEMETRY = 'false'
$env:COPILOT_TELEMETRY_DISABLED = 'true'
$env:CHECKPOINT_DISABLE = '1'

if (Test-Tool nvim) {
    $env:EDITOR = 'nvim'
    Set-Alias vim nvim
    Set-Alias vi nvim
}

if (Test-Tool eza) {
    function ll { eza -lah --git --group-directories-first @args }
    function lt { eza --tree --level=2 @args }
} else {
    function ll { Get-ChildItem -Force @args }
}

# gl is a read-only PowerShell alias for Get-Location
Remove-Item Alias:gl -Force -ErrorAction SilentlyContinue

function .. { Set-Location .. }
function ... { Set-Location ../.. }
function g { git @args }
function gs { git status -sb @args }
function gd { git diff @args }
function gl { git lg @args }
function d { docker @args }
function dc { docker compose @args }
function k { kubectl @args }
function tf { terraform @args }
function lg { lazygit @args }

function mkcd([string]$Path) {
    New-Item -ItemType Directory -Force -Path $Path | Out-Null
    Set-Location $Path
}

function groot {
    $top = git rev-parse --show-toplevel
    if ($LASTEXITCODE -eq 0) { Set-Location $top }
}

if (Test-Tool mise) { (& mise activate pwsh) | Out-String | Invoke-Expression }
if (Test-Tool bicep) { $env:AZURE_BICEP_USE_BINARY_FROM_PATH = 'true' }
if (Test-Tool zoxide) { (& zoxide init powershell) | Out-String | Invoke-Expression }
if (Test-Tool starship) { (& starship init powershell) | Out-String | Invoke-Expression }
