#!/usr/bin/env bash
# Check one small file with each cloud tool, in a throwaway HOME. Nothing is deployed.
# Needs Ansible and ansible-lint. With mise, the other tools are installed from our configuration,
# without mise they must be in PATH.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME AZURE_BICEP_USE_BINARY_FROM_PATH

"$repo/install.sh" --profile workstation --no-packages </dev/null >/dev/null
mkdir "$tmp/files"
cd "$tmp/files"
login_path="$PATH"
if command -v mise >/dev/null; then
  mise install terraform tflint hadolint github:Azure/bicep
  PATH="$(mise bin-paths | paste -s -d : -):$PATH"
  # Not a copy that the machine already had
  for tool in terraform tflint hadolint bicep; do
    case "$(command -v "$tool")" in
      "$HOME"/*) ;;
      *)
        echo "mise did not provide $tool" >&2; exit 1
        ;;
    esac
  done
fi
export CHECKPOINT_DISABLE=1

cat >main.tf <<'EOT'
terraform {
  required_version = ">= 1.5"
}

resource "terraform_data" "demo" {
  input = "demo"
}
EOT
terraform fmt -check
terraform init -input=false >/dev/null
terraform validate
tflint
echo 'variable "unused" {}' >unused.tf
# Without the search for "unused", any failure of tflint would pass
tflint >tflint.log 2>&1 && exit 1
grep -q 'terraform_unused_declarations' tflint.log
echo "ok: terraform"

cat >main.bicep <<'EOT'
param location string = resourceGroup().location

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'demo${uniqueString(resourceGroup().id)}'
  location: location
  sku: { name: 'Standard_LRS' }
  kind: 'StorageV2'
}
EOT
bicep build main.bicep
grep -q '"type": "Microsoft.Storage/storageAccounts"' main.json
echo "ok: bicep"

printf 'FROM debian:13\nCMD ["true"]\n' >Dockerfile
hadolint Dockerfile
hadolint - <<<'FROM debian' >hadolint.log && exit 1
grep -q DL3006 hadolint.log
echo "ok: docker file"

mkdir ansible
cat >ansible/playbook.yml <<EOT
---
- name: Demo
  hosts: localhost
  connection: local
  gather_facts: false
  tasks:
    - name: Write a file
      ansible.builtin.copy:
        content: demo
        dest: $tmp/files/demo.txt
        mode: "0600"
EOT
ansible-playbook -i localhost, ansible/playbook.yml >/dev/null
grep -q demo demo.txt
ansible-lint --offline ansible/playbook.yml
echo "ok: ansible"

# az finds our Bicep, and Tab completes terraform and tf
for shell in bash zsh; do
  command -v "$shell" >/dev/null || continue
  # shellcheck disable=SC2016
  test "$(PATH="$login_path" "$shell" -ic 'echo "$AZURE_BICEP_USE_BINARY_FROM_PATH"' 2>/dev/null | tail -n 1)" = true
done
PATH="$login_path" bash -ic 'complete -p terraform tf' >complete.log 2>&1
test "$(grep -c nospace complete.log)" -eq 2
test "$(COMP_LINE='tf valid' COMP_POINT=8 terraform tf valid tf)" = validate
echo "ok: shells"
