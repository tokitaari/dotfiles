#!/usr/bin/env bash
# Keys and secrets for workstations. Must also run with the macOS system Bash 3.2.
set -euo pipefail
umask 077

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RECIPIENT_FILE="$REPO_DIR/home/.age-recipient"
TOKENS="$REPO_DIR/home/dot_config/secrets/env.yaml"
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"

usage() {
  cat <<EOT
Usage: ./secrets.sh <command>
  new-key      create your key, once for all workstations
  restore-key  enter your key on another workstation
  edit         edit the tokens for with-secrets
  replace-key  create a new key and encrypt everything again with it
EOT
}

log() { printf '==> %s\n' "$*"; }
die() {
  printf 'ERROR: %s\n' "$*" >&2; exit 1
}

need() {
  local c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || die "$c is missing. Run ./install.sh first."
  done
}

has_key() { [ -f "$SOPS_AGE_KEY_FILE" ] && grep -qxF "# public key: $1" "$SOPS_AGE_KEY_FILE"; }

need_key() {
  [ -f "$RECIPIENT_FILE" ] || die "No key yet. Run ./secrets.sh new-key"
  has_key "$(cat "$RECIPIENT_FILE")" || die "The key for this repository is not on this machine. Run ./secrets.sh restore-key"
}

# Other keys in the file stay. Chezmoi and this script find a key by its comment.
store_key() {
  local public
  public="$(printf '%s\n' "$1" | age-keygen -y)" || die "This is not an age key"
  mkdir -p "$(dirname "$SOPS_AGE_KEY_FILE")"
  printf '# public key: %s\n%s\n' "$public" "$1" >>"$SOPS_AGE_KEY_FILE"
  chmod 600 "$SOPS_AGE_KEY_FILE"
}

# Prints the new public key. Post-quantum, because anyone can keep a copy of a public repository.
create_key() {
  local secret
  secret="$(age-keygen -pq 2>/dev/null | grep '^AGE-SECRET-KEY-')" || die "age 1.3 or newer is required"
  store_key "$secret"
  printf '%s\n' "$secret" | age-keygen -y
}

# Turns the encrypted files on
refresh() { chezmoi init --source "$REPO_DIR" --promptDefaults; }

remind() {
  log "Copy the last AGE-SECRET-KEY line of $SOPS_AGE_KEY_FILE into your password manager now."
  log "Without a copy, a lost key means lost secrets."
}

new_key() {
  local public
  need age-keygen chezmoi
  if [ -f "$RECIPIENT_FILE" ]; then
    die "This repository already has a key. Use restore-key or replace-key. In a fork, first delete home/.age-recipient and the encrypted files."
  fi
  public="$(create_key)"
  (umask 022 && printf '%s\n' "$public" >"$RECIPIENT_FILE")
  refresh
  remind
  log "Commit home/.age-recipient. It holds the public key only."
}

restore_key() {
  local secret public
  need age-keygen chezmoi
  [ -f "$RECIPIENT_FILE" ] || die "No key yet. Run ./secrets.sh new-key"
  if has_key "$(cat "$RECIPIENT_FILE")"; then
    log "The key is already here"
  else
    printf 'Paste the AGE-SECRET-KEY line (hidden): ' >&2
    IFS= read -rs secret || true
    echo >&2
    secret="$(printf '%s' "$secret" | tr -d '[:space:]')"
    public="$(printf '%s\n' "$secret" | age-keygen -y 2>/dev/null)" || die "This is not an age key"
    [ "$public" = "$(cat "$RECIPIENT_FILE")" ] || die "This key does not belong to this repository"
    store_key "$secret"
  fi
  refresh
  log "Done. Run chezmoi status, then chezmoi apply, and open a new shell."
}

edit() {
  local status=0
  need sops chezmoi
  need_key
  if [ ! -f "$TOKENS" ]; then
    (umask 022 && mkdir -p "$(dirname "$TOKENS")")
    printf 'EXAMPLE_TOKEN: replace-me\n' |
      sops encrypt --age "$(cat "$RECIPIENT_FILE")" --filename-override env.yaml >"$TOKENS.tmp"
    chmod 644 "$TOKENS.tmp"
    mv "$TOKENS.tmp" "$TOKENS"
  fi
  # LazyVim would keep the plain text in its undo files
  case "${EDITOR:-nvim}" in
    nvim | */nvim) export SOPS_EDITOR="${EDITOR:-nvim} --clean -n -i NONE" ;;
  esac
  sops edit "$TOKENS" || status=$?
  # 200: nothing changed
  case "$status" in
    0 | 200) ;;
    *) exit "$status" ;;
  esac
  chezmoi apply "$HOME/.config/secrets"
}

replace_key() {
  local old new tmp file i=0
  need age age-keygen sops chezmoi
  need_key
  old="$(cat "$RECIPIENT_FILE")"
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" EXIT
  new="$(create_key)"
  # Encrypt everything before the first file is replaced
  while IFS= read -r file; do
    i=$((i + 1))
    age -d -i "$SOPS_AGE_KEY_FILE" "$file" | age -a -r "$new" >"$tmp/$i"
    printf '%s\n' "$file" >"$tmp/$i.path"
  done < <(find "$REPO_DIR/home" -type f -name 'encrypted_*')
  if [ -f "$TOKENS" ]; then
    cp "$TOKENS" "$tmp/env.yaml"
    sops rotate -i --add-age "$new" --rm-age "$old" "$tmp/env.yaml"
    cat "$tmp/env.yaml" >"$TOKENS"
  fi
  while [ "$i" -gt 0 ]; do
    cat "$tmp/$i" >"$(cat "$tmp/$i.path")"
    i=$((i - 1))
  done
  printf '%s\n' "$new" >"$RECIPIENT_FILE"
  refresh
  remind
  log "Commit the changes, then run restore-key on your other workstations."
  log "The old key still opens old commits. If it leaked, replace the secrets themselves too."
}

case "${1:-}" in
  new-key) new_key ;;
  restore-key) restore_key ;;
  edit) edit ;;
  replace-key) replace_key ;;
  -h | --help) usage ;;
  *)
    usage >&2; exit 2
    ;;
esac
