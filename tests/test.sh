#!/usr/bin/env bash
# Lint, then apply each profile to a throwaway HOME.
# Usage: tests/test.sh [--lint | --secrets | --profiles]   (default: all)
# --secrets is part of --lint and only looks for plain text in encrypted files
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"

case "${1:-}" in
  '' | --lint | --secrets | --profiles) ;;
  *)
    echo "Usage: tests/test.sh [--lint | --secrets | --profiles]" >&2
    exit 2
    ;;
esac

if [ "${1:-}" != --profiles ]; then
  while IFS= read -r file; do
    if [ "$(head -n 1 "$file")" != '-----BEGIN AGE ENCRYPTED FILE-----' ]; then
      echo "Not encrypted: $file" >&2; exit 1
    fi
  done < <(find home -type f -name 'encrypted_*')
  # In sops files, every line above the metadata holds an encrypted value
  while IFS= read -r file; do
    if ! awk '/^sops:/ { found = 1; exit } NF && !/ENC\[AES256_GCM,/ { exit } END { exit !found }' "$file"; then
      echo "Not encrypted: $file" >&2; exit 1
    fi
  done < <(find home/dot_config -type f -path '*/secrets/*')
  echo "ok: encrypted files"
fi
[ "${1:-}" != --secrets ] || exit 0

