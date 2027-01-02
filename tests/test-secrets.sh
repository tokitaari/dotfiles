#!/usr/bin/env bash
# Create, use, restore and replace a throwaway key in a copy of this repository.
# Needs age 1.3 or newer, sops and chezmoi.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Without symbolic links, because macOS has one in the path of its temporary folder
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
unset XDG_CONFIG_HOME SOPS_AGE_KEY SOPS_AGE_KEY_FILE SOPS_EDITOR

cp -R "$repo" "$tmp/repo"
cd "$tmp/repo"
# Real secrets cannot be opened here
find home -name 'encrypted_*' -type f -exec rm {} +
rm -rf home/dot_config/secrets home/.age-recipient

install() {
  HOME="$tmp/$1" ./install.sh --profile "${2:-workstation}" --no-packages </dev/null >"$tmp/log" 2>&1 || {
    cat "$tmp/log"
    exit 1
  }
}
in_shell() { HOME="$tmp/one" "$1" -ic "$2" 2>/dev/null; }
fails() {
  if "$@" >/dev/null 2>&1; then
    echo "Should have failed: $*" >&2; return 1
  fi
}
mkdir "$tmp/one" "$tmp/two" "$tmp/other" "$tmp/server"
keys=.config/sops/age/keys.txt

# First workstation
export HOME="$tmp/one"
install one
./secrets.sh new-key >/dev/null
fails ./secrets.sh new-key
test -z "$(find "$HOME/$keys" -perm -040 -o -perm -004)"
cat >"$tmp/editor" <<'EOT'
#!/bin/sh
cat >"$1" <<'EOS'
API_TOKEN: it's "$HOME" & plain-0
EOS
EOT
chmod +x "$tmp/editor"
EDITOR="$tmp/editor" ./secrets.sh edit
fails grep -r "& plain-0" home "$HOME/.config/secrets"
mkdir -p "$HOME/.config/demo"
echo 'plain-1' >"$HOME/.npmrc"
echo 'plain-2' >"$HOME/.config/demo/run.sh"
chmod 600 "$HOME/.npmrc"
chmod 700 "$HOME/.config/demo/run.sh"
chezmoi add --encrypt "$HOME/.npmrc" "$HOME/.config/demo/run.sh"
fails grep -rE 'plain-[0-2]' home
test "$(find home -name 'encrypted_*' | wc -l)" -eq 2
./tests/test.sh --secrets
echo "ok: new key"

# The command gets the tokens and its arguments unchanged, the shell gets neither
for shell in bash zsh; do
  command -v "$shell" >/dev/null || continue
  # shellcheck disable=SC2016
  test "$(in_shell "$shell" 'with-secrets printenv API_TOKEN')" = "it's \"\$HOME\" & plain-0"
  # shellcheck disable=SC2016
  test "$(in_shell "$shell" 'with-secrets printf "<%s>" "a  b" "it'\''s" "\$x" "" "*"')" = "<a  b><it's><\$x><><*>"
  test "$(in_shell "$shell" 'with-secrets sh -c "exit 7"; echo $?')" = 7
  test -z "$(in_shell "$shell" 'printenv API_TOKEN || true')"
done
echo "ok: with-secrets"

# Without the key, with the key of someone else, and on a server with the key
install two
mkdir -p "$tmp/other/.config/sops/age" "$tmp/server/.config/sops/age"
age-keygen -o "$tmp/other/$keys" 2>/dev/null
install other
cp "$HOME/$keys" "$tmp/server/$keys"
install server server
for home in two other server; do
  test -f "$tmp/$home/.config/shell/env.sh"
  for file in .npmrc .config/demo/run.sh .config/secrets; do test ! -e "$tmp/$home/$file"; done
  HOME="$tmp/$home" chezmoi verify
done
echo "ok: no secrets without the key"

# Second workstation
fails env HOME="$tmp/two" ./secrets.sh restore-key <"$tmp/other/$keys"
grep '^AGE-SECRET-KEY-' "$tmp/other/$keys" >"$tmp/wrong"
fails env HOME="$tmp/two" ./secrets.sh restore-key <"$tmp/wrong"
test ! -e "$tmp/two/$keys"
grep '^AGE-SECRET-KEY-' "$HOME/$keys" >"$tmp/key"
HOME="$tmp/two" ./secrets.sh restore-key <"$tmp/key" >/dev/null 2>&1
echo 'mine' >"$tmp/two/.npmrc"
# A diff must not print secrets
HOME="$tmp/two" chezmoi diff >"$tmp/log"
fails grep -E 'plain-[0-2]' "$tmp/log"
install two
grep -qx plain-1 "$tmp/two/.npmrc"
grep -qx plain-2 "$tmp/two/.config/demo/run.sh"
test -x "$tmp/two/.config/demo/run.sh"
grep -qx mine "$tmp"/two/.dotfiles-backup/*/.npmrc
# The second run makes no plain text copy
install two
test -z "$(grep -rl plain-1 "$tmp/two/.dotfiles-backup")"
echo "ok: restored key"

# The new key opens everything, the old one nothing
old="$(cat home/.age-recipient)"
./secrets.sh replace-key >/dev/null 2>&1
test "$(cat home/.age-recipient)" != "$old"
test "$(grep -c '^AGE-SECRET-KEY-' "$HOME/$keys")" -eq 2
grep '^AGE-SECRET-KEY-' "$HOME/$keys" | tail -n 1 >"$tmp/new"
while IFS= read -r file; do
  grep -qE '^plain-[12]$' <<<"$(age -d -i "$tmp/new" "$file")"
  fails age -d -i "$tmp/key" "$file"
done < <(find home -name 'encrypted_*')
grep -q API_TOKEN <<<"$(SOPS_AGE_KEY_FILE="$tmp/new" sops decrypt home/dot_config/secrets/env.yaml)"
fails env HOME="$tmp/two" SOPS_AGE_KEY_FILE="$tmp/key" sops decrypt home/dot_config/secrets/env.yaml
chezmoi apply --force
chezmoi verify
./tests/test.sh --secrets
echo "ok: replaced key"

# The guard finds plain text
echo 'OTHER: visible' >home/dot_config/secrets/more.yaml
fails ./tests/test.sh --secrets
rm home/dot_config/secrets/more.yaml
echo 'visible' >home/encrypted_dot_plain.age
fails ./tests/test.sh --secrets
echo "ok: guard"
