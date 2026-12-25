#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo 'usage: tests/run.sh <image> [opt-in file]' >&2
  exit 1
fi

base=$1
opt_in=${2:-}
image=rabbitmq-role-test:${base##*:}
container=rabbitmq-role-test-$$

cd "$(dirname "$0")/.."

if [[ $base == debian:13 && -z $opt_in ]]; then
  status=0
  output=$(ANSIBLE_DEPRECATION_WARNINGS=true \
    ansible-lint --strict --offline --config-file /dev/null 2>&1) || status=$?
  printf '%s\n' "$output"
  if [[ $status -ne 0 ]]; then exit "$status"; fi
  if grep -v 'DSA is deprecated' <<<"$output" | grep -Ei 'deprecat(ion ?warning|ed\])'; then
    echo 'FAIL: a deprecation warning' >&2
    exit 1
  fi
fi

docker build --build-arg "BASE=$base" --tag "$image" tests
trap 'docker rm --force "$container" >/dev/null' EXIT
docker run --detach --privileged --name "$container" --volume "$PWD:/role:ro" "$image" >/dev/null
docker exec "$container" bash /role/tests/cases.sh "$opt_in"
