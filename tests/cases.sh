#!/usr/bin/env bash
# The test cases. They run inside the container that integration.sh starts.
set -euo pipefail

cd "$(dirname "$0")/.."
export ANSIBLE_DEPRECATION_WARNINGS=true ANSIBLE_NOCOLOR=true

# Booting clears /tmp, so the cases must not start before it is done.
booted() { [[ $(systemctl is-system-running 2>/dev/null) =~ ^(running|degraded)$ ]]; }
for _ in {1..120}; do
  if booted; then break; fi
  sleep 1
done
if ! booted; then
  echo "systemd has not booted: $(systemctl is-system-running 2>&1)" >&2
  exit 1
fi

opt_in=${1:-}
output=$(mktemp)
name=''

begin() {
  name=$1
  printf '%s  case %s\n' "$(date +%T)" "$name"
}

fail() {
  printf 'FAIL in case %s: %s\n' "$name" "$1" >&2
  cat "$output" >&2
  exit 1
}

play() {
  local status=0 deprecations
  ansible-playbook -i tests/inventory "$@" >"$output" 2>&1 || status=$?
  # The exception is Ansible's own use of the cryptography library, not the role.
  deprecations=$(grep -i 'deprecat' "$output" | grep -v 'DSA is deprecated' || true)
  [[ -z $deprecations ]] || fail 'a deprecation warning'
  return "$status"
}

apply() { play tests/test.yml "$@" || fail 'the role failed'; }

verify() { play tests/verify.yml "$@" || fail 'the broker does not match its settings'; }

unchanged() {
  apply "$@"
  grep -q 'changed=0 ' "$output" || fail 'the run changed something'
}

inactive() {
  if systemctl is-active --quiet rabbitmq-server; then fail 'the service is active'; fi
}

enabled_plugins() { rabbitmq-plugins -q list -E -m 2>/dev/null; }

refuses() {
  local variable=$1 value=$2 replacement=$3 message
  if play tests/test.yml -e "{\"$variable\": \"$value\"}"; then fail "$variable was accepted"; fi
  message=$(grep -o '"msg": "[^"]*"' "$output" || true)
  [[ $message == *"$variable"*"$replacement"* ]] || fail "no message about $variable"
  if dpkg-query -W rabbitmq-server >/dev/null 2>&1; then fail 'RabbitMQ was installed'; fi
}

settings=(-e '{"rabbitmq_ppa_repo": null, "rabbitmq_ppa_key": null,
  "rabbitmq_ppa_key_id": null, "rabbitmq_default_conf": null}')
if [[ -n $opt_in ]]; then settings+=(-e "@$opt_in"); fi

if [[ -z $opt_in ]]; then
  begin '1: removed variables stop the run'
  refuses rabbitmq_ppa_repo x rabbitmq_repositories
  refuses rabbitmq_ppa_repo '' rabbitmq_repositories
  refuses rabbitmq_ppa_key x rabbitmq_repositories
  refuses rabbitmq_ppa_key_id x rabbitmq_repositories
  refuses rabbitmq_default_conf x rabbitmq_service_conf
else
  begin '1: the repositories are there without their index, as after a failed run'
  # Without python3-apt, Ansible would install it first and refresh the index.
  { apt-get update && apt-get install -y python3-apt; } >"$output" 2>&1 ||
    fail 'python3-apt was not installed'
  apply "${settings[@]}" --tags package -e '{"rabbitmq_packages": []}'
fi

begin '2: every setting reaches the broker'
apply "${settings[@]}"
[[ -e /run/rabbitmq_restart_heard ]] || fail "the playbook's own handler did not run"
verify
if [[ -n $opt_in ]]; then
  version=$(rabbitmqctl version 2>/dev/null | tail -n 1)
  [[ $version == 4.4.* ]] || fail "RabbitMQ is $version, not 4.4"
fi

begin '3: a second run changes nothing'
unchanged "${settings[@]}"

if [[ -n $opt_in ]]; then exit 0; fi

begin '4: a service setting applies when only the configuration tag runs'
apply --tags configuration -e '{"rabbitmq_service_conf": ["LimitNOFILE=75000"]}'
verify -e '{"expected_nofile": 75000}'
apply

begin '5: empty lists and check mode change nothing'
unchanged -e '{"rabbitmq_enable_plugins": [], "rabbitmq_disable_plugins": []}'
unchanged --check
# With an old package index, apt reports a change when it gets no packages.
touch -d '2 hours ago' /var/lib/apt/lists
unchanged --check -e '{"rabbitmq_packages": []}'
touch /var/lib/apt/lists

begin '6: a new plugin works at once on a running broker'
apply -e '{"rabbitmq_enable_plugins": ["rabbitmq_management", "rabbitmq_prometheus"],
  "plugin_port": 15692}'

begin '7: the disable list works without an enable list'
apply -e '{"rabbitmq_enable_plugins": [], "rabbitmq_disable_plugins": ["rabbitmq_prometheus"]}'
[[ $(enabled_plugins) == rabbitmq_management ]] || fail "enabled: $(enabled_plugins)"

begin '8: a stopped broker stays stopped'
apply -e rabbitmq_service_state=stopped
inactive
unchanged -e rabbitmq_service_state=stopped
inactive

plugins='{"rabbitmq_enable_plugins": ["rabbitmq_management", "rabbitmq_stomp"]}'

begin '9: a stopped broker takes changes, even ones that block its start'
apply --tags configuration -e rabbitmq_service_state=stopped -e "$plugins" \
  -e '{"rabbitmq_service_conf": ["ExecStartPre=/bin/false"]}'
inactive
[[ $(systemctl show --property NeedDaemonReload --value rabbitmq-server) == no ]] ||
  fail 'systemd still has the old service settings'
[[ $(enabled_plugins) == *rabbitmq_stomp* ]] || fail 'rabbitmq_stomp is not enabled'

begin '10: a stopped broker starts with the settings of the same run'
apply -e "$plugins" -e '{"rabbitmq_service_conf": ["LimitNOFILE=80000"]}'
verify -e '{"expected_nofile": 80000, "expected_ports": [5673, 15672, 61613]}'

begin '11: a new server with a stopped broker never starts it'
{ systemctl stop rabbitmq-server && apt-get purge -y rabbitmq-server; } >"$output" 2>&1 ||
  fail 'RabbitMQ was not removed'
rm -rf /var/lib/rabbitmq
apply -e rabbitmq_service_state=stopped
inactive
[[ -z $(systemctl show --property ExecMainStartTimestamp --value rabbitmq-server) ]] ||
  fail 'the broker has run'
