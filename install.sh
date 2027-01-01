#!/usr/bin/env bash
# Must also run with the macOS system Bash 3.2.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE=""
PACKAGES=1
DRY_RUN=0

usage() {
  cat <<EOF
Usage: ./install.sh [--profile workstation|server|container] [--no-packages] [--dry-run]
  --profile      default: auto-detected
  --no-packages  configuration only, no package installation (no root needed)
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
    --no-packages)
      PACKAGES=0; shift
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
    log "Installing Homebrew (official installer, may ask for sudo)"
    script="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    /bin/bash -c "$script"
    brew="$(find_brew)" || die "Homebrew not found"
  fi
  eval "$("$brew" shellenv)"
  "$brew" bundle --file="$REPO_DIR/packages/Brewfile" || warn "Some packages failed to install"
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

# Servers have no Homebrew, and older distributions do not package starship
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
  for f in .bashrc .bash_profile .zshrc .zprofile .config/git/config .config/git/ignore \
    .config/shell/env.sh .config/shell/aliases.sh .config/shell/functions.sh \
    .config/starship.toml .config/tmux/tmux.conf .config/wezterm/wezterm.lua \
    .config/mise/config.toml .config/atuin/config.toml .config/powershell/profile.ps1; do
    if [ -e "$HOME/$f" ]; then
      mkdir -p "$dest/$(dirname "$f")"
      cp -pL "$HOME/$f" "$dest/$f"
    fi
  done
  if [ -d "$dest" ]; then log "Backup: $dest"; fi
}

[ -n "$PROFILE" ] || PROFILE="$(detect_profile)"
case "$PROFILE" in
  workstation | server | container) ;;
  *) die "Unknown profile: $PROFILE" ;;
esac
log "Profile: $PROFILE"

if [ "$PACKAGES" -eq 1 ] && [ "$DRY_RUN" -eq 0 ]; then
  case "$PROFILE" in
    workstation)
      install_homebrew
      if [ "$(uname -s)" = Linux ] && ! is_wsl; then install_linux_font; fi
      ;;
    server)
      install_native server
      install_starship
      ;;
    container) install_native container ;;
  esac
fi

export DOTFILES_PROFILE="$PROFILE"

if [ "$DRY_RUN" -eq 1 ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  ensure_chezmoi "$tmp/bin"
  chezmoi --source "$REPO_DIR" --config "$tmp/chezmoi.toml" --persistent-state "$tmp/state.boltdb" \
    init --promptDefaults
  chezmoi --source "$REPO_DIR" --config "$tmp/chezmoi.toml" --persistent-state "$tmp/state.boltdb" diff
  exit 0
fi

ensure_chezmoi "$HOME/.local/bin"
backup
if [ -t 0 ]; then
  chezmoi init --source "$REPO_DIR" --apply
else
  chezmoi init --source "$REPO_DIR" --apply --promptDefaults --force
fi

log "Done. Start a new shell: exec \$SHELL -l"
if [ "$PROFILE" = workstation ]; then
  log "Install runtimes: mise install"
  if is_wsl; then log "On Windows, also run windows/install.ps1"; fi
fi
