# shellcheck shell=bash

# Create a directory and change into it
mkcd() { mkdir -p -- "$1" && cd -- "$1" || return; }

# Jump to the root of the Git repository
groot() {
  local top
  top="$(git rev-parse --show-toplevel)" || return
  cd -- "$top" || return
}

# Run one command with the tokens from "secrets.sh edit" in its environment
with-secrets() {
  local file="$HOME/.config/secrets/env.yaml" arg cmd=""
  if [ $# -eq 0 ]; then
    echo "Usage: with-secrets <command> [arguments]" >&2
    return 2
  fi
  if [ ! -f "$file" ]; then
    echo "with-secrets: no $file, see Secrets in the README" >&2
    return 1
  fi
  # sops passes one string to sh, so quote each argument
  for arg in "$@"; do
    cmd="$cmd '$(printf '%s.' "$arg" | sed "s/'/'\\\\''/g")"
    cmd="${cmd%.}'"
  done
  sops exec-env --same-process "$file" "$cmd"
}
