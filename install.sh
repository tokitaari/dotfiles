#!/usr/bin/env bash
# Must also run with the macOS system Bash 3.2.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE=""
AI=""
PACKAGES=1
ROOT=1
DRY_RUN=0

usage() {
  cat <<EOF
Usage: ./install.sh [--profile workstation|server|container] [--ai <tools>] [--no-root | --no-packages] [--dry-run]
  --profile      skip the question; without a terminal, the last or detected profile is used
  --ai           none, claude, copilot, or claude,copilot; skips the question, workstations only
  --no-root      skip everything that needs root, install the rest into ~/.local
  --no-packages  configuration only, install nothing but chezmoi
  --dry-run      show the changes, install and change nothing
EOF
}

log() { printf '==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() {
  printf 'ERROR: %s\n' "$*" >&2; exit 1
}
has() { command -v "$1" >/dev/null 2>&1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      [ $# -ge 2 ] || die "--profile requires a value"
      PROFILE="$2"; shift 2
      ;;
    --ai)
      [ $# -ge 2 ] || die "--ai requires a value"
      case "$2" in
        none | claude | copilot | claude,copilot) AI="$2" ;;
        copilot,claude) AI=claude,copilot ;;
        *) die "Unknown value for --ai: $2 (none, claude, copilot, or claude,copilot)" ;;
      esac
      shift 2
      ;;
    --no-packages)
      PACKAGES=0; shift
      ;;
    --no-root)
      ROOT=0; shift
      ;;
    --dry-run)
      DRY_RUN=1; shift
      ;;
    -h | --help)
      usage; exit 0
      ;;
    *) die "Unknown option: $1" ;;
  esac
done

detect_profile() {
  if [ -f /.dockerenv ] || [ -f /run/.containerenv ] || [ -n "${REMOTE_CONTAINERS:-}" ] || [ -n "${CODESPACES:-}" ]; then
    echo container
  elif [ -r /etc/os-release ] && grep -Eq '^ID="?(rhel|rocky|almalinux|centos)"?$' /etc/os-release; then
    echo server
  elif [ "$(uname -s)" = Linux ] && ! is_wsl && ! has_desktop; then
    echo server
  else
    echo workstation
  fi
}

