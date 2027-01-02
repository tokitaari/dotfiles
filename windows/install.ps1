# Windows side: programs, font and configuration for one user,
# or programs and font only for everyone
#Requires -Version 5.1
param(
    [ValidateSet('CurrentUser', 'AllUsers')][string]$Scope,
    [string[]]$Ai, # none, claude, copilot, or claude,copilot
    [switch]$NoPackages,
    [switch]$DryRun,
    [switch]$Uninstall
)

# AppLocker and App Control restrict scripts this way. Nothing below would work.
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Host "ERROR: A company policy restricts PowerShell scripts on this machine ($($ExecutionContext.SessionState.LanguageMode)). Nothing was changed; ask your administrator."
    exit 1
}

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # Downloads are very slow with it in 5.1
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$repo = Split-Path -Parent $PSScriptRoot
$dot = "$repo\home\dot_config"
# Assigned first: 5.1 would pass the JSON array on as one object
$allPackages = Get-Content -Raw "$repo\packages\windows.json" | ConvertFrom-Json
$packages = @($allPackages | Where-Object { -not $_.ai })
# Programs and font for everyone, no settings. Only the list for -Uninstall is kept here.
$machineDir = "$env:ProgramFiles\dotfiles"
$userState = "$env:LOCALAPPDATA\dotfiles\install.json"
# Not $HOME: on terminal servers it can be a network drive, but these programs use the profile folder
$userHome = $env:USERPROFILE
$scoop = if ($env:SCOOP) { $env:SCOOP } else { "$userHome\scoop" }
$fontsKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts'
$rioConfig = "$env:LOCALAPPDATA\rio\config.toml"
$gitInclude = "[include]`n`tpath = common`n"
$identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = $identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# Git looks here in this order, and also skips the system folder that some services start in
$gitHome = @($env:HOME, "$env:HOMEDRIVE$env:HOMEPATH", $userHome) |
    Where-Object { $_ -and (Test-Path $_) -and $_ -notlike "$env:SystemRoot\*" } | Select-Object -First 1
$failed = @()

function Write-Step([string]$Text) { Write-Host "==> $Text" }
function Stop-Install([string]$Text) { Write-Host "ERROR: $Text"; exit 1 }

#region Choice
function Show-Choice([string]$Suggested, [string]$Reason) {
    $names = $packages.name -join ', '
    if ($NoPackages) { $names = 'nothing, configuration only' }
    $mark = @{ $Suggested = "  (suggested: $Reason)" }
    Write-Host @"
Install on this machine for:
  1) only me$($mark['CurrentUser'])
     installs:   $names
     sets up:    your Git, PowerShell, Starship and terminal settings
     leaves out: WSL, anything for other users
  2) all users, needs administrator rights$($mark['AllUsers'])
     installs:   $($packages.name -join ', ')
     sets up:    nothing, run "only me" afterwards for your own settings
     leaves out: WSL, settings for any user
"@
}

function Read-Scope {
    $suggested = 'CurrentUser'
    $reason = 'no administrator rights needed'
    if ($isAdmin -and (Test-Path "$machineDir\install.json")) {
        $suggested = 'AllUsers'
        $reason = 'last choice'
    } elseif (Test-Path $userState) {
        $reason = 'last choice'
    } elseif (Test-Path "$machineDir\install.json") {
        $reason = 'the programs are there, your settings are not'
    }
    Show-Choice $suggested $reason
    if ($DryRun -or -not [Environment]::UserInteractive -or [Console]::IsInputRedirected) { return $suggested }
    $default = if ($suggested -eq 'AllUsers') { '2' } else { '1' }
    while ($true) {
        switch ((Read-Host "Choice [$default]").Trim()) {
            '' { return $suggested }
            '1' { return 'CurrentUser' }
            '2' { return 'AllUsers' }
        }
    }
}

# Off unless the user picks something, here or in an earlier run
function Read-Ai {
    $last = if ($script:state.ai) { $script:state.ai } else { 'none' }
    if ($DryRun -or -not [Environment]::UserInteractive -or [Console]::IsInputRedirected) { return $last }
    $choices = 'none', 'claude', 'copilot', 'claude,copilot'
    $default = [array]::IndexOf($choices, $last) + 1
    Write-Host @"
AI assistance, optional. It sends code to the provider, see "AI assistance" in the README:
  1) none
  2) Claude Code
  3) GitHub Copilot
  4) both
