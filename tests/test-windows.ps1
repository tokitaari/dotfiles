# Installs, checks and uninstalls both scopes of windows/install.ps1.
# Changes the whole machine, so it runs on throwaway CI machines only.
#Requires -Version 5.1
param([ValidateSet('OnlyMe', 'AfterAllUsers')][string]$AsUser)
$ErrorActionPreference = 'Stop'
if (-not $env:CI -and -not $AsUser) { throw 'This test installs and removes programs for all users. It runs in CI only.' }
$repo = Split-Path -Parent $PSScriptRoot
$powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

$failures = 0

# Goes on after a failure, so that one run shows all of them
function Assert([string]$Name, [scriptblock]$Condition) {
    $reason = ''
    try {
        if (& $Condition) { Write-Host "ok: $Name"; return }
    } catch { $reason = " ($_)" }
    Write-Host "FAILED: $Name$reason"
    $script:failures++
}

function Invoke-Install {
    & $powershell -NoProfile -ExecutionPolicy Bypass -File "$repo\windows\install.ps1" @args | Out-Host
    $script:code = $LASTEXITCODE
}

# Runs as a standard user, see Invoke-AsUser
function Test-CurrentUser {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    Assert 'this is a standard user' { -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
    Assert "the home folder belongs to this user: $env:USERPROFILE" { $env:USERPROFILE -like "*$([Environment]::UserName)*" }
    Assert 'the machine has none of the programs' { -not (Get-Command git, pwsh, az, starship -CommandType Application -ErrorAction SilentlyContinue) }
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $config = "$env:USERPROFILE\.config\git\config"

    Invoke-Install -Scope AllUsers
    Assert 'all users is refused without administrator rights' { $code -eq 1 -and -not (Test-Path "$env:ProgramFiles\dotfiles") }

    Invoke-Install -DryRun
    Assert 'a dry run changes nothing' { $code -eq 0 -and -not (Test-Path "$env:USERPROFILE\.config") -and -not (Test-Path "$env:USERPROFILE\scoop") }

    New-Item -ItemType Directory -Force "$env:USERPROFILE\.config\git" | Out-Null
    Set-Content $config "[user]`n`tname = Test"
    Set-Content "$env:USERPROFILE\.config\starship.toml" '# old'
    Invoke-Install -Scope CurrentUser
    Assert 'only me installs without administrator rights' { $code -eq 0 }
    foreach ($app in 'git', 'pwsh', 'starship', 'azure-cli', 'rio', 'JetBrainsMono-NF') {
        Assert "Scoop installed $app" { Test-Path "$env:USERPROFILE\scoop\apps\$app\current" }
    }
    $env:Path = "$env:USERPROFILE\scoop\shims;$env:USERPROFILE\scoop\apps\starship\current;$env:Path"
    Assert 'az starts' { "$(az version)" -match 'azure-cli' }
    Assert 'the font is registered' { (Get-Item 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts').GetValueNames() -match 'JetBrainsMonoNerdFont' }
    Assert 'Git knows the alias and keeps the name' { (git config alias.lg) -and (git config user.name) -eq 'Test' }
    Assert 'Rio opens PowerShell 7, because this user has no WSL' { (Get-Content -Raw "$env:LOCALAPPDATA\rio\config.toml") -match '(?s)JetBrainsMono.*\[shell\]\s+program = "pwsh.exe"' }
    Assert 'the old file has a backup' { (Get-Content "$env:USERPROFILE\.config\starship.toml.bak-*") -eq '# old' }
    Assert 'PowerShell 7 loads the profile' { (pwsh -Command '(Get-Command gs).CommandType') -eq 'Function' }

    Assert 'AI tools are off by default' { -not (Test-Path "$env:USERPROFILE\.claude") -and -not (Get-Command claude, copilot -CommandType Application -ErrorAction SilentlyContinue) }

    Invoke-Install -Scope CurrentUser
    Assert 'a second run works and makes no new backup' { $code -eq 0 -and @(Get-Item "$env:USERPROFILE\.config\starship.toml.bak-*").Count -eq 1 }

    $claude = "$env:USERPROFILE\.claude\settings.json"
    New-Item -ItemType Directory -Force (Split-Path $claude) | Out-Null
    Set-Content $claude '{ "model": "opus", "permissions": { "deny": ["Read(x)"] } }'
    Invoke-Install -Scope CurrentUser -Ai 'claude,copilot'
    Assert 'AI tools install on request' { $code -eq 0 -and (claude --version) -match '\d' -and "$(copilot --version)" -match '\d' }
    $settings = Get-Content -Raw $claude | ConvertFrom-Json
    Assert 'Claude Code gets the privacy settings and keeps its own' {
        $settings.model -eq 'opus' -and $settings.permissions.deny[0] -eq 'Read(x)' -and $settings.permissions.deny -contains 'Read(~/.ssh/**)' -and
        $settings.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC -eq '1'
    }
    $hash = (Get-FileHash $claude).Hash
    Invoke-Install -Scope CurrentUser
    Assert 'the AI choice is remembered and changes nothing twice' { $code -eq 0 -and (Get-FileHash $claude).Hash -eq $hash -and (Get-Content -Raw "$env:LOCALAPPDATA\dotfiles\install.json" | ConvertFrom-Json).ai -eq 'claude,copilot' }

    Invoke-Install -Scope CurrentUser -Uninstall
    Assert 'uninstall removes the AI tools and restores the Claude Code settings' { -not (Test-Path "$env:USERPROFILE\scoop\apps\claude-code\current") -and -not (Test-Path "$env:USERPROFILE\scoop\apps\copilot-cli\current") -and (Get-Content -Raw $claude) -notmatch 'CLAUDE_CODE' }
    Assert 'uninstall works' { $code -eq 0 -and -not (Test-Path "$docs\PowerShell\profile.ps1") -and -not (Test-Path "$env:LOCALAPPDATA\rio\config.toml") -and -not (Test-Path "$env:USERPROFILE\scoop\apps\git\current") }
    Assert 'uninstall restores the old files' { (Get-Content "$env:USERPROFILE\.config\starship.toml") -eq '# old' -and (Get-Content $config)[0] -eq '[user]' }
}

# Another standard user, after an administrator installed for all users
function Test-AfterAllUsers {
    Assert "the home folder belongs to this user: $env:USERPROFILE" { $env:USERPROFILE -like "*$([Environment]::UserName)*" }
    $pwsh = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
    foreach ($command in 'git', 'pwsh', 'starship', 'az') {
        Assert "$command is available" { [bool](Get-Command $command -CommandType Application -ErrorAction SilentlyContinue) }
    }
    # Git for Windows itself sets pull.rebase to false
    Assert 'Git has no aliases or defaults of ours' { -not (git config alias.lg) -and -not (git config rebase.autoStash) -and (git config pull.rebase) -ne 'true' }
    Assert 'PowerShell 7 has no aliases or prompt of ours' { (& $pwsh -Command '[bool](Get-Command gs, mkcd -ErrorAction SilentlyContinue); (Get-Command prompt).Definition -match ''starship''') -join ' ' -eq 'False False' }
    Assert 'no variable points to our settings' { -not $env:STARSHIP_CONFIG -and -not $env:RIO_CONFIG_HOME }
    Assert 'there are no settings in the home folder' { -not (Test-Path "$env:USERPROFILE\.config") -and -not (Test-Path "$env:LOCALAPPDATA\rio") }

    Invoke-Install -Scope CurrentUser
    Assert 'only me works afterwards and installs no program twice' { $code -eq 0 -and -not (Test-Path "$env:USERPROFILE\scoop") }
    Assert 'now this user has the settings' { [bool](git config alias.lg) -and (& $pwsh -Command '(Get-Command gs).CommandType') -eq 'Function' }
}

function Test-AllUsers {
    $machineDir = "$env:ProgramFiles\dotfiles"
    Invoke-Install -Scope AllUsers -NoPackages
    Assert 'all users without programs is refused' { $code -eq 1 }
    Invoke-Install -Scope AllUsers -Ai claude
    Assert 'all users with AI tools is refused' { $code -eq 1 }
    Invoke-Install -Scope AllUsers
    Assert 'all users installs' { $code -eq 0 }
    $files = "$env:ProgramFiles\PowerShell\7\pwsh.exe", "$env:ProgramFiles\Git\cmd\git.exe", "$env:ProgramFiles\starship\bin\starship.exe", "$env:ProgramFiles\Rio\rio.exe",
        "$env:ProgramFiles\Microsoft SDKs\Azure\CLI2\wbin\az.cmd", "$env:windir\Fonts\JetBrainsMonoNerdFont-Regular.ttf"
    foreach ($file in $files) { Assert "installed: $file" { Test-Path $file } }
    Assert 'only the list of programs is kept' { (Get-ChildItem $machineDir).Name -join ' ' -eq 'install.json' }
    Assert 'all users installs no AI tools' { -not (Get-Command claude, copilot -CommandType Application -ErrorAction SilentlyContinue) }
    Assert 'the administrator gets no settings either' { -not (Test-Path "$env:LOCALAPPDATA\dotfiles") }

    Invoke-AsUser dotfilestest2 AfterAllUsers

    Invoke-Install -Scope AllUsers
    Assert 'a second run works' { $code -eq 0 }
    Invoke-Install -Scope AllUsers -Uninstall
    Assert 'uninstall works' { $code -eq 0 }
    foreach ($file in $files + $machineDir) { Assert "removed: $file" { -not (Test-Path $file) } }
}

function Invoke-AsUser([string]$Name, [string]$Test) {
    $password = New-Object Security.SecureString
    "$([guid]::NewGuid())Aa1!".ToCharArray() | ForEach-Object { $password.AppendChar($_) }
    New-LocalUser $Name -Password $password | Out-Null
    Add-LocalGroupMember Users $Name
    $credential = New-Object Management.Automation.PSCredential "$env:COMPUTERNAME\$Name", $password
    $log = "$env:TEMP\$Name"
    $process = Start-Process $powershell -Credential $credential -LoadUserProfile -WorkingDirectory $copy -PassThru `
        -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err" `
        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File $copy\tests\test-windows.ps1 -AsUser $Test"
    $null = $process.Handle # Otherwise 5.1 loses the exit code
    $process.WaitForExit()
    Get-Content "$log.out", "$log.err" | Out-Host
    Assert "the test passed as a standard user: $Test" { $process.ExitCode -eq 0 }
}

# CI images have these already. Without them the test starts like a fresh server.
function Remove-Preinstalled {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys | Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match '^(Git|PowerShell 7-x64|Microsoft Azure CLI.*)$' } | ForEach-Object {
        Write-Host "Removing $($_.DisplayName) $($_.DisplayVersion) from the CI image"
        if ($_.PSChildName -like '{*}') {
            Start-Process msiexec.exe -ArgumentList "/x $($_.PSChildName) /qn /norestart" -Wait
        } else {
            Start-Process $_.UninstallString.Trim('"') -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait
        }
    }
}

if ($AsUser) {
    # Start-Process leaves the working folder here. A real sign-in sets the home folder.
    $env:HOMEDRIVE = Split-Path -Qualifier $env:USERPROFILE
    $env:HOMEPATH = Split-Path -NoQualifier $env:USERPROFILE
}
switch ($AsUser) {
    'OnlyMe' { Test-CurrentUser; exit $failures }
    'AfterAllUsers' { Test-AfterAllUsers; exit $failures }
}

# A copy, because a standard user cannot read the checkout
$copy = "$env:SystemDrive\dotfiles-test"
Copy-Item $repo $copy -Recurse
Remove-Preinstalled
Invoke-AsUser dotfilestest OnlyMe
Test-AllUsers
if ($failures) { Write-Host "$failures checks failed"; exit 1 }
