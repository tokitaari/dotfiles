#!/usr/bin/env bash
# Install the Neovim plugins into a throwaway HOME, then open one file per language.
# Needs Neovim 0.11.2 or newer and network access.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# A linked home folder, as in the temporary folders of macOS
mkdir "$tmp/real"
ln -s real "$tmp/home"
export HOME="$tmp/home"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME

# $1: value for --ai
setup() {
  "$repo/install.sh" --profile workstation --no-packages --ai "$1" </dev/null >/dev/null
  nvim --headless "+Lazy! restore" +qa >"$tmp/restore.log" 2>&1 || {
    cat "$tmp/restore.log"
    exit 1
  }
  # The plugins must match the lock file
  cmp "$repo/home/dot_config/nvim/lazy-lock.json" "$HOME/.config/nvim/lazy-lock.json"
}

setup none
for plugin in claudecode.nvim copilot.lua; do
  test ! -e "$HOME/.local/share/nvim/lazy/$plugin"
done

mkdir "$tmp/files"
cd "$tmp/files"
nvim --headless "+luafile $repo/tests/nvim.lua"

setup claude,copilot
nvim --headless "+luafile $repo/tests/nvim-ai.lua"