"@
    while ($true) {
        $answer = (Read-Host "Choice [$default]").Trim()
        if (-not $answer) { return $last }
        if ($answer -match '^[1-4]$') { return $choices[[int]$answer - 1] }
    }
}
#endregion

#region State: what was installed, so that -Uninstall removes nothing else
function Read-State([string]$Path) {
    $state = @{ packages = @(); files = @(); ai = 'none' }
    if (Test-Path $Path) {
        $json = Get-Content -Raw $Path | ConvertFrom-Json
        $state.packages = @($json.packages)
        $state.files = @($json.files)
        if ($json.ai) { $state.ai = $json.ai }
    }
    $state
}

function Save-State([string]$Path) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
    # 5.1 otherwise writes some arrays as objects with "value" and "Count"
    Remove-TypeData System.Array -ErrorAction SilentlyContinue
    $script:state | ConvertTo-Json -Depth 4 | Set-Content -Encoding UTF8 $Path
}

function Copy-WithBackup([string]$Source, [string]$Target) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Target) | Out-Null
    $hash = (Get-FileHash $Source).Hash
    $old = $script:state.files | Where-Object { $_.path -eq $Target }
    $backup = if ($old) { $old.backup } else { $null }
    if ((Test-Path $Target) -and (Get-FileHash $Target).Hash -ne $hash) {
        $copy = "$Target.bak-$(Get-Date -Format yyyyMMdd-HHmmss)"
        Copy-Item $Target $copy
        # Keep the first backup: later ones are older versions of these dotfiles
        if (-not $old) { $backup = $copy }
    }
    Copy-Item $Source $Target -Force
    $script:state.files = @($script:state.files | Where-Object { $_.path -ne $Target }) +
        [pscustomobject]@{ path = $Target; hash = $hash; backup = $backup }
    Write-Step $Target
}

function Undo-Files {
    foreach ($file in $script:state.files) {
        if (-not (Test-Path $file.path)) { continue }
        if ((Get-FileHash $file.path).Hash -ne $file.hash) {
            Write-Warning "Kept, because it was changed: $($file.path)"
            continue
        }
        Remove-Item $file.path
        if ($file.backup -and (Test-Path $file.backup)) { Move-Item $file.backup $file.path }
        Write-Step "Removed or restored $($file.path)"
    }
}
#endregion

#region Programs and font
function Test-Font([string[]]$Roots) {
    foreach ($root in $Roots) {
        $key = Get-Item "${root}:\$fontsKey" -ErrorAction SilentlyContinue
        if ($key -and ($key.GetValueNames() | Where-Object { "$_ $($key.GetValue($_))" -match 'JetBrainsMono ?N(erd ?Font|F)' })) { return $true }
    }
    $false
}

function Get-Uninstall([string]$Display) {
    Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match $Display } | Select-Object -First 1
}

# Make new fonts usable in this session without signing out, or release them before removal
function Update-Font([string]$Directory, [switch]$Release) {
    try {
        if (-not ('Dotfiles.Native' -as [type])) {
            Add-Type -Namespace Dotfiles -Name Native -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern int AddFontResourceW(string path);
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)] public static extern bool RemoveFontResourceW(string path);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
'@
        }
        foreach ($file in Get-ChildItem $Directory -Filter 'JetBrainsMonoNerdFont-*.ttf') {
            if ($Release) {
                # Loaded once per installation in this session
                for ($i = 0; $i -lt 10 -and [Dotfiles.Native]::RemoveFontResourceW($file.FullName); $i++) { continue }
            } else {
                [void][Dotfiles.Native]::AddFontResourceW($file.FullName)
            }
        }
        $result = [IntPtr]::Zero
        [void][Dotfiles.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1d, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$result)
    } catch {
        Write-Warning 'Programs notice the font change only after a new sign-in.'
    }
}

function Invoke-Scoop {
    # A separate process, because Scoop changes session settings and calls exit
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$scoop\apps\scoop\current\bin\scoop.ps1" @args | Out-Host
}

