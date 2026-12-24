# RabbitMQ role modernization: implementation plan

**Status:** Implemented — the pull request from branch `feat/modernize`

> **For agentic workers:** run this with the `plan-run` skill. The tasks are small and each builds
> on the last, so the line's own session does them. Steps use checkbox (`- [ ]`) syntax.

**Goal:** the role installs, configures and runs RabbitMQ on Ubuntu 24.04 and Debian 13 with ansible
14.2, and CI proves it.

**Architecture:** the Ansible controller runs inside a systemd container of the target system.
`tests/cases.sh` holds every test case and runs in that container; `tests/integration.sh` is the
thin Docker wrapper around it. The role keeps its three task files.

**Tech stack:** ansible 14.2.0, `community.rabbitmq` 1.7.0, ansible-lint 26.11.1, Docker, GitHub
Actions.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-role-design.md` (signed 2026-12-24).

## Global constraints

- Pins: `ansible==14.2.0`, `ansible-lint==26.11.1`; `actions/checkout` v7.0.1 at
  `3d3c42e5aac5ba805825da76410c181273ba90b1`; `actions/setup-python` v7.1.0 at
  `6d4fd22b20465ccc0f7354476588e8df7c9ca0e0`.
- Public names stay: `rabbitmq_packages`, `rabbitmq_service_state`, `rabbitmq_service_enabled`,
  `rabbitmq_env_conf`, `rabbitmq_conf`, `rabbitmq_enable_plugins`, `rabbitmq_disable_plugins`, the
  tags `package`, `configuration` and `service`, and the handler topic `rabbitmq_restart`.
- New names: `rabbitmq_repositories` (default `[]`), `rabbitmq_service_conf` (default null).
- Full module names, `true`/`false`, quoted modes. No license headers; comments only where a line
  needs its reason.
- Containers and images are named `rabbitmq-*`. On hercules the `docker` commands run one per call.

## Review focus

1. `rabbitmq_enable_plugins: []`: does nothing, like null. The old role passed an empty name to the
   module, which disables every plugin. (Task 1, cases 5 and 7.) An empty disable list needs no
   case: the module does nothing with an empty name there.
2. `--tags configuration` alone, with a changed service setting: the broker restarts with the new
   setting although the service task did not run. (Task 1, case 4)
3. `--check` on a configured server: passes and reports no change. (Task 1, case 5)
4. A playbook that notifies `rabbitmq_restart` itself: the handler is found. (Task 1, case 6)
5. An empty string in a removed variable: stops the run like any other value. (Task 1, case 1)

---

### Task 1: Test harness

**Depends on:** none

**Files:** create `tests/requirements.txt`, `tests/Dockerfile`, `tests/verify.yml`,
`tests/cases.sh`, `tests/integration.sh`; modify `tests/test.yml`, `tests/inventory`, `.gitignore`.

**Produces:**
- `tests/integration.sh <base image> [opt-in file]`: exit 0 when every case passes. It builds
  `rabbitmq-role-test:<tag of the base image>`, starts it privileged with `/sbin/init` and the
  checkout read-only at `/role`, runs `bash /role/tests/cases.sh [opt-in file]` in it, and removes
  the container on exit.
- `tests/test.yml` variables for the cases: `plugin_port` (wait for it before the handlers run),
  `notify_restart` (notify `rabbitmq_restart` from the play).
- `tests/verify.yml` variables: `expected_ports` (default `[5673, 15672]`), `expected_nofile`
  (default `70000`).

- [x] **Step 1: `tests/requirements.txt`** with the two pins, and **`tests/Dockerfile`**: `ARG
  BASE`; installs `ca-certificates python3-venv systemd systemd-sysv`; installs the `ansible==` line
  of `requirements.txt` in `/opt/ansible` and puts its `bin` first on `PATH`; `CMD ["/sbin/init"]`.
- [x] **Step 2: `tests/inventory`**: `localhost ansible_connection=local
  ansible_python_interpreter=/usr/bin/python3`.
- [x] **Step 3: `tests/test.yml`**: hosts `all`, `become: true`, role `{{ playbook_dir }}/..`, vars:

```yaml
rabbitmq_env_conf: [NODENAME=rabbit@localhost]
rabbitmq_conf:
  - rabbit:
      - tcp_listeners: [5673]
      - heartbeat: 45
