# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- chezmoi-based layout with `workstation`, `server` and `container` profiles
- Shared Bash and Zsh environment, aliases and functions
- PowerShell profile with matching aliases
- Configuration for Git, Starship, tmux, Rio, WezTerm, mise and atuin
- `install.sh` with profile detection, dry run and backup of existing files
- `windows/install.ps1` for the Windows side of WSL2
- Package lists for Homebrew, dnf and apt
- Lint and profile tests, plus pre-commit hooks (gitleaks, shellcheck, shfmt)
- GitHub Actions workflow: lint, secret scan and profile tests on Ubuntu, Debian, Rocky Linux and macOS
- `--lint` and `--profiles` options for `tests/test.sh`
- `windows/install.ps1` sets the Nerd Font in Windows Terminal and backs up its settings first
- `windows/install.ps1` installs for the current user without administrator rights, or the programs and the font for all users, without any settings
- `windows/install.ps1` shows what each choice installs, and has `-Scope`, `-NoPackages`, `-DryRun` and `-Uninstall`
- Azure CLI and Git on Windows, including the Git settings and aliases
- Windows tests on Windows Server 2022 and 2025, and PSScriptAnalyzer
- `install.sh` shows what each profile installs, sets up and leaves out, and asks for one
- `install.sh --no-root` skips only what needs root
- Azure CLI in every profile, with Tab completion and without telemetry
- Neovim on workstations: LazyVim with pinned plugins and language support, including Bicep, ARM templates and PowerShell
- DiffBandit in Neovim, and as the tool for `git mergetool` and `git difftool` on workstations
- `tests/test-nvim.sh`, which CI runs on Ubuntu and macOS
- `install.sh` installs a C compiler on Linux workstations that have none
- Secrets on workstations with age and sops: `secrets.sh` creates, restores and replaces the key and edits tokens, `with-secrets` passes them to one command
- Encrypted files are skipped where the key is missing
- A gitleaks rule for age keys, a check that encrypted files hold no plain text, and `tests/test-secrets.sh`
- Cloud tools on workstations: Bicep, tflint and hadolint through mise, Ansible and ansible-lint through Homebrew
- `install.sh` installs Docker with Compose and Buildx on Ubuntu, Debian and macOS (with Colima), unless Docker is already there
- `az` uses the same Bicep as the shell, and Tab completes `terraform` and `tf`
- Terraform no longer checks for updates at HashiCorp
- `tests/test-cloud.sh` and `tests/test-docker.sh`, which CI runs
- Optional Claude Code and GitHub Copilot on workstations and for one Windows user, off by default: a question, `--ai` and `-Ai` offer none, one or both
- Claude Code without telemetry, and with rules against reading keys, `.env` files and Terraform state
- Copilot without telemetry; in Neovim it is off at every start, and never gets secret files, also behind linked folders

### Changed

- Rio replaces WezTerm on Windows and Linux; macOS keeps WezTerm for now
- `install.sh` installs Rio on Linux desktops, from a pinned package checked by SHA-256
- `windows/install.ps1` uses Scoop or pinned installers instead of winget, which Windows Server 2022 and older do not have
- Git settings without personal data moved to `~/.config/git/common`, which the Git configuration includes
- Profile detection only makes a suggestion, and a rerun suggests the last choice

### Fixed

- `chezmoi diff` and `chezmoi apply` work after installation: the config now stores the path of the clone
- `install.sh` also backs up existing files in `~/.config/shell`
- The terminal on Windows finds versioned distributions such as `Ubuntu-26.04`
- README shows a Windows install command that works with the default execution policy
- Linux machines without a desktop are detected as `server` instead of `workstation`
- The `server` profile installs Starship into `~/.local/bin`
- The `container` profile no longer gets the tmux and Starship configuration
- `install.sh --dry-run` no longer installs chezmoi into `~/.local/bin`
- The `server` and `container` profiles install `curl`, which the installer needs
- `install.sh` also backs up an existing `~/.config/git/common`
- In WSL, `install.sh` no longer takes Windows programs, such as the Azure CLI, for installed Linux ones
- A first start of Neovim installs the plugin versions from `lazy-lock.json`, not the newest ones
- `tests/test.sh` no longer hangs in a shell that uses these dotfiles, shows progress and stops after a time limit
- `install.sh --dry-run` uses the saved Git name and email and no longer shows them as removed
- README and `install.sh` say that the language servers of Neovim install when the first file is opened
- The Java language server comes from Homebrew, because the download of Mason no longer exists
- Neovim supports Lombok in Java projects. `install.sh` downloads the version pinned in `packages/lombok.sha256`
- The Java language server starts when `JAVA_HOME` points to Java 21, as it does with mise
- `install.sh` stops early if there is too little free space or the disk fails, and no longer ends with success if programs failed
