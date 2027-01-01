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

# Set the font for all Windows Terminal profiles, unless a Nerd Font is set already
function Set-TerminalFont([string]$Path, [string]$Face) {
    $manual = "set the font to '$Face' by hand (Settings > Defaults > Appearance)"
    try {
        $settings = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
    } catch {
        # Windows PowerShell 5.1 cannot read JSON with comments
        Write-Warning "Cannot read ${Path}: $manual"
        return
    }
    if ($settings.profiles -isnot [Management.Automation.PSCustomObject]) {
        Write-Warning "Unexpected format in ${Path}: $manual"
        return
    }
    if (-not $settings.profiles.defaults) {
        $settings.profiles | Add-Member -Force NoteProperty defaults ([pscustomobject]@{})
    }
    $defaults = $settings.profiles.defaults
    if (-not $defaults.font) { $defaults | Add-Member -Force NoteProperty font ([pscustomobject]@{}) }
    if ($defaults.font.face -match 'Nerd Font|\bNFM?\b') {
        Write-Host "==> Windows Terminal already uses $($defaults.font.face)"
        return
    }
    $defaults.font | Add-Member -Force NoteProperty face $Face
    Copy-Item $Path "$Path.bak-$(Get-Date -Format yyyyMMdd-HHmmss)"
    # Without a byte order mark, as Windows Terminal writes it
    [IO.File]::WriteAllText($Path, ($settings | ConvertTo-Json -Depth 32), (New-Object Text.UTF8Encoding $false))
    Write-Host "==> $Path"
}

# Store, Preview and unpackaged versions
foreach ($dir in 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState',
    'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState', 'Microsoft\Windows Terminal') {
    $file = "$env:LOCALAPPDATA\$dir\settings.json"
    if (Test-Path $file) { Set-TerminalFont $file 'JetBrainsMono Nerd Font' }
}

Write-Host 'Note: WezTerm opens "Ubuntu" or the newest "Ubuntu-XX.YY". For another WSL distribution, set default_domain in wezterm.lua.'
