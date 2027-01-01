# Installs, checks and uninstalls both scopes of windows/install.ps1.
# Changes the whole machine, so it runs on throwaway CI machines only.
#Requires -Version 5.1
param([ValidateSet('OnlyMe', 'AfterAllUsers')][string]$AsUser)
$ErrorActionPreference = 'Stop'
if (-not $env:CI -and -not $AsUser) { throw 'This test installs and removes programs for all users. It runs in CI only.' }
$repo = Split-Path -Parent $PSScriptRoot
$powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

function Assert([string]$Name, [bool]$Condition) {
    if (-not $Condition) { throw "FAILED: $Name" }
    Write-Host "ok: $Name"
}

function Invoke-Install {
    & $powershell -NoProfile -ExecutionPolicy Bypass -File "$repo\windows\install.ps1" @args | Out-Host
    $script:code = $LASTEXITCODE
}

# Runs as a standard user, see Invoke-AsUser
function Test-CurrentUser {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    Assert 'this is a standard user' (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
    Assert "HOME belongs to this user: $HOME" ($HOME -like "*$([Environment]::UserName)*")
    # Hides the programs of the CI image, so that Scoop installs all of them
    $env:Path = "$env:SystemRoot\System32;$env:SystemRoot;$env:SystemRoot\System32\WindowsPowerShell\v1.0"
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $config = "$HOME\.config\git\config"

    Invoke-Install -Scope AllUsers
    Assert 'all users is refused without administrator rights' ($code -eq 1 -and -not (Test-Path "$env:ProgramFiles\dotfiles"))

    Invoke-Install -DryRun
    Assert 'a dry run changes nothing' ($code -eq 0 -and -not (Test-Path "$HOME\.config") -and -not (Test-Path "$HOME\scoop"))

    New-Item -ItemType Directory -Force "$HOME\.config\git" | Out-Null
    Set-Content $config "[user]`n`tname = Test"
    Set-Content "$HOME\.config\starship.toml" '# old'
    Invoke-Install -Scope CurrentUser
    Assert 'only me installs without administrator rights' ($code -eq 0)
    foreach ($app in 'git', 'pwsh', 'starship', 'azure-cli', 'wezterm', 'JetBrainsMono-NF') {
        Assert "Scoop installed $app" (Test-Path "$HOME\scoop\apps\$app\current")
    }
    $env:Path = "$HOME\scoop\shims;$HOME\scoop\apps\starship\current;$env:Path"
    Assert 'az starts' ("$(az version)" -match 'azure-cli')
    Assert 'the font is registered' ((Get-Item 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts').GetValueNames() -match 'JetBrainsMonoNerdFont')
    Assert 'Git knows the alias and keeps the name' ((git config alias.lg) -and (git config user.name) -eq 'Test')
    Assert 'the old file has a backup' ((Get-Content "$HOME\.config\starship.toml.bak-*") -eq '# old')
    Assert 'PowerShell 7 loads the profile' ((pwsh -Command '(Get-Command gs).CommandType') -eq 'Function')

    Invoke-Install -Scope CurrentUser
    Assert 'a second run works and makes no new backup' ($code -eq 0 -and @(Get-Item "$HOME\.config\starship.toml.bak-*").Count -eq 1)

    Invoke-Install -Scope CurrentUser -Uninstall
    Assert 'uninstall works' ($code -eq 0 -and -not (Test-Path "$docs\PowerShell\profile.ps1") -and -not (Test-Path "$HOME\scoop\apps\git\current"))
    Assert 'uninstall restores the old files' ((Get-Content "$HOME\.config\starship.toml") -eq '# old' -and (Get-Content $config)[0] -eq '[user]')
}

# Another standard user, after an administrator installed for all users
function Test-AfterAllUsers {
    Assert "HOME belongs to this user: $HOME" ($HOME -like "*$([Environment]::UserName)*")
    $pwsh = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
    foreach ($command in 'git', 'pwsh', 'starship', 'az') {
        Assert "$command is available" ([bool](Get-Command $command -CommandType Application -ErrorAction SilentlyContinue))
    }
    Assert 'Git has no aliases or defaults of ours' (-not (git config alias.lg) -and -not (git config pull.rebase))
    Assert 'PowerShell 7 has no aliases or prompt of ours' ((& $pwsh -Command '[bool](Get-Command gs, mkcd -ErrorAction SilentlyContinue); (Get-Command prompt).Definition -match "starship"') -join ' ' -eq 'False False')
    Assert 'no variable points to our settings' (-not $env:STARSHIP_CONFIG -and -not $env:WEZTERM_CONFIG_FILE)
    Assert 'there are no settings in the home folder' (-not (Test-Path "$HOME\.config"))

    Invoke-Install -Scope CurrentUser
    Assert 'only me works afterwards and installs no program twice' ($code -eq 0 -and -not (Test-Path "$HOME\scoop"))
    Assert 'now this user has the settings' ([bool](git config alias.lg) -and (& $pwsh -Command '(Get-Command gs).CommandType') -eq 'Function')
}

function Test-AllUsers {
    $machineDir = "$env:ProgramFiles\dotfiles"
    $git = "$env:ProgramFiles\Git\cmd\git.exe"
    Invoke-Install -Scope AllUsers -NoPackages
    Assert 'all users without programs is refused' ($code -eq 1)
    Invoke-Install -Scope AllUsers
    Assert 'all users installs' ($code -eq 0)
    foreach ($file in "$env:ProgramFiles\PowerShell\7\pwsh.exe", $git, "$env:ProgramFiles\starship\bin\starship.exe", "$env:ProgramFiles\WezTerm\wezterm-gui.exe",
        "$env:ProgramFiles\Microsoft SDKs\Azure\CLI2\wbin\az.cmd", "$env:windir\Fonts\JetBrainsMonoNerdFont-Regular.ttf") {
        Assert "exists: $file" (Test-Path $file)
    }
    Assert 'only the list of programs is kept' ((Get-ChildItem $machineDir).Name -join ' ' -eq 'install.json')
    Assert 'the administrator gets no settings either' (-not (Test-Path "$env:LOCALAPPDATA\dotfiles"))

    Invoke-AsUser dotfilestest2 AfterAllUsers

    Invoke-Install -Scope AllUsers
    Assert 'a second run works' ($code -eq 0)
    Invoke-Install -Scope AllUsers -Uninstall
    Assert 'uninstall works' ($code -eq 0 -and -not (Test-Path $machineDir) -and -not (Test-Path "$env:ProgramFiles\WezTerm") -and -not (Test-Path "$env:ProgramFiles\starship\bin\starship.exe"))
    Assert 'uninstall keeps Git, which was here before' (Test-Path $git)
}

function Invoke-AsUser([string]$Name, [string]$Test) {
    $password = ConvertTo-SecureString "$([guid]::NewGuid())Aa1!" -AsPlainText -Force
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
    Assert "the test passed as a standard user: $Test" ($process.ExitCode -eq 0)
}

switch ($AsUser) {
    'OnlyMe' { Test-CurrentUser; exit 0 }
    'AfterAllUsers' { Test-AfterAllUsers; exit 0 }
}

# A copy, because a standard user cannot read the checkout
$copy = "$env:SystemDrive\dotfiles-test"
Copy-Item $repo $copy -Recurse
Invoke-AsUser dotfilestest OnlyMe
Test-AllUsers
