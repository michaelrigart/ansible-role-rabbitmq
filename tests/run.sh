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
docker build --build-arg "BASE=$base" --tag "$image" tests
trap 'docker rm --force "$container" >/dev/null' EXIT
docker run --detach --privileged --name "$container" --volume "$PWD:/role:ro" "$image" >/dev/null
docker exec "$container" bash /role/tests/cases.sh "$opt_in"
