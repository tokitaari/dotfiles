#!/usr/bin/env bash
# Lint, then apply each profile to a throwaway HOME
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"

shellcheck -x -e SC1090,SC1091 install.sh tests/test.sh home/dot_bashrc home/dot_bash_profile home/dot_config/shell/*.sh
shfmt -i 2 -ci -d install.sh tests/test.sh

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
  rm -rf "$tmp"
  echo "ok: $profile"
done