# Display managers offer the installed desktops from these directories.
# The systemd default target is no help: Ubuntu Server also uses graphical.target.
has_desktop() {
  local f
  for f in /usr/share/xsessions/*.desktop /usr/share/wayland-sessions/*.desktop; do
    if [ -e "$f" ]; then return 0; fi
  done
  return 1
}

is_wsl() { grep -qi microsoft /proc/version 2>/dev/null; }

# WSL adds the Windows folders to PATH. Programs there, such as az, are no replacement for the Linux ones.
without_windows() { printf '%s\n' "$1" | tr ':' '\n' | grep -v '^/mnt/[a-zA-Z]\(/\|$\)' | paste -s -d : -; }
if is_wsl; then PATH="$(without_windows "$PATH")"; fi

# The choice of the last run, stored by chezmoi
last_profile() {
  local f="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml" p
  [ -r "$f" ] || return 1
  p="$(sed -n 's/^ *profile = "\(.*\)"$/\1/p' "$f")"
  case "$p" in
    workstation | server) echo "$p" ;;
    *) return 1 ;;
  esac
}

# The same for the AI tools
last_ai() {
  local f="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml" a=""
  if [ -r "$f" ]; then a="$(sed -n 's/^ *ai = "\(.*\)"$/\1/p' "$f")"; fi
  case "$a" in
    claude | copilot | claude,copilot) echo "$a" ;;
    *) echo none ;;
  esac
}

detect_reason() {
  if [ "$(uname -s)" = Darwin ]; then
    echo macOS
  elif [ "$1" = server ]; then
    if has_desktop || is_wsl; then echo "RHEL-based"; else echo "no desktop found"; fi
  elif is_wsl; then
    echo WSL
  else
    echo "desktop found"
  fi
}

# What a profile installs, sets up and leaves out, with the current options
describe_profile() {
  local installs="" sets="shell, Git" out=""
  case "$1" in
    workstation)
      if [ "$ROOT" -eq 1 ] || find_brew >/dev/null; then
        installs="Homebrew tools (packages/Brewfile), "
      else
        out="Homebrew tools (--no-root), "
      fi
      if is_wsl; then
        out="${out}terminal and font (see windows/install.ps1), "
      elif [ "$(uname -s)" = Linux ]; then
        installs="${installs}Nerd Font, "
        if [ "$ROOT" -eq 1 ] && has_desktop; then
          installs="${installs}Rio, "
        else
          out="${out}Rio (needs root and a desktop), "
        fi
      fi
      if ! has docker; then
        if [ "$(uname -s)" = Darwin ]; then
          if [ "$ROOT" -eq 1 ] || find_brew >/dev/null; then installs="${installs}Docker with Colima, "; fi
        elif [ "$ROOT" -eq 1 ] && has apt-get; then
          installs="${installs}Docker, "
        else
          out="${out}Docker (needs root and apt), "
        fi
      fi
      installs="${installs}Starship, Azure CLI"
      sets="$sets, tmux, prompt, Neovim (LazyVim), terminal, mise, atuin, PowerShell"
      ;;
    server | container)
      if [ "$ROOT" -eq 1 ]; then
        installs="system packages (packages/$1.txt), "
      else
        out="system packages (--no-root), "
      fi
      out="${out}Homebrew, mise, atuin, Neovim, terminal and PowerShell settings, "
      if [ "$1" = server ]; then
        installs="${installs}Starship, "
        sets="$sets, tmux, prompt"
      else
        out="${out}tmux, prompt, "
      fi
      installs="${installs}Azure CLI"
      ;;
  esac
  if [ "$PACKAGES" -eq 0 ]; then
    installs="nothing (--no-packages)"
  fi
  out="${out%, }"
  printf '     installs:   %s\n     sets up:    %s\n     leaves out: %s\n' "$installs" "$sets" "${out:-nothing}"
}

# Sets PROFILE. Detection only suggests, the user decides.
choose_profile() {
  local detected suggested reason number answer mark p i
  detected="$(detect_profile)"
  if [ "$detected" = container ]; then
    PROFILE=container; return 0
  fi
  if suggested="$(last_profile)"; then
    reason="last choice"
  else
    suggested="$detected"
    reason="$(detect_reason "$detected")"
  fi
  if [ ! -t 0 ]; then
    PROFILE="$suggested"; return 0
  fi
  number=1
  echo "Profile for this machine:"
  i=0
  for p in workstation server; do
    i=$((i + 1))
    mark=""
    if [ "$p" = "$suggested" ]; then
      number=$i
      mark="  (suggested: $reason)"
    fi
    printf '  %s) %s%s\n' "$i" "$p" "$mark"
    describe_profile "$p"
  done
  while [ -z "$PROFILE" ]; do
    printf 'Choice [%s]: ' "$number"
    read -r answer || die "No profile chosen"
    case "${answer:-$number}" in
      1 | workstation) PROFILE=workstation ;;
      2 | server) PROFILE=server ;;
      *) echo "Please enter 1 or 2." ;;
    esac
  done
}

# Sets AI. Off unless the user picks something, here or in an earlier run.
choose_ai() {
  local last number=1 answer
  if [ "$PROFILE" != workstation ]; then
    case "$AI" in
      '' | none) AI=none ;;
      *) die "--ai is for the workstation profile only" ;;
    esac
    return 0
  fi
  [ -z "$AI" ] || return 0
  last="$(last_ai)"
  if [ ! -t 0 ]; then
    AI="$last"; return 0
  fi
  case "$last" in
    claude) number=2 ;;
    copilot) number=3 ;;
    claude,copilot) number=4 ;;
  esac
  cat <<'EOF'
AI assistance, optional. It sends code to the provider, see "AI assistance" in the README:
  1) none
  2) Claude Code
  3) GitHub Copilot
  4) both
EOF
  while [ -z "$AI" ]; do
    printf 'Choice [%s]: ' "$number"
    read -r answer || die "No AI choice made"
    case "${answer:-$number}" in
      1 | none) AI=none ;;
      2 | claude) AI=claude ;;
      3 | copilot) AI=copilot ;;
      4 | both) AI=claude,copilot ;;
      *) echo "Please enter a number from 1 to 4." ;;
    esac
  done
}

has_ai() {
  case ",$AI," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

run_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif has sudo; then
    sudo "$@"
  else
    return 1
  fi
}

install_native() {
  local list="$REPO_DIR/packages/$1.txt" pm pkg
  [ "$ROOT" -eq 1 ] || return 0
  if has dnf; then
    pm=dnf
  elif has apt-get; then
    pm=apt-get
  else
    warn "No dnf/apt found, skipping packages"; return 0
  fi
  if ! run_root true; then
    warn "No root/sudo, skipping packages"
    return 0
  fi
  if [ "$pm" = apt-get ]; then run_root apt-get update -q; fi
  while read -r pkg; do
    case "$pkg" in
      '' | '#'*) continue ;;
      # RHEL images ship curl-minimal, which conflicts with curl
      curl) if has curl; then continue; fi ;;
    esac
    # One by one, so a missing package does not abort everything
    run_root "$pm" install -y -q "$pkg" </dev/null || warn "Not installed: $pkg"
  done <"$list"
}

find_brew() {
  local b
  for b in brew /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
    if has "$b"; then
      command -v "$b"; return 0
    fi
  done
  return 1
}

install_homebrew() {
  local brew script
  if ! brew="$(find_brew)"; then
    if [ "$ROOT" -eq 0 ]; then
      warn "Homebrew is missing and its installer needs root, skipping its packages"
      return 0
    fi
    log "Installing Homebrew (official installer, may ask for sudo)"
    script="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    /bin/bash -c "$script"
    brew="$(find_brew)" || die "Homebrew not found"
  fi
  eval "$("$brew" shellenv)"
  "$brew" bundle --file="$REPO_DIR/packages/Brewfile" || warn "Some packages failed to install"
}

# Homebrew checks the SHA-256 of both. An existing installation stays as it is.
install_ai() {
  local brew tool cask
  for tool in claude copilot; do
    if ! has_ai "$tool" || has "$tool"; then continue; fi
    case "$tool" in
      claude) cask=claude-code ;;
      copilot) cask=copilot-cli ;;
    esac
    if ! brew="$(find_brew)"; then
      warn "Homebrew is missing, skipping $cask"; continue
    fi
    log "Installing $cask"
    "$brew" install --cask "$cask" || warn "Could not install $cask"
  done
}

# Neovim compiles its syntax parsers. On macOS, Homebrew brings the compiler.
install_compiler() {
  if has cc; then return 0; fi
  if [ "$ROOT" -eq 1 ]; then
    if has apt-get; then
      run_root apt-get install -y -q build-essential </dev/null || true
    elif has dnf; then
      run_root dnf install -y -q gcc </dev/null || true
    fi
  fi
  has cc || warn "No C compiler, so Neovim cannot build its syntax parsers"
}

# Lombok for the Java language server of Neovim. Pinned in packages/lombok.sha256.
install_lombok() {
  local sum name version file="$HOME/.local/share/lombok/lombok.jar" check=(sha256sum) tmp
  # Older versions of macOS have no sha256sum
  if ! has sha256sum; then check=(shasum -a 256); fi
  read -r sum name <"$REPO_DIR/packages/lombok.sha256"
  if [ -f "$file" ] && echo "$sum  $file" | "${check[@]}" -c - >/dev/null 2>&1; then return 0; fi
  log "Installing Lombok for Neovim"
  tmp="$(mktemp -d)"
  version="${name#lombok-}"
  if curl -fsSL --retry 3 -o "$tmp/$name" "https://repo1.maven.org/maven2/org/projectlombok/lombok/${version%.jar}/$name" &&
    echo "$sum  $tmp/$name" | "${check[@]}" -c - >/dev/null; then
    mkdir -p "${file%/*}"
    mv "$tmp/$name" "$file"
  else
    warn "Could not download Lombok, or its checksum is wrong"
  fi
  rm -rf "$tmp"
}

# An existing Docker, Docker Desktop included, stays as it is
install_docker() {
  local brew pkg version
  if has docker; then return 0; fi
  if [ "$(uname -s)" = Darwin ]; then
    brew="$(find_brew)" || return 0
    log "Installing Docker and Colima"
    if ! "$brew" install colima docker docker-buildx docker-compose; then
      warn "Could not install Docker"; return 0
    fi
    # Docker does not search Homebrew's folder for its plugins
    mkdir -p "$HOME/.docker/cli-plugins"
    for pkg in docker-buildx docker-compose; do
      if [ ! -e "$HOME/.docker/cli-plugins/$pkg" ]; then
        ln -sf "$("$brew" --prefix)/lib/docker/cli-plugins/$pkg" "$HOME/.docker/cli-plugins/$pkg"
      fi
    done
    return 0
  fi
  if ! has apt-get; then
    warn "Docker needs an extra package source on this distribution, skipping it"; return 0
  fi
  if [ "$ROOT" -eq 0 ] || ! run_root true; then
    warn "No root/sudo, skipping Docker"; return 0
  fi
  log "Installing Docker"
  run_root apt-get update -q || warn "Could not update the package lists"
  # Debian has the client in docker-cli and Compose in docker-compose
  for pkg in docker.io docker-cli docker-buildx docker-compose-v2 docker-compose; do
    if [ "$pkg" = docker-compose ] && docker compose version >/dev/null 2>&1; then continue; fi
    version="$(LC_ALL=C apt-cache policy "$pkg" | sed -n 's/^ *Candidate: //p')"
    case "$pkg $version" in
      # Compose 1 of Debian 12 is no "docker compose"
      *' ' | *' (none)' | 'docker-compose 1.'*) continue ;;
    esac
    run_root apt-get install -y -q "$pkg" </dev/null || warn "Not installed: $pkg"
  done
  if ! has docker; then
    warn "Could not install Docker"
  elif ! docker compose version >/dev/null 2>&1; then
    warn "This distribution has no current Docker Compose"
  fi
}

# Linux with its own GUI only. macOS: cask, Windows/WSL: windows/install.ps1
install_linux_font() {
  local dir="$HOME/.local/share/fonts/JetBrainsMonoNerd" tmp
  [ -d "$dir" ] && return 0
  has unzip || {
    warn "unzip is missing, skipping font"; return 0
  }
  tmp="$(mktemp -d)"
  if curl -fsSL -o "$tmp/font.zip" https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip; then
    mkdir -p "$dir"
    unzip -q "$tmp/font.zip" '*.ttf' -d "$dir"
    if has fc-cache; then fc-cache -f "$dir"; fi
  else
    warn "Could not download font"
  fi
  rm -rf "$tmp"
}

# Pinned in packages/rio-linux.sha256. Skipped if this version or a newer one is there.
install_linux_rio() {
  local list="$REPO_DIR/packages/rio-linux.sha256" session=x11 suffix file version tmp
  # The Wayland build does not start in an X11 session
  if [ "${XDG_SESSION_TYPE:-}" = wayland ]; then session=wayland; fi
  if has dnf; then
    suffix="$(uname -m)_$session.rpm"
  elif has apt-get; then
    suffix="$(dpkg --print-architecture)_$session.deb"
  else
    warn "No dnf/apt found, skipping Rio"; return 0
  fi
  file="$(awk -v s="$suffix" 'substr($2, length($2) - length(s) + 1) == s { print $2 }' "$list")"
  if [ -z "$file" ]; then
    warn "No Rio package for $suffix"; return 0
  fi
  version="$(printf '%s' "$file" | sed 's/^rioterm[-_]\([0-9.]*\).*/\1/')"
  if has rio && at_least "$(rio --version | awk '{ print $2 }')" "$version"; then return 0; fi
  # The packages do not declare this. Rocky Linux 9 has 2.34.
  if ! at_least "$(getconf GNU_LIBC_VERSION | awk '{ print $2 }')" 2.35; then
    warn "This distribution is too old for Rio, which needs glibc 2.35"; return 0
  fi
  if [ "$ROOT" -eq 0 ] || ! run_root true; then
    warn "No root/sudo, skipping Rio"; return 0
  fi
  log "Installing Rio $version"
  tmp="$(mktemp -d)"
  if curl -fsSL -o "$tmp/$file" "https://github.com/raphamorim/rio/releases/download/v$version/$file" &&
    (cd "$tmp" && grep -F "  $file" "$list" | sha256sum -c --quiet -); then
    # Rio needs libxkbcommon-x11 under X11, which its packages do not declare either
    if has dnf; then
      run_root dnf install -y -q "$tmp/$file" libxkbcommon-x11 </dev/null || warn "Could not install Rio"
    else
      chmod 755 "$tmp" # apt reads the file as its own user
      run_root apt-get update -q
      run_root apt-get install -y -q "$tmp/$file" libxkbcommon-x11-0 </dev/null || warn "Could not install Rio"
    fi
  else
    warn "Could not download Rio, or its checksum is wrong"
  fi
  rm -rf "$tmp"
}