rabbitmq_service_conf: [LimitNOFILE=70000]
rabbitmq_enable_plugins: [rabbitmq_management]
```

  Under `tasks:`: `wait_for` on `plugin_port` with a 20-second timeout, only when it is defined; a
  task that is changed only when `notify_restart` is defined and notifies `rabbitmq_restart`.
- [x] **Step 4: `tests/verify.yml`**, asserting on the running broker:
  - `systemctl is-active rabbitmq-server` and `rabbitmq-diagnostics -q check_running` succeed;
  - `rabbitmq-diagnostics -q check_port_listener <port>` succeeds for each of `expected_ports`;
  - `rabbitmqctl -q eval` of `node().` holds `rabbit@localhost`; of
    `application:get_env(rabbit, heartbeat).` holds `{ok,45}`; of `os:cmd("ulimit -n").` holds
    `expected_nofile`.
- [x] **Step 5: `tests/cases.sh`** with `set -euo pipefail`. A helper runs `ansible-playbook -i
  tests/inventory`, keeps the output, prints it when the case fails, and fails on `DEPRECATION
  WARNING` in it (`ANSIBLE_DEPRECATION_WARNINGS=true` is exported). Cases, in this order:

| # | Run | Passes when |
|---|---|---|
| 1 | each removed variable set to `x`, and `rabbitmq_ppa_repo` set to `""` | it fails, the `msg` of the failed task names the variable and its replacement, and `rabbitmq-server` is not installed |
| 2 | all settings, the four removed variables null | it succeeds and `verify.yml` passes |
| 3 | the same again | `changed=0` |
| 4 | `--tags configuration`, `LimitNOFILE=75000` | `verify.yml` passes with 75000; then a full run back to 70000 |
| 5 | both plugin lists `[]`; all settings with `--check` | each `changed=0` |
| 6 | plugins management and prometheus, `plugin_port=15692`, `notify_restart=true` | it succeeds |
| 7 | enable list `[]`, disable list prometheus | `rabbitmq-plugins -q list -E -m` holds exactly `rabbitmq_management` |
| 8 | plugins management, `rabbitmq_service_state=stopped`, twice | the service is inactive after each; second run `changed=0` |
| 9 | still stopped, plugins management and stomp, `LimitNOFILE=80000` | inactive; `rabbitmq-plugins -q list -E -m` holds `rabbitmq_stomp` |
| 10 | the same with `started` | `verify.yml` passes with ports 5673, 15672, 61613 and 80000 |

  With an opt-in file, only 2 and 3 run, with `-e @<file>`, and `rabbitmqctl version` must start
  with `4.4.`.
- [x] **Step 6: `tests/integration.sh`** as under Produces. `.gitignore` gains `.ansible/`.
- [x] **Step 7: see it fail.** Build the Debian image, start it, run `cases.sh` against the old
  role. Expected: case 1 fails, because the role does not parse ("include" was removed) and the
  output names no replacement.
- [x] **Step 8: commit** `Test the role for real in a systemd container`.

### Task 2: The role

**Depends on:** Task 1 (its cases are this task's tests)

**Files:** modify `defaults/main.yml`, `handlers/main.yml`, `tasks/main.yml`, `tasks/package.yml`,
`tasks/configuration.yml`, `templates/erlang_encode_macro.j2`; create `templates/service.conf.j2`;
delete `templates/default-rabbitmq-server.j2`.

- [x] **Step 1: `defaults/main.yml`**: the four removed variables go; `rabbitmq_repositories: []`,
  `rabbitmq_service_conf:` (null) and `rabbitmq_service_enabled: true` come in.
- [x] **Step 2: `tasks/main.yml`**, in this order:
  1. an `assert`, tagged `always`, looping over the four removed variables, each with its value
     (`default(none)`) and its replacement; it passes when the value `is none`. Its `fail_msg` is
     `<name> is no longer supported. Use <replacement> instead.`; `rabbitmq_ppa_*` name
     `rabbitmq_repositories`, `rabbitmq_default_conf` names `rabbitmq_service_conf`;
  2. `import_tasks` of `package.yml` and `configuration.yml` with their tags;
  3. `systemd_service` with `state`, `enabled` and `daemon_reload: true`, tagged `service`.
- [x] **Step 3: `handlers/main.yml`**: `Restart RabbitMQ`, `listen: rabbitmq_restart`,
  `systemd_service` with `state: restarted` and `daemon_reload: true`, skipped when
  `rabbitmq_service_state` is `stopped`.
- [x] **Step 4: `tasks/package.yml`**: `deb822_repository` over `rabbitmq_repositories`
  (`architectures` with `default(omit)`, `install_python_debian: true`), registered; then one `apt`
  call with the list, `update_cache: true` and `cache_valid_time` 0 when a repository changed, else
  3600. Tasks of the role notify `Restart RabbitMQ` by name; the topic is for playbooks.
- [x] **Step 5: `tasks/configuration.yml`**: the drop-in directory and
  `/etc/systemd/system/rabbitmq-server.service.d/ansible.conf` when `rabbitmq_service_conf` is not
  null; the env and config files as before, with mode `"0644"`; then the plugins, as a block that
  runs when either plugin list is non-empty: `rabbitmq-diagnostics -q check_running` (never changed,
  never failed), then enable and disable, each only when its own list is non-empty, with
  `broker_state` `online` when the return code is 0, else `offline`. Every file and plugin change
  notifies the restart.
- [x] **Step 6: templates**: `item.items()` in the macro; `service.conf.j2` is `[Service]` and one
  line per entry.
- [x] **Step 7: see it pass**: `cases.sh` on `debian:13` and `ubuntu:24.04`, in parallel. Expected:
  every case passes on both.
- [x] **Step 8: revert check**, once per mechanism, on a scratch copy of the checkout. Each must
  fail the named case:
  - case 1: the assert's `fail_msg` removed; `is none` widened to accept `""`;
  - case 2: `iteritems` back; `broker_state` always `online`;
  - case 3: `changed_when: false` removed from the `check_running` task;
  - case 4: the handler's `daemon_reload` removed;
  - case 5: the conditions of the plugin block and the enable task widened to "not null";
  - case 6: `broker_state` always `offline`; the handler's `listen` removed;
  - case 7: the enable task's own condition removed; the disable task removed;
  - case 8: the service task's `state` fixed to `started`;
  - case 9: the handler's `when` removed;
  - case 10: the service task's `daemon_reload` removed. This needs the stopped unit to stay loaded
    in systemd. It does while it is enabled, because the active `multi-user.target` wants it. If
    this revert passes, case 10 needs another check.
- [x] **Step 9: commit** `Make the role work on current Ansible, Ubuntu 24.04 and Debian 13`.

### Task 3: Metadata, lint and CI

**Depends on:** Task 1 (`integration.sh`), Task 2 (lint-clean role)

**Files:** modify `meta/main.yml`; create `.github/workflows/ci.yml`.

- [x] **Step 1: `meta/main.yml`**: `role_name: rabbitmq`, `namespace: michaelrigart`,
  `min_ansible_version: "2.21"`, platforms Ubuntu `noble` and Debian `trixie`, `galaxy_tags`
  `rabbitmq`, `messaging`, `amqp`; `categories` goes.
- [x] **Step 2: lint and syntax**, with the pinned tools in a temporary `uvx` environment:
  `ansible-lint --strict` and `ansible-playbook -i tests/inventory --syntax-check tests/test.yml`.
  Expected: 0 failures, 0 warnings, no `DEPRECATION WARNING`. Fix what they report in the role; the
  spec's decision 1 covers a rule that would change a public name.
- [x] **Step 3: `ci.yml`**: on `pull_request`; `permissions: contents: read`; shell `bash`. Job
  `lint` on `ubuntu-24.04`: checkout, Python 3.13, `pip install -r tests/requirements.txt`, the
  syntax check with a failing `grep` for `DEPRECATION WARNING`, `ansible-lint --strict`. Job
  `integration` with `fail-fast: false` over `ubuntu:24.04` and `debian:13`: `tests/integration.sh
  <image>`.
- [x] **Step 4: commit** `Run lint, syntax check and the role itself on every pull request`.

### Task 4: Opt-in to RabbitMQ 4.4

**Depends on:** Task 1 (`integration.sh`'s second argument), Task 2 (`rabbitmq_repositories`)

**Files:** create `tests/opt-in-ubuntu.yml`, `tests/opt-in-debian.yml`,
`.github/workflows/opt-in.yml`.

- [x] **Step 1: the two variable files.** `rabbitmq_packages: ["rabbitmq-server=4.4.*"]`, and
  `rabbitmq_repositories` entries with `signed_by`
  `https://keys.openpgp.org/vks/v1/by-fingerprint/0A9AF2115F4687BD29803A206B73A36E6026DFCA`,
  `components: main`, both hosts `deb1` and `deb2` in `uris`:
  - `rabbitmq-server`: `https://deb1.rabbitmq.com/rabbitmq-server/{ubuntu/noble,debian/trixie}`,
    suite `noble` or `trixie`;
  - Ubuntu only, `rabbitmq-erlang`: `https://deb1.rabbitmq.com/rabbitmq-erlang/ubuntu/noble`, suite
    `noble`, `architectures: amd64`.
