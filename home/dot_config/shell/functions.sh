# shellcheck shell=bash

# Create a directory and change into it
mkcd() { mkdir -p -- "$1" && cd -- "$1" || return; }

# Jump to the root of the Git repository
groot() {
  local top
  top="$(git rev-parse --show-toplevel)" || return
  cd -- "$top" || return
}
