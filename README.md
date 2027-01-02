# dotfiles

Cross-platform dotfiles for macOS, WSL2, Ubuntu/Debian, RHEL-based distributions and dev containers, supporting both Bash and Zsh.

Configuration is managed with [chezmoi](https://www.chezmoi.io/). A single install script suggests a profile, and you choose:

- **workstation**: full toolset via Homebrew, cloud tools, Docker, Neovim with language support, terminal and font setup
- **server**: lean shell, Git, tmux and prompt configuration, usable without root
- **container**: minimal shell and Git setup, always used inside containers

Every profile includes the Azure CLI.

Existing dotfiles are backed up before they are replaced.

**Roadmap:** opt-in AI assistance.

## Installation

```sh
git clone https://github.com/tokitaari/dotfiles.git ~/dotfiles && cd ~/dotfiles
./install.sh --dry-run        # preview first
./install.sh                  # shows what each profile installs and asks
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

- Both install Git, PowerShell 7, Starship, Azure CLI, [Rio](https://rioterm.com) and the JetBrainsMono Nerd Font. Programs that are already there are skipped.
- `-NoPackages` sets up your settings only. `-Uninstall -Scope <scope>` removes what the script installed and restores the files it replaced.
- After `-Scope AllUsers`, run `-Scope CurrentUser` in a normal window for your own settings. It skips the programs that are already there. Other users can do the same, or keep the defaults of the programs.
- Set your Git name and email with `git config --global user.name` and `user.email`. Line endings keep the default of Git for Windows.
- All users get PowerShell 7.6 LTS, because newer versions have no installer for the whole machine.
- x64 only for all users. Windows 10 1809 or Windows Server 2019 is the minimum for the font without administrator rights.

On a terminal server, WSL is usually missing, so there is no Bash, Zsh or tmux. Two company policies can get in the way, and the script does not work around them:

- A Group Policy for the execution policy overrides the bypass above.
- AppLocker or App Control can block scripts, or programs in your user folder. Use `-NoPackages`, or ask the administrator to install for all users.

Rio opens the `Ubuntu` WSL distribution, the newest `Ubuntu-XX.YY` if there is none, or PowerShell 7 without either.
The script writes this into `%LOCALAPPDATA%\rio\config.toml`, so run it again after adding a distribution.

Other users start with Rio's own font. For the Nerd Font, they add this to the same file in their account:

```toml
[fonts]
family = "JetBrainsMono Nerd Font"
```

If Rio crashes at startup, set the environment variable `WGPU_BACKEND` to `dx12`. If it is slow on a machine without a
graphics card, add `use-cpu = true` below a `[renderer]` line in `config.toml`. This mode is experimental and shows no images.

The script also sets the Nerd Font in Windows Terminal, unless one is set already, and keeps a backup as `settings.json.bak-<timestamp>`.

### Profiles on Linux and macOS

| Profile | Packages | Configuration |
|---|---|---|
| `workstation` | Homebrew (`packages/Brewfile`), Docker, Azure CLI | everything |
| `server` | dnf/apt (`packages/server.txt`), Starship, Azure CLI | shell, Git, tmux, prompt |
| `container` | dnf/apt (`packages/container.txt`), Azure CLI | shell, Git |

The script suggests your last choice. On the first run it suggests `server` on RHEL-based distributions and on Linux
without a desktop, and `workstation` everywhere else, including macOS and Ubuntu on WSL2.
`--profile` skips the question. Without a terminal, such as in CI, the script uses the suggestion.

The terminal is Rio on Linux and Windows, and WezTerm on macOS. On Linux, a `workstation` with a desktop gets the Rio
package from `packages/rio-linux.sha256`, which needs `sudo` and glibc 2.35 (not Rocky Linux 9). It matches the running
session, Wayland or X11. WSL uses the terminal on the Windows side. An existing WezTerm is not removed.

| Option | Effect |
|---|---|
| `--no-root` | skips what needs root: the system packages, Docker on Linux, and Homebrew if it is missing |
| `--no-packages` | sets up the configuration only and installs nothing but chezmoi |

chezmoi, and Starship and the Azure CLI if they are missing, are installed into `~/.local` without root.

The Azure CLI comes from PyPI through [uv](https://docs.astral.sh/uv/). It takes about 450 MB, and 100 MB more
if the system has no Python from 3.10 to 3.14. Microsoft's documentation does not mention this route.
Sign in with `az login`. To update it:

```sh
uv pip install --python ~/.local/share/azure-cli --prerelease allow --upgrade azure-cli
```

Existing files are copied to `~/.dotfiles-backup/<timestamp>/`.
chezmoi remembers the path of this clone. If you move it, run `./install.sh --no-packages` again.
Personal settings that should not be versioned belong in `~/.config/shell/local.sh`.

## Neovim

Workstations get [LazyVim](https://www.lazyvim.org/). Other profiles keep plain Neovim. An existing `~/.config/nvim` is moved to the backup folder.

1. Run `mise install`, and open a new shell. The language servers need Node.js, .NET, Java and, for PowerShell scripts, `pwsh`.
2. Start `nvim`. It installs the plugins, then the language servers in the background. `:Mason` shows the progress.

| Languages | Source |
|---|---|
| TypeScript/React, Python, Java, Lua, Ansible, YAML, JSON, Terraform, Docker, Markdown | LazyVim |
| C#, Bash, PowerShell, Bicep | `lua/plugins/languages.lua` |

For Azure, Bicep files have completion, and ARM templates are checked against the schema named in their `$schema`.
There is no editor completion for `az` options. Use Tab in the shell.

[DiffBandit](https://github.com/CoreyKaylor/diffbandit.nvim) shows all changes with `<leader>gv` (Space, g, v).
It is also the tool behind `git mergetool` and `git difftool`. In a conflict, `>>`, `<<` and `gb` take your side, the other side or both,
and `:w` resolves it.

Plugin versions are pinned in `lazy-lock.json`, language servers are not. To update the plugins, run `:Lazy update` in Neovim, then
`chezmoi re-add ~/.config/nvim/lazy-lock.json`, and commit the file.

## Cloud tools

On workstations, in addition to the Azure CLI:

| Tool | Installed by |
|---|---|
| Terraform, tflint, Bicep, hadolint | `mise install`, in the versions of `~/.config/mise/config.toml` |
| Ansible, ansible-lint | Homebrew |
| Docker, Compose, Buildx | `install.sh`: system packages on Ubuntu and Debian, Homebrew with [Colima](https://github.com/abiosoft/colima) on macOS |

- A project can pin its own versions in `mise.toml`.
- In a terminal, `az` uses the Bicep from mise. Without it, and in scripts, `az` keeps its own copy.
- Terraform does not contact HashiCorp for update checks. It still downloads providers from their registry.
- For Azure rules in tflint, add the [azurerm ruleset](https://github.com/terraform-linters/tflint-ruleset-azurerm) to the
  `.tflint.hcl` of a project and run `tflint --init`.

An existing Docker, including Docker Desktop, is left alone.

- **macOS:** start the engine with `colima start`.
- **Linux and WSL2:** use `sudo docker`. To leave out `sudo`, run `sudo usermod -aG docker "$USER"` and sign in again.
  Every program you run can then become root, so this is your decision.
- **WSL2:** the engine starts by itself if systemd is on, which is the default for Ubuntu. Otherwise, run `sudo service docker start`.
- **RHEL-based and Fedora:** not installed. Follow [Docker's instructions](https://docs.docker.com/engine/install/).
- **Debian 12:** has no current Compose package. The script says so.

## Secrets

Workstations can keep secrets in this repository, encrypted with [age](https://age-encryption.org) and [sops](https://getsops.io).
Without the key, encrypted files are skipped and everything else works. Servers, containers and the Windows side never get them.

| Step | Command |
|---|---|
| Create your key, once | `./secrets.sh new-key`, then commit `home/.age-recipient` |
| Enter it on another workstation | `./secrets.sh restore-key`, then `chezmoi apply` |
| Edit tokens | `./secrets.sh edit`, one `NAME: value` per line |
| Use tokens in one command | `with-secrets terraform plan` |
| Encrypt a whole file | `chezmoi add --encrypt ~/.npmrc` |
| Save later changes to that file | `chezmoi re-add ~/.npmrc` |
| Replace the key | `./secrets.sh replace-key`, then `restore-key` on the other workstations |

- The key is in `~/.config/sops/age/keys.txt`. **Keep a copy in your password manager.** Without it, a lost key means lost secrets.
- Tokens stay encrypted on disk. Their names are readable, and so are the names of encrypted files.
- Files from `chezmoi add --encrypt` are plain text in your home folder, because programs must read them. So is the backup
  that `install.sh` makes before it replaces a different version of such a file.
- Old commits keep old versions. If the key leaks, `replace-key` is not enough: replace every token and password too.
- `chezmoi diff` leaves encrypted files out, so it does not print them. `chezmoi status` lists them.
- In a fork, delete `home/.age-recipient`, `home/dot_config/secrets` and all `encrypted_*` files before `new-key`.

## Maintenance

```sh
chezmoi diff        # show differences
chezmoi apply       # apply them
prek install        # enable Git hooks
./tests/test.sh     # lint and profile tests (--lint, --secrets or --profiles for one part)
```

Every push runs the same tests on Ubuntu, Debian, Rocky Linux and macOS, plus a gitleaks scan of the full history
(see [ci.yml](.github/workflows/ci.yml)). Package installation is covered for the
`server` profile on Debian, Rocky Linux and macOS only. `tests/test-nvim.sh` installs the Neovim plugins and opens
one file per language, on Ubuntu and macOS. `tests/test-secrets.sh` creates, uses, restores and replaces a throwaway key
in a copy of the repository, also on both. `tests/test-cloud.sh` checks one small Terraform, Bicep, Ansible and Docker file,
also on both, and deploys nothing. `tests/test-docker.sh` installs Docker on Debian and macOS, without starting it.
`tests/test-windows.ps1` installs, checks and uninstalls both
Windows scopes on Windows Server 2022 and 2025, in CI only, because it changes the whole machine.

See [CHANGELOG.md](CHANGELOG.md) for the history of changes.