function Install-Scoop {
    if (Test-Path "$scoop\apps\scoop\current\bin\scoop.ps1") { return }
    Write-Step "Installing Scoop into $scoop (official installer)"
    $file = "$env:TEMP\install-scoop.ps1"
    Invoke-WebRequest -UseBasicParsing -Uri https://get.scoop.sh -OutFile $file
    $options = @()
    if ($isAdmin) { $options = @('-RunAsAdmin') }
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $file @options | Out-Host
    Remove-Item $file
    if (-not (Test-Path "$scoop\apps\scoop\current\bin\scoop.ps1")) { throw 'the Scoop installer failed' }
}

function Install-ForUser {
    $chosen = $script:state.ai -split ','
    foreach ($package in $packages + @($allPackages | Where-Object { $_.ai -and $chosen -contains $_.ai })) {
        $app = Split-Path -Leaf $package.scoop
        $bucket = Split-Path -Parent $package.scoop
        $present = if ($package.type -eq 'font') {
            Test-Font HKLM, HKCU
        } else {
            (Test-Path "$scoop\apps\$app\current") -or (Get-Command $package.command -CommandType Application -ErrorAction SilentlyContinue) -or
            ($package.display -and (Get-Uninstall $package.display))
        }
        if ($present) {
            Write-Step "$($package.name) is already installed"
            continue
        }
        Write-Step "Installing $($package.name)"
        try {
            Install-Scoop
            $env:Path = "$scoop\shims;$env:Path"
            if ($bucket -ne 'main' -and -not (Test-Path "$scoop\buckets\$bucket")) { Invoke-Scoop bucket add $bucket }
            # New accounts lack this key, and Scoop's font script does not create it
            if ($package.type -eq 'font' -and -not (Test-Path "HKCU:\$fontsKey")) { New-Item "HKCU:\$fontsKey" -Force | Out-Null }
            Invoke-Scoop install $package.scoop
            if (-not (Test-Path "$scoop\apps\$app\current")) { throw 'Scoop reported an error' }
            if ($package.type -eq 'font' -and -not (Test-Font HKLM, HKCU)) { throw 'the font files are there, but not registered' }
            $script:state.packages += $package.name
            if ($package.type -eq 'font') { Update-Font "$env:LOCALAPPDATA\Microsoft\Windows\Fonts" }
        } catch {
            Write-Warning "$($package.name): $_"
            $script:failed += $package.name
        }
    }
    # AppLocker and App Control often allow no programs in user folders
    $exe = "$scoop\apps\starship\current\starship.exe"
    if (Test-Path $exe) {
        try { & $exe --version | Out-Null } catch {
            Write-Warning "Windows does not start programs from $scoop, probably because of a company policy: $_"
            $script:failed += 'permission to start programs from your user folder'
        }
    }
}

function Get-Download($Package, [string]$Directory) {
    New-Item -ItemType Directory -Force -Path $Directory | Out-Null
    $file = Join-Path $Directory (Split-Path -Leaf $Package.url)
    Invoke-WebRequest -UseBasicParsing -Uri $Package.url -OutFile $file
    if ((Get-FileHash $file).Hash -ne $Package.sha256) {
        Remove-Item $file
        throw 'the checksum of the download is wrong'
    }
    $file
}

function Invoke-Installer([string]$File, [string]$Arguments) {
    $process = Start-Process $File -ArgumentList $Arguments -Wait -PassThru
    # 3010: installed, needs a restart
    if ($process.ExitCode -notin 0, 3010) { throw "the installer returned $($process.ExitCode)" }
}

function Install-Font([string]$Archive, [string]$Directory) {
    Expand-Archive $Archive "$Directory\font" -Force
    foreach ($file in Get-ChildItem "$Directory\font" -Filter 'JetBrainsMonoNerdFont-*.ttf') {
        Copy-Item $file.FullName "$env:windir\Fonts" -Force
        New-ItemProperty "HKLM:\$fontsKey" -Name "$($file.BaseName) (TrueType)" -Value $file.Name -Force | Out-Null
    }
    Update-Font "$env:windir\Fonts"
}

