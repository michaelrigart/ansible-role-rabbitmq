#!/usr/bin/env bash
# Usage: tests/integration.sh <base image> [opt-in file]
set -euo pipefail

base=$1
opt_in=${2:-}
image=rabbitmq-role-test:${base##*:}
container=rabbitmq-role-test-$$

cd "$(dirname "$0")/.."
docker build --build-arg "BASE=$base" --tag "$image" tests
trap 'docker rm --force "$container" >/dev/null' EXIT
docker run --detach --privileged --name "$container" --volume "$PWD:/role:ro" "$image" >/dev/null
docker exec "$container" systemctl is-system-running --wait || true
docker exec "$container" bash /role/tests/cases.sh "$opt_in"