if [ "${1:-}" != --profiles ]; then
  shellcheck -x -e SC1090,SC1091 install.sh secrets.sh tests/*.sh home/dot_bashrc home/dot_bash_profile home/dot_config/shell/*.sh
  shfmt -i 2 -ci -d install.sh secrets.sh tests/*.sh
  echo "ok: lint"
fi
[ "${1:-}" != --lint ] || exit 0

# GitHub's Ubuntu image sets this, and it would win over the throwaway HOME
unset XDG_CONFIG_HOME
# Our shell configuration sets this, and the long diff of a dry run would wait for a key
export PAGER=
# mise would find the real configuration above this folder, and not trust it with a throwaway HOME
MISE_CEILING_PATHS="$(dirname "$PWD")"
export MISE_CEILING_PATHS

# A dry run leaves HOME untouched
tmp="$(mktemp -d)"
HOME="$tmp" ./install.sh --profile server --dry-run </dev/null >/dev/null
test -z "$(find "$tmp" -type f)"
rm -rf "$tmp"
echo "ok: dry run"

# In WSL, a Windows program does not count as installed
eval "$(grep '^without_windows()' install.sh)"
test "$(without_windows '/usr/bin:/mnt/c/Program Files (x86)/CLI2/wbin:/mnt/data/bin:/mnt/d:/bin')" = /usr/bin:/mnt/data/bin:/bin
echo "ok: Windows folders"

# Too little space or a broken disk stops the installation
eval "$(sed -n '/^disk_works()/,/^}/p; /^enough_space()/,/^}/p; /^missing_formulae()/,/^}/p' install.sh)"
# enough_space calls it. Older versions of shellcheck report SC2317 instead.
# shellcheck disable=SC2317,SC2329
df() { printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/a 9 1 %s 1%% /\n' "$available"; }
available=5242880
enough_space / 5
available=5242879
if enough_space / 5; then exit 1; fi
available=-
enough_space / 5
unset -f df
tmp="$(mktemp -d)"
HOME="$tmp" disk_works
test -z "$(ls -A "$tmp")"
if HOME="$tmp/missing" disk_works; then exit 1; fi
mkdir -p "$tmp/opt/age"
list="$(REPO_DIR=. missing_formulae "$tmp")"
case ", $list," in *', age,'*) exit 1 ;; *', jdtls,'*) ;; *) exit 1 ;; esac
rm -rf "$tmp"
echo "ok: disk checks"

# In a terminal, the user picks the profile. Detection wins in containers.
if command -v script >/dev/null && [ ! -f /.dockerenv ] && [ ! -f /run/.containerenv ]; then
  tmp="$(mktemp -d)"
  if [ "$(uname -s)" = Darwin ]; then
    run=(script -q /dev/null ./install.sh --dry-run)
  else
    run=(script -qec "./install.sh --dry-run" /dev/null)
  fi
  # Whatever waits for a key stops here. macOS has no timeout command.
  if command -v timeout >/dev/null; then run=(timeout --foreground 120 "${run[@]}"); fi
  # Second line: the AI question, which only workstations get. Enter means none.
  for choice in '1\n:workstation' '1\n4:workstation' 2:server; do
    case "$choice" in
      *4:*) echo "... profile choice: workstation with both AI tools" ;;
      1*) echo "... profile choice: workstation without AI tools" ;;
      *) echo "... profile choice: ${choice#*:}" ;;
    esac
    # The sleep keeps the terminal open until the choice is read
    (
      printf '%b\n' "${choice%%:*}"
      sleep 5
    ) | HOME="$tmp" "${run[@]}" >"$tmp/out" || {
      echo "failed: profile choice, last output:"
      tail -n 5 "$tmp/out"
      exit 1
    }
    grep -q "Profile: ${choice#*:}" "$tmp/out"
    case "$choice" in
      *4:*) grep -q 'AI assistance: claude,copilot' "$tmp/out" ;;
      1*) grep -q 'AI assistance: none' "$tmp/out" ;;
      *) test "$(grep -c 'AI assistance' "$tmp/out")" -eq 0 ;;
    esac
  done
  # Without a terminal, the last choice counts, and a dry run knows the saved Git name
  mkdir -p "$tmp/.config/chezmoi"
  for profile in workstation server; do
    printf '[data]\n    profile = "%s"\n    name = "Saved Name"\n' "$profile" >"$tmp/.config/chezmoi/chezmoi.toml"
    HOME="$tmp" ./install.sh --dry-run </dev/null >"$tmp/out"
    grep -q "Profile: $profile" "$tmp/out"
    grep -q 'name = "Saved Name"' "$tmp/out"
  done
  rm -rf "$tmp"
  echo "ok: profile choice"
fi

# AI tools: off by default, remembered when chosen, and never outside workstations
tmp="$(mktemp -d)"
ai() {
  HOME="$tmp" ./install.sh --profile workstation --no-packages "$@" </dev/null >/dev/null
  grep -q "^return { claude = $claude, copilot = $copilot }" "$tmp/.config/nvim/lua/config/ai.lua"
}
claude=false copilot=false
ai
test ! -e "$tmp/.claude"
mkdir "$tmp/.claude"
echo '{"model": "opus", "permissions": {"deny": ["Read(x)"]}}' >"$tmp/.claude/settings.json"
copilot=true
ai --ai copilot
test "$(grep -c CLAUDE_CODE "$tmp/.claude/settings.json")" -eq 0
claude=true
ai --ai copilot,claude
for text in '"model": "opus"' '"Read(x)"' '"Read(~/.ssh/\*\*)"' '"CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"'; do
  grep -q "$text" "$tmp/.claude/settings.json"
done
# Rocky Linux has no cmp in its base image
cp "$tmp/.claude/settings.json" "$tmp/before"
ai
test "$(cat "$tmp/before")" = "$(cat "$tmp/.claude/settings.json")"
claude=false copilot=false
ai --ai none
test "$(cat "$tmp/before")" = "$(cat "$tmp/.claude/settings.json")"
if HOME="$tmp" ./install.sh --profile server --ai claude --dry-run </dev/null >/dev/null 2>&1; then exit 1; fi
rm -rf "$tmp"
echo "ok: ai choice"

for profile in workstation server container; do
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.config/shell"
  echo '# old' >"$tmp/.config/shell/aliases.sh"
  mkdir -p "$tmp/.config/nvim/lua/plugins"
  echo '-- old' >"$tmp/.config/nvim/lua/plugins/old.lua"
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
    test -f "$tmp/.config/nvim/lazy-lock.json"
    test ! -e "$tmp/.config/nvim/lua/plugins/old.lua"
    test -f "$(echo "$tmp"/.dotfiles-backup/*/.config/nvim/lua/plugins/old.lua)"
    HOME="$tmp" git config --file "$tmp/.config/git/config" mergetool.diffbandit.cmd >/dev/null
  else
    # A Neovim setup that is not ours stays
    test -f "$tmp/.config/nvim/lua/plugins/old.lua"
    test ! -e "$tmp/.config/nvim/init.lua"
  fi
  terminals="$(find "$tmp/.config" -maxdepth 1 \( -name rio -o -name wezterm \) -exec basename {} \;)"
  case "$profile-$(uname -s)" in
    workstation-Darwin) test "$terminals" = wezterm ;;
    workstation-*) test "$terminals" = rio ;;
    *) test -z "$terminals" ;;
  esac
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