# True if version $1 is $2 or newer
at_least() { [ "$(printf '%s\n' "$1" "$2" | sort -V | tail -n 1)" = "$1" ]; }

# Without Homebrew. Older distributions do not package starship
install_starship() {
  local script
  if has starship || [ -x "$HOME/.local/bin/starship" ]; then return 0; fi
  log "Installing starship into ~/.local/bin"
  mkdir -p "$HOME/.local/bin"
  if ! script="$(curl -fsSL https://starship.rs/install.sh)" ||
    ! sh -c "$script" -- --yes --bin-dir "$HOME/.local/bin" >/dev/null; then
    warn "Could not install starship, keeping the default prompt"
  fi
}

# uv needs no root, and works where Microsoft has no packages
install_azure_cli() {
  local dir="$HOME/.local/share/azure-cli" script
  PATH="$HOME/.local/bin:$PATH"
  has az && return 0
  log "Installing Azure CLI into ~/.local (about 450 MB)"
  mkdir -p "$HOME/.local/bin"
  if ! has uv; then
    if ! script="$(curl -fsSL https://astral.sh/uv/install.sh)" ||
      ! UV_INSTALL_DIR="$HOME/.local/bin" UV_NO_MODIFY_PATH=1 sh -c "$script" >/dev/null; then
      warn "Could not install uv, skipping Azure CLI"
      return 0
    fi
  fi
  # uv downloads its own Python if the system has none in this range
  # Azure CLI depends on pre-releases. Without them, uv falls back to a version from 2019.
  if ! uv venv --quiet --clear --python '>=3.10,<3.15' "$dir" ||
    ! uv --no-cache pip install --quiet --python "$dir" --prerelease allow 'azure-cli>=2.94' ||
    ! "$dir/bin/register-python-argcomplete" az >"$dir/az.completion.sh"; then
    warn "Could not install Azure CLI"
    return 0
  fi
  # Not "uv tool install": the az script from PyPI runs the first python in PATH
  cat >"$HOME/.local/bin/az" <<'EOF'
#!/bin/sh
exec "$HOME/.local/share/azure-cli/bin/python" -I -m azure.cli "$@"
EOF
  chmod +x "$HOME/.local/bin/az"
}

