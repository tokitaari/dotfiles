# dotfiles

Cross-platform dotfiles for macOS, WSL2, Ubuntu/Debian, RHEL-based distributions and dev containers, supporting both Bash and Zsh.

Configuration is managed with [chezmoi](https://www.chezmoi.io/). A single install script detects one of three profiles:

- **workstation**: full toolset via Homebrew, terminal and font setup
- **server**: lean shell, Git, tmux and prompt configuration, usable without root (`--no-packages`)
- **container**: minimal shell and Git setup

Existing dotfiles are backed up before they are replaced.

**Roadmap:** Neovim (LazyVim) with language support and DiffBandit, cloud tooling, secrets management and opt-in AI assistance.

## Installation

```sh
git clone https://github.com/tokitaari/dotfiles.git ~/dotfiles && cd ~/dotfiles
./install.sh --dry-run        # preview first
./install.sh                  # profile is auto-detected
```

On WSL2, also run this on the Windows side (PowerShell). The bypass applies to this one run only:

```powershell
cd \\wsl.localhost\<distribution>\home\<user>\dotfiles
powershell -ExecutionPolicy Bypass -File .\windows\install.ps1
```

WezTerm then opens the `Ubuntu` distribution, or the newest `Ubuntu-XX.YY` if there is none.

| Profile | Packages | Configuration |
|---|---|---|
| `workstation` | Homebrew (`packages/Brewfile`) | everything |
| `server` | dnf/apt (`packages/server.txt`) | shell, Git, tmux, prompt |
| `container` | dnf/apt (`packages/container.txt`) | shell, Git |

Without root: `./install.sh --profile server --no-packages`. chezmoi is installed into `~/.local/bin`.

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
(see [ci.yml](.github/workflows/ci.yml)). Package installation and the Windows script are not covered.

See [CHANGELOG.md](CHANGELOG.md) for the history of changes.
