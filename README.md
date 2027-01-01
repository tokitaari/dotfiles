# dotfiles

Cross-platform dotfiles for macOS, WSL2, Ubuntu/Debian, RHEL-based distributions and dev containers, supporting both Bash and Zsh.

Configuration is managed with [chezmoi](https://www.chezmoi.io/). A single install script detects one of three profiles:

- **workstation**: full toolset via Homebrew, terminal and font setup
- **server**: lean shell, Git, tmux and prompt configuration, usable without root
- **container**: minimal shell and Git setup

Existing dotfiles are backed up before they are replaced.

**Roadmap:** Neovim (LazyVim) with language support and DiffBandit, cloud tooling, secrets management and opt-in AI assistance.

## Installation

```sh
git clone https://github.com/tokitaari/dotfiles.git ~/dotfiles && cd ~/dotfiles
./install.sh --dry-run        # preview first
./install.sh                  # profile is auto-detected
```

### Windows

Run this in PowerShell, for the Windows side of WSL2 or for a Windows machine without WSL. The bypass applies to this one run only:

```powershell
cd \\wsl.localhost\<distribution>\home\<user>\dotfiles   # or a clone on Windows
powershell -ExecutionPolicy Bypass -File .\windows\install.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\windows\install.ps1
```

The script shows what each choice installs and asks for one. `-Scope` skips the question:

| | `-Scope CurrentUser` (suggested) | `-Scope AllUsers` |
|---|---|---|
| Rights | standard user | administrator |
| Programs | the latest ones, through [Scoop](https://scoop.sh) in `~\scoop` | pinned installers from `packages/windows.json`, checked by SHA-256 |
| Settings | your own files, with backups as `<file>.bak-<timestamp>` | none, for anyone |

- Both install Git, PowerShell 7, Starship, Azure CLI, WezTerm and the JetBrainsMono Nerd Font. Programs that are already there are skipped.
- `-NoPackages` sets up your settings only. `-Uninstall -Scope <scope>` removes what the script installed and restores the files it replaced.
- After `-Scope AllUsers`, run `-Scope CurrentUser` in a normal window for your own settings. It skips the programs that are already there. Other users can do the same, or keep the defaults of the programs.
- Set your Git name and email with `git config --global user.name` and `user.email`. Line endings keep the default of Git for Windows.
- All users get PowerShell 7.6 LTS, because newer versions have no installer for the whole machine.
- x64 only for all users. Windows 10 1809 or Windows Server 2019 is the minimum for the font without administrator rights.

On a terminal server, WSL is usually missing, so there is no Bash, Zsh or tmux. Two company policies can get in the way, and the script does not work around them:

- A Group Policy for the execution policy overrides the bypass above.
- AppLocker or App Control can block scripts, or programs in your user folder. Use `-NoPackages`, or ask the administrator to install for all users.

With WSL, WezTerm opens the `Ubuntu` distribution, or the newest `Ubuntu-XX.YY` if there is none.
The script also sets the Nerd Font in Windows Terminal, unless one is set already, and keeps a backup as `settings.json.bak-<timestamp>`.

### Profiles on Linux and macOS

| Profile | Packages | Configuration |
|---|---|---|
| `workstation` | Homebrew (`packages/Brewfile`) | everything |
| `server` | dnf/apt (`packages/server.txt`), Starship | shell, Git, tmux, prompt |
| `container` | dnf/apt (`packages/container.txt`) | shell, Git |

Auto-detection picks `container` inside containers, and `server` on RHEL-based distributions and on Linux without a desktop.
Everything else, including macOS and Ubuntu on WSL2, is a `workstation`. Override it with `--profile`.

Without root: `./install.sh --profile server --no-packages`. This skips Starship too.
If the machine has no `sudo`, leave out `--no-packages`: only the system packages are skipped then.
chezmoi and Starship are installed into `~/.local/bin`.

Existing files are copied to `~/.dotfiles-backup/<timestamp>/`.
chezmoi remembers the path of this clone. If you move it, run `./install.sh --no-packages` again.
Personal settings that should not be versioned belong in `~/.config/shell/local.sh`.

## Maintenance

```sh
chezmoi diff        # show differences
chezmoi apply       # apply them
prek install        # enable Git hooks
./tests/test.sh     # lint and profile tests (--lint or --profiles for one part)
```

Every push runs the same tests on Ubuntu, Debian, Rocky Linux and macOS, plus a gitleaks scan of the full history
(see [ci.yml](.github/workflows/ci.yml)). Package installation is covered for the
`server` profile on Debian and Rocky Linux only. `tests/test-windows.ps1` installs, checks and uninstalls both
Windows scopes on Windows Server 2022 and 2025, in CI only, because it changes the whole machine.

See [CHANGELOG.md](CHANGELOG.md) for the history of changes.