# $1: directory to install into if chezmoi is missing
ensure_chezmoi() {
  PATH="$HOME/.local/bin:$PATH"
  has chezmoi && return 0
  log "Installing chezmoi into $1"
  has curl || die "curl is missing"
  local script
  script="$(curl -fsSL https://get.chezmoi.io)"
  sh -c "$script" -- -b "$1"
  PATH="$1:$PATH"
}

# Back up existing files that chezmoi would replace
backup() {
  local dest f
  dest="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
  for f in .bashrc .bash_profile .zshrc .zprofile .config/git/config .config/git/common .config/git/ignore \
    .config/shell/env.sh .config/shell/aliases.sh .config/shell/functions.sh .config/shell/cloud.sh \
    .config/starship.toml .config/tmux/tmux.conf .config/rio/config.toml .config/wezterm/wezterm.lua \
    .config/mise/config.toml .config/atuin/config.toml .config/powershell/profile.ps1 .claude/settings.json; do
    if [ -e "$HOME/$f" ]; then
      mkdir -p "$dest/$(dirname "$f")"
      cp -pL "$HOME/$f" "$dest/$f"
    fi
  done
  # Another Neovim setup is moved away, because its plugin files would be loaded too
  f="$HOME/.config/nvim"
  if [ "$PROFILE" = workstation ] && [ -e "$f" ]; then
    mkdir -p "$dest/.config"
    if grep -q 'Managed by chezmoi (dotfiles)' "$f/init.lua" 2>/dev/null; then
      cp -RpL "$f" "$dest/.config/nvim"
    else
      mv "$f" "$dest/.config/nvim"
    fi
  fi
  # Encrypted files, unless they are already up to date: a backup is plain text
  while IFS= read -r f; do
    if [ -f "$HOME/$f" ] && ! chezmoi verify "$HOME/$f"; then
      mkdir -p "$dest/$(dirname "$f")"
      cp -pL "$HOME/$f" "$dest/$f"
    fi
  done < <(chezmoi managed --include encrypted)
  if [ -d "$dest" ]; then log "Backup: $dest"; fi
}

