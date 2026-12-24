#!/usr/bin/env bash
# Syntax check and lint. Any deprecation warning fails them, except the one that Ansible's own use
# of the cryptography library prints.
set -euo pipefail

cd "$(dirname "$0")/.."
export ANSIBLE_DEPRECATION_WARNINGS=true

status=0
output=$({
  ansible-playbook -i tests/inventory --syntax-check tests/test.yml &&
    ansible-lint --strict
} 2>&1 | grep -v 'DSA is deprecated') || status=$?
printf '%s\n' "$output"

if [[ ${output,,} == *deprecat* ]]; then
  echo 'FAIL: a deprecation warning' >&2
  status=1
fi
exit "$status"
