# shellcheck shell=bash
# Aliases for Bash and Zsh. If a tool is missing, the default command stays.

has() { command -v "$1" >/dev/null 2>&1; }

if has eza; then
  alias ls='eza --group-directories-first'
  alias ll='eza -lah --git --group-directories-first'
  alias lt='eza --tree --level=2'
else
  alias ll='ls -lah'
fi

# Debian/Ubuntu ship bat and fd under different names
if ! has bat && has batcat; then alias bat='batcat'; fi
if ! has fd && has fdfind; then alias fd='fdfind'; fi

has nvim && alias vim='nvim' vi='nvim'
has lazygit && alias lg='lazygit'

alias ..='cd ..'
alias ...='cd ../..'
alias g='git'
alias gs='git status -sb'
alias gd='git diff'
alias gl='git lg'
alias d='docker'
alias dc='docker compose'
alias k='kubectl'
alias tf='terraform'
