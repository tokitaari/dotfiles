# Windows side of WSL2: terminal, font, configuration
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

foreach ($id in 'wez.wezterm', 'DEVCOM.JetBrainsMonoNerdFont', 'Microsoft.PowerShell', 'Starship.Starship') {
    winget install --exact --id $id --accept-package-agreements --accept-source-agreements
}

function Copy-WithBackup([string]$Source, [string]$Target) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Target) | Out-Null
    if (Test-Path $Target) { Copy-Item $Target "$Target.bak-$(Get-Date -Format yyyyMMdd-HHmmss)" }
    Copy-Item $Source $Target -Force
    Write-Host "==> $Target"
}

Copy-WithBackup "$repo\home\dot_config\wezterm\wezterm.lua" "$HOME\.config\wezterm\wezterm.lua"
Copy-WithBackup "$repo\home\dot_config\starship.toml" "$HOME\.config\starship.toml"

# PowerShell 7 profile path (handles redirected Documents folders)
$docs = [Environment]::GetFolderPath('MyDocuments')
Copy-WithBackup "$repo\home\dot_config\powershell\profile.ps1" "$docs\PowerShell\profile.ps1"

Write-Host 'Note: WezTerm opens "Ubuntu" or the newest "Ubuntu-XX.YY". For another WSL distribution, set default_domain in wezterm.lua.'