- [x] **Step 2: see it pass on Debian** on hercules: `cases.sh tests/opt-in-debian.yml`. Ubuntu runs
  only on GitHub (spec, Rejected). Revert check: with the file's repository and version removed, the
  4.4 check must fail.
- [x] **Step 3: `opt-in.yml`**: as `ci.yml`'s integration job, with the matching file per image, on
  `pull_request` with `paths` `tests/opt-in-*.yml`, `tasks/package.yml` and the workflow itself.
- [x] **Step 4: commit** `Add tested examples for RabbitMQ 4.4 from the RabbitMQ team`.
- [ ] **Step 5, once the PR is open:** if the workflow fails because `deb1`, `deb2` or
  `keys.openpgp.org` does not answer, rerun it up to three times, 15 minutes apart. If it still
  fails for that reason, the README says the examples are untested and the PR lists it (spec,
  decision 4). Any other failure is a bug to fix.

### Task 5: README

**Depends on:** Task 2, Task 4 (it documents their names and links their files)

**Files:** modify `README.md`.

- [x] **Step 1:** requirements (ansible-core 2.21, `community.rabbitmq`, the two systems); the
  variable list with the new and without the removed names; a `rabbitmq_conf` example, taken from
  `tests/test.yml`; the opt-in section with links to the two files and the spec's four notes; the
  upgrade section with the spec's five changes, `rabbitmq_restart` and the versions tested; how to
  run the tests. License and author stay.