ASKED=0
if [ -z "$PROFILE" ]; then
  choose_profile
  if [ -t 0 ] && [ "$PROFILE" != container ]; then ASKED=1; fi
fi
case "$PROFILE" in
  workstation | server | container) ;;
  *) die "Unknown profile: $PROFILE" ;;
esac
log "Profile: $PROFILE"
if [ "$ASKED" -eq 0 ]; then describe_profile "$PROFILE"; fi
choose_ai
if [ "$PROFILE" = workstation ]; then log "AI assistance: $AI"; fi

if [ "$PACKAGES" -eq 1 ] && [ "$DRY_RUN" -eq 0 ]; then
  case "$PROFILE" in
    workstation)
      install_homebrew
      install_compiler
      install_lombok
      install_docker
      install_ai
      if [ "$(uname -s)" = Linux ] && ! is_wsl; then
        install_linux_font
        if has_desktop; then install_linux_rio; fi
      fi
      ;;
    *) install_native "$PROFILE" ;;
  esac
  if [ "$PROFILE" != container ]; then install_starship; fi
  install_azure_cli
fi

export DOTFILES_PROFILE="$PROFILE" DOTFILES_AI="$AI"

if [ "$DRY_RUN" -eq 1 ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  ensure_chezmoi "$tmp/bin"
  # Start from the saved answers, such as the Git name, like a real run does
  saved="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml"
  if [ -f "$saved" ]; then cp "$saved" "$tmp/chezmoi.toml"; fi
  chezmoi --source "$REPO_DIR" --config "$tmp/chezmoi.toml" --persistent-state "$tmp/state.boltdb" \
    init --promptDefaults
  chezmoi --source "$REPO_DIR" --config "$tmp/chezmoi.toml" --persistent-state "$tmp/state.boltdb" diff
  exit 0
fi

ensure_chezmoi "$HOME/.local/bin"
if [ -t 0 ]; then
  chezmoi init --source "$REPO_DIR"
  backup
  chezmoi apply
else
  chezmoi init --source "$REPO_DIR" --promptDefaults --force
  backup
  chezmoi apply --force
fi

log "Done. Start a new shell: exec \$SHELL -l"
if [ "$PROFILE" = workstation ]; then
  log "Install runtimes and cloud tools: mise install. Then start nvim, which installs its plugins, and open a file, which installs the language servers."
  if [ "$AI" != none ]; then log "Sign in to the AI tools yourself, see \"AI assistance\" in the README"; fi
  if is_wsl; then log "On Windows, also run windows/install.ps1"; fi
fi