function ConvertTo-FullVersion([string]$Text) {
    $parts = @(($Text -replace '[^\d.].*').Split('.') | Where-Object { $_ }) + '0', '0', '0', '0'
    [version]($parts[0..3] -join '.')
}

function Install-ForMachine {
    # Not in TEMP: other programs of this user could swap a file before it runs
    $downloads = "$machineDir\downloads"
    foreach ($package in $packages) {
        $entry = if ($package.display) { Get-Uninstall $package.display }
        $present = switch ($package.type) {
            'font' { Test-Font HKLM }
            default { $entry -and (ConvertTo-FullVersion $entry.DisplayVersion) -ge (ConvertTo-FullVersion $package.version) }
        }
        if ($present) {
            Write-Step "$($package.name) is already installed"
            continue
        }
        Write-Step "Installing $($package.name)"
        try {
            $file = Get-Download $package $downloads
            switch ($package.type) {
                'msi' { Invoke-Installer msiexec.exe "/i `"$file`" /qn /norestart" }
                'inno' { Invoke-Installer $file '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /ALLUSERS' }
                'font' { Install-Font $file $downloads }
            }
            # An older version that was here before stays after -Uninstall
            if (-not $entry) { $script:state.packages += $package.name }
        } catch {
            Write-Warning "$($package.name): $_"
            $script:failed += $package.name
        }
    }
    Remove-Item $downloads -Recurse -Force -ErrorAction SilentlyContinue
}
#endregion

#region Configuration for one user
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

# Existing Git settings stay, and win because the include comes first
function Add-GitInclude([string]$Path) {
    $text = if (Test-Path $Path) { [IO.File]::ReadAllText($Path) } else { '' }
    if ($text -match '(?m)^\s*path\s*=\s*common\s*$') { return }
    if ($text) { Copy-Item $Path "$Path.bak-$(Get-Date -Format yyyyMMdd-HHmmss)" }
    [IO.File]::WriteAllText($Path, $gitInclude + $text, (New-Object Text.UTF8Encoding $false))
    Write-Step $Path
}

function Remove-GitInclude([string]$Path) {
    if (-not (Test-Path $Path)) { return }
    $text = [IO.File]::ReadAllText($Path).Replace($gitInclude, '')
    if ($text) { [IO.File]::WriteAllText($Path, $text, (New-Object Text.UTF8Encoding $false)) } else { Remove-Item $Path }
}

function Test-ProfilePolicy([string]$Documents) {
    $pwsh = "$scoop\apps\pwsh\current\pwsh.exe"
    if (-not (Test-Path $pwsh)) {
        $command = Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) { return }
        $pwsh = $command.Source
    }
    # The bypass of this run is inherited through this variable
    $bypass = $env:PSExecutionPolicyPreference
    $env:PSExecutionPolicyPreference = $null
    try { $policy = & $pwsh -NoProfile -Command Get-ExecutionPolicy } catch { return } finally { $env:PSExecutionPolicyPreference = $bypass }
    if ($policy -in 'Restricted', 'AllSigned') {
        Write-Warning "PowerShell 7 will not load the profile: the execution policy is $policy. 'Set-ExecutionPolicy RemoteSigned -Scope CurrentUser' changes it, unless your company sets it."
    } elseif ($policy -eq 'RemoteSigned' -and $Documents.StartsWith('\\')) {
        Write-Warning "Your Documents folder is on a network share. If PowerShell 7 refuses to load the profile, ask your administrator to trust that server."
    }
}

# "Ubuntu" if it exists, otherwise the newest "Ubuntu-XX.YY". Without them PowerShell 7.
function Get-RioShell {
    $distribution = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss\*' -ErrorAction SilentlyContinue |
        ForEach-Object { $_.DistributionName } | Where-Object { $_ -match '^Ubuntu(-\d+\.\d+)?$' } |
        Sort-Object { if ($_ -eq 'Ubuntu') { [version]'999.0' } else { [version]$_.Substring(7) } } | Select-Object -Last 1
    if ($distribution) { return "program = `"wsl.exe`"`nargs = [`"-d`", `"$distribution`", `"--cd`", `"~`"]" }
    if ((Test-Path "$scoop\apps\pwsh\current\pwsh.exe") -or (Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue)) {
        return "program = `"pwsh.exe`"`nargs = []"
    }
}

# Rio cannot look for WSL distributions or include files, so the shell is written here
function Set-RioConfig {
    $text = [IO.File]::ReadAllText("$dot\rio\config.toml")
    $shell = Get-RioShell
    if ($shell) { $text += "`n[shell]`n$shell`n" }
    $file = "$env:TEMP\rio-config.toml"
    [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding $false))
    Copy-WithBackup $file $rioConfig
    Remove-Item $file
}

# Claude Code writes to this file too, so only add what is missing. Existing values win.
function Set-ClaudeConfig {
    $target = "$userHome\.claude\settings.json"
    $ours = Get-Content -Raw "$repo\home\.claude-settings.json" | ConvertFrom-Json
    $settings = [pscustomobject]@{}
    if (Test-Path $target) {
        try {
            $text = [IO.File]::ReadAllText($target)
            if ($text.Trim()) { $settings = $text | ConvertFrom-Json }
        } catch {
            Write-Warning "Cannot read ${target}, so the privacy settings for Claude Code are missing"
            $script:failed += 'Claude Code settings'
            return
        }
    }
    $changed = $false
    foreach ($name in 'env', 'permissions') {
        if (-not $settings.PSObject.Properties[$name]) { $settings | Add-Member NoteProperty $name ([pscustomobject]@{}) }
    }
    foreach ($variable in $ours.env.PSObject.Properties) {
        if (-not $settings.env.PSObject.Properties[$variable.Name]) {
            $settings.env | Add-Member NoteProperty $variable.Name $variable.Value
            $changed = $true
        }
    }
    $deny = @($settings.permissions.deny | Where-Object { $_ })
    $missing = @($ours.permissions.deny | Where-Object { $deny -notcontains $_ })
    if ($missing) {
        $settings.permissions | Add-Member -Force NoteProperty deny ($deny + $missing)
        $changed = $true
    }
    if (-not $changed) { return }
    # The same problem with arrays as in Save-State
    Remove-TypeData System.Array -ErrorAction SilentlyContinue
    $file = "$env:TEMP\claude-settings.json"
    [IO.File]::WriteAllText($file, ($settings | ConvertTo-Json -Depth 32), (New-Object Text.UTF8Encoding $false))
    Copy-WithBackup $file $target
    Remove-Item $file
}

function Set-UserConfig {
    if (($script:state.ai -split ',') -contains 'claude') { Set-ClaudeConfig }
    Set-RioConfig
    Copy-WithBackup "$dot\starship.toml" "$userHome\.config\starship.toml"
    Copy-WithBackup "$dot\git\common" "$gitHome\.config\git\common"
    Copy-WithBackup "$dot\git\ignore" "$gitHome\.config\git\ignore"
    Add-GitInclude "$gitHome\.config\git\config"

    # PowerShell 7 profile path (handles redirected Documents folders)
    $docs = [Environment]::GetFolderPath('MyDocuments')
    Copy-WithBackup "$dot\powershell\profile.ps1" "$docs\PowerShell\profile.ps1"
    Test-ProfilePolicy $docs

    # Store, Preview and unpackaged versions
    foreach ($dir in 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState',
        'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState', 'Microsoft\Windows Terminal') {
        $file = "$env:LOCALAPPDATA\$dir\settings.json"
        if (Test-Path $file) { Set-TerminalFont $file 'JetBrainsMono Nerd Font' }
    }
}
#endregion

#region Uninstall for all users
function Undo-Machine {
    foreach ($package in $packages | Where-Object { $script:state.packages -contains $_.name }) {
        Write-Step "Removing $($package.name)"
        try {
            $entry = if ($package.display) { Get-Uninstall $package.display }
            switch ($package.type) {
                'msi' { if ($entry) { Invoke-Installer msiexec.exe "/x $($entry.PSChildName) /qn /norestart" } }
                'inno' { if ($entry) { Invoke-Installer $entry.UninstallString.Trim('"') '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' } }
                'font' {
                    Update-Font "$env:windir\Fonts" -Release
                    foreach ($font in Get-ChildItem "$env:windir\Fonts" -Filter 'JetBrainsMonoNerdFont-*.ttf') {
                        Remove-ItemProperty "HKLM:\$fontsKey" "$($font.BaseName) (TrueType)" -ErrorAction SilentlyContinue
                        # Another session can still use the file. Without its registry value it is unused after a restart.
                        Remove-Item $font.FullName -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        } catch {
            Write-Warning "$($package.name): $_"
            $script:failed += $package.name
        }
    }
    if (-not $script:failed) { Remove-Item $machineDir -Recurse -Force }
}
#endregion

# An array from a PowerShell prompt, one string with -File
$Ai = @($Ai -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ } | Sort-Object -Unique)
if ($Ai | Where-Object { $_ -notin 'none', 'claude', 'copilot' }) { Stop-Install 'Use -Ai none, claude, copilot, or "claude,copilot".' }
if ($Ai.Count -gt 1 -and $Ai -contains 'none') { Stop-Install '-Ai none cannot be combined with a tool.' }

if (-not $Scope) {
    if ($Uninstall) { Stop-Install 'Use -Uninstall together with -Scope CurrentUser or -Scope AllUsers.' }
    $Scope = Read-Scope
} elseif ($DryRun) {
    Show-Choice $Scope 'chosen with -Scope'
}
$statePath = if ($Scope -eq 'AllUsers') { "$machineDir\install.json" } else { $userState }
$state = Read-State $statePath
if ($Scope -eq 'AllUsers') {
    if ($Ai -and $Ai -ne 'none') { Stop-Install 'AI tools are for "only me". All users never installs them.' }
} elseif (-not $Uninstall) {
    $state.ai = if ($Ai) { $Ai -join ',' } else { Read-Ai }
    Write-Step "AI assistance: $($state.ai)"
}
if ($DryRun) {
    Write-Step "Dry run for $Scope, nothing was changed"
    exit 0
}
if ($Scope -eq 'AllUsers' -and $NoPackages) {
    Stop-Install 'All users installs programs and the font only, so -NoPackages leaves nothing to do.'
}
if ($Scope -eq 'AllUsers' -and -not $isAdmin) {
    Stop-Install 'All users needs administrator rights. Start PowerShell with "Run as administrator", or use -Scope CurrentUser. Nothing was changed.'
}
if ($Scope -eq 'CurrentUser' -and $isAdmin) {
    Write-Warning "Running as administrator, installing only for $env:USERNAME. If that is not your own account, cancel and use a normal PowerShell window."
}

if ($Uninstall) {
    if (-not (Test-Path $statePath)) { Stop-Install "Nothing to uninstall: $statePath does not exist." }
    if ($Scope -eq 'AllUsers') {
        Undo-Machine
    } else {
        Undo-Files
        Remove-GitInclude "$gitHome\.config\git\config"
        # Reverse order: Git last, because Scoop uses it
        $installed = @($allPackages | Where-Object { $state.packages -contains $_.name })
        [array]::Reverse($installed)
        foreach ($package in $installed) {
            if ($package.type -eq 'font') { Update-Font "$env:LOCALAPPDATA\Microsoft\Windows\Fonts" -Release }
            Invoke-Scoop uninstall (Split-Path -Leaf $package.scoop)
        }
        Remove-Item $userState
        Write-Host "Scoop itself stays in $scoop ('scoop uninstall scoop' removes it), and so does the font name in Windows Terminal."
    }
} else {
    if ($Scope -eq 'AllUsers') {
        Install-ForMachine
        Save-State $statePath
        Write-Host 'Programs and font are installed for all users, without any settings.'
        Write-Host 'For your own settings, open a normal PowerShell window and run this script with -Scope CurrentUser.'
    } else {
        if (-not $NoPackages) {
            Install-ForUser
            # Saved now, so that an error below does not lose track of the programs
            Save-State $statePath
        }
        Set-UserConfig
        Save-State $statePath
        if ($state.ai -ne 'none') { Write-Host 'Sign in to the AI tools yourself, see "AI assistance" in the README.' }
        Write-Host 'Open a new window to use the new programs and settings.'
        Write-Host "Rio opens the shell at the end of $rioConfig. After adding a WSL distribution, run this script again."
    }
}

if ($failed) {
    Write-Warning "Finished, but these failed: $($failed -join ', ')"
    exit 1
}
exit 0