- [x] **Step 2:** the variables are one table, one row each, starting with the name in backticks.
  Its names equal the top-level keys: compare `rg -o '^rabbitmq_\w+' defaults/main.yml` with `rg -o
  -r '$1' '^\| `(rabbitmq_\w+)`' README.md`, both sorted.
- [x] **Step 3: commit** `Document the new variables, the opt-in and the upgrade`.

## Finish

1. Set the spec's status to "Implemented — the pull request from branch `feat/modernize`" and mark
   this plan completed the same way. The branch name is the reference, so no PR number is needed
   before the PR exists. This is the final commit.
2. On it: `cases.sh` on both systems, lint and syntax check; the final whole-branch review; Codex's
   pre-merge review. A fix restarts this step.
3. Push `feat/modernize` by name, open the PR, wait for both workflows on that head.

## Changed after the final reviews

- The role's tasks notify the topic `rabbitmq_restart`, not the handler's name, so that a playbook's
  own handlers on that topic still run.
- With `stopped` the handler reloads systemd's units instead of being skipped. Case 9 now writes
  service settings that block a start, and case 10 replaces them and starts the broker in one run.
- `apt` gets `policy_rc_d: 101` with `stopped`, is skipped for an empty package list, and refreshes
  its index on every run with extra repositories (decision 2 of the spec). With an opt-in file,
  `cases.sh` first writes the repositories without installing, as after a failed run.
- `tests/test.yml` has no `notify_restart`: a handler of its own that listens on `rabbitmq_restart`
  covers the topic, in case 2. Case 5 also covers an empty package list.
- The test images drop Docker's `policy-rc.d`, so an installation starts the broker as on a real
  server. Case 11 purges RabbitMQ and installs it again with `stopped`.
- `tests/lint.sh` holds the syntax check and lint for CI (decision 1 of the spec).
