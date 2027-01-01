#!/usr/bin/env bash
# Lint, then apply each profile to a throwaway HOME.
# Usage: tests/test.sh [--lint | --profiles]   (default: both)
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"

case "${1:-}" in
  '' | --lint | --profiles) ;;
  *)
    echo "Usage: tests/test.sh [--lint | --profiles]" >&2
    exit 2
    ;;
esac

if [ "${1:-}" != --profiles ]; then
  shellcheck -x -e SC1090,SC1091 install.sh tests/test.sh home/dot_bashrc home/dot_bash_profile home/dot_config/shell/*.sh
  shfmt -i 2 -ci -d install.sh tests/test.sh
  echo "ok: lint"
fi
[ "${1:-}" != --lint ] || exit 0

# A dry run leaves HOME untouched
tmp="$(mktemp -d)"
HOME="$tmp" ./install.sh --profile server --dry-run </dev/null >/dev/null
test -z "$(find "$tmp" -type f)"
rm -rf "$tmp"
echo "ok: dry run"

for profile in workstation server container; do
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.config/shell"
  echo '# old' >"$tmp/.config/shell/aliases.sh"
  HOME="$tmp" ./install.sh --profile "$profile" --no-packages </dev/null >/dev/null
  grep -qx '# old' "$tmp"/.dotfiles-backup/*/.config/shell/aliases.sh
  # Without --source, as documented in the README
  HOME="$tmp" PATH="$tmp/.local/bin:$PATH" chezmoi verify
  HOME="$tmp" bash -ic 'alias gs >/dev/null && type mkcd >/dev/null'
  if command -v zsh >/dev/null; then
    HOME="$tmp" zsh -ic 'alias gs >/dev/null && whence mkcd >/dev/null'
  fi
  HOME="$tmp" git config --file "$tmp/.config/git/config" --list >/dev/null
  if [ "$profile" = workstation ]; then
    test -f "$tmp/.config/wezterm/wezterm.lua"
  else
    test ! -e "$tmp/.config/wezterm"
  fi
  if [ "$profile" = container ]; then
    test ! -e "$tmp/.config/tmux"
    test ! -e "$tmp/.config/starship.toml"
  else
    test -f "$tmp/.config/tmux/tmux.conf"
    test -f "$tmp/.config/starship.toml"
  fi
  rm -rf "$tmp"
  echo "ok: $profile"
done
