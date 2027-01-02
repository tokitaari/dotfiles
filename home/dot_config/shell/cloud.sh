# shellcheck shell=bash
# Cloud tools in Bash and Zsh. Sourced after mise, which provides them.

# az uses the same Bicep as the shell, instead of its own copy
if has bicep; then export AZURE_BICEP_USE_BINARY_FROM_PATH=true; fi

if has terraform; then
  if [ -n "${ZSH_VERSION:-}" ]; then
    autoload -Uz bashcompinit && bashcompinit
  fi
  # No full path, so a version that a project pins completes its own commands
  complete -o nospace -C terraform terraform tf
fi
