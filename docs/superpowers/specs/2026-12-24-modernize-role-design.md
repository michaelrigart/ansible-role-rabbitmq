# The RabbitMQ role works on current Ansible, Ubuntu 24.04 and Debian 13

**Status:** Implemented — the pull request from branch `feat/modernize`

**Sign-off:** Michael, 2026-12-24, in the line's own pane: "I follow your recommendations", to the
spec as presented at `46b4149`, after Codex's spec review `xr-1798127400-79bc148e` approved it in
round 3.

**Size:** about 290 lines of non-test code, added plus deleted: `tasks/` 110, `defaults/`, `meta/`
and `handlers/` 55, `templates/` 25, the two workflows 80, `tests/requirements.txt` and small files
20. The estimate rests on the current role (about 230 lines, of which the 107-line template macro
changes by one word). Tests add about 130 lines. One increment.

## Summary

- **Goal:** the role installs and configures RabbitMQ on Ubuntu 24.04 and Debian 13 with
  ansible 14.2, and GitHub Actions proves it on every PR: lint, syntax check and a real run.
- **Your choices (2026-12-24):** distribution packages by default, the RabbitMQ team's as an opt-in;
  removed variables stop the run with a message; `rabbitmq_service_conf` replaces
  `rabbitmq_default_conf`.
- **New since your answers:** `rabbitmq_service_state: stopped` gets a small fix (Design, 5). The
  opt-in is tested by a second workflow, not on hercules, where Intel emulation breaks Erlang
  (Design, 7). My test containers may also use `deb2.rabbitmq.com` and `keys.openpgp.org`.

## Mandate

- **Goal.** `ansible-role-rabbitmq` installs, configures and runs RabbitMQ correctly on Ubuntu 24.04
  and Debian 13 with ansible 14.2 (ansible-core 2.21), and CI keeps it that way.
- **Done when.**
  1. On both systems, a run of `tests/test.yml` gives a running broker that uses the configured
     port, heartbeat, node name, open-files limit and plugin. A second run reports `changed=0`.
  2. `ansible-playbook --syntax-check` on `tests/test.yml` and `ansible-lint --strict` pass, and
     neither they nor the runs of done-when 1 print a deprecation warning.
  3. A GitHub Actions workflow runs 1 and 2 on every PR, and it is green on this one.
  4. A play that sets `rabbitmq_ppa_repo`, `rabbitmq_ppa_key`, `rabbitmq_ppa_key_id` or
     `rabbitmq_default_conf` to anything but null stops before it changes anything, with a message
     that names the replacement.
  5. The opt-in examples install RabbitMQ 4.4 on both systems and pass the checks of 1, in a second
     workflow that is green on this PR.
- **May touch.** This repository, on `feat/modernize`; this line's queue note; throwaway Docker
  images and containers named `rabbitmq-*` on hercules, some of them privileged because systemd
  needs it. They may download from the Ubuntu and Debian archives, PyPI, `deb1.rabbitmq.com`,
  `deb2.rabbitmq.com` and `keys.openpgp.org`. No other repository, and no real server.
- **Increments.** One.
- **Dependencies.** Each was looked up at its registry, is the intended project and is over seven
  days old. The role itself needs the `community.rabbitmq` collection, 1.7.0 in ansible 14.2.0
  (https://galaxy.ansible.com/ui/repo/published/community/rabbitmq/). Ansible's own apt modules add
  two distribution packages to a server that lacks them: `python3-apt` (Ubuntu 2.7.7ubuntu5.3,
  Debian 3.0.0) and, with the opt-in only, `python3-debian` (Ubuntu 0.1.49ubuntu2, Debian 1.0.1);
  both are listed at https://packages.ubuntu.com/noble/ and https://packages.debian.org/trixie/.
  CI and tests only:
  - `ansible` 14.2.0, https://pypi.org/project/ansible/ (15.1.0 exists; 14.2 is the goal's version)
  - `ansible-lint` 26.11.1, https://pypi.org/project/ansible-lint/
  - `actions/checkout` v7.0.1, https://github.com/actions/checkout
  - `actions/setup-python` v7.1.0, https://github.com/actions/setup-python
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. `ansible-lint` objects to a name that playbooks may use. I keep the name and silence that one
     rule on that one line, with the reason beside it.
  2. The Debian container does not start systemd on GitHub's runner. I change how the test starts
     it. I do not drop Debian from CI.
  3. Actions turns out to be disabled for the repository. That is a forge setting, so I park it for
     you.
  4. RabbitMQ's servers are unreachable when the opt-in workflow runs. I retry within the run; if
     they stay unreachable, the README says the examples are untested and the PR lists it.

## Why

Recon on 2026-12-24 found, by running the role's parts in Ubuntu 24.04 and Debian 13 containers:

- ansible-core 2.21 refuses the role, because `include` was removed.
- The config template crashes (`iteritems` does not exist in Python 3). A syntax check does not
  catch this. With `.items()` its output starts RabbitMQ 3.12.1, 4.0.5 and 4.4.1 with the right
  settings.
- `http://www.rabbitmq.com/debian` returns 404. Debian 13 has no `apt-key`, which `apt_key` needs.
  `apt_key` and `apt_repository` are deprecated and go away in ansible-core 2.25.
- Only the init script reads `/etc/default/rabbitmq-server`. Under systemd nothing does, so
  `rabbitmq_default_conf` has no effect.
- Enabling a plugin fails when the broker is stopped, or when the play has just written a new node
  name while the broker still runs under the old one. The role uses the module's online mode.
- `tests/test.yml` names the role `../../ansible-role-rabbitmq`, which from a worktree is the main
  checkout.

## Design

### 1. Package source

`rabbitmq_packages` is installed from whatever apt sources the host has. By default that is the
distribution: 3.12.1 on Ubuntu 24.04, 4.0.5 on Debian 13, with a matching Erlang.

`rabbitmq_repositories` (default `[]`) is a list of extra apt repositories, each written with
`ansible.builtin.deb822_repository`. An entry has `name`, `uris`, `suites`, `components` and
`signed_by`, and optionally `architectures`; these are the module's own option names. The module
installs `python3-debian` itself (`install_python_debian`). With extra repositories, the package task
refreshes the apt cache on every run (decision 2); without them the one-hour cache time stays.

Two example files show the opt-in for RabbitMQ 4.4, `tests/opt-in-ubuntu.yml` and
`tests/opt-in-debian.yml`; the README links to them, so the tested text is the documented text. Both
use the server repository. Ubuntu also needs the Erlang repository, because its own Erlang 25 is too
old for 4.x. The examples also set `rabbitmq_packages` to `rabbitmq-server=4.4.*`, so a new server
does not get a later series. Erlang needs no pin: the 4.4.1 package refuses Erlang 30 and later. The
README also states:

- the version in `rabbitmq_packages` binds the role only; `apt upgrade` can still move to a new
  series, unless the administrator holds the package;
- the Erlang repository is Intel/AMD only, so the Ubuntu example does not work on ARM;
- upstream community support has ended for 3.12 and 4.0, so fixes come from Ubuntu and Debian;
- moving a server from 3.12 to 4.4 later goes through 3.13 and 4.2, so choose before installing.

### 2. Removed variables

`rabbitmq_ppa_repo`, `rabbitmq_ppa_key`, `rabbitmq_ppa_key_id` and `rabbitmq_default_conf` leave
`defaults/`. The role's first task, tagged `always`, fails when one of them is set to anything but
null, and names the replacement. Null passes, because in the old role null meant "do nothing" for
each of these variables, and nothing is what still happens.

### 3. Service settings

`rabbitmq_service_conf` (default null) is a list of lines for the `[Service]` section, for example
`LimitNOFILE=100000`. The role writes them to
`/etc/systemd/system/rabbitmq-server.service.d/ansible.conf`, not to `override.conf`, because
`systemctl edit` owns that name. A change restarts the broker. Both the restart handler and the
service task reload systemd's units first. The handler does so too when the broker stays stopped, so
a change made then counts at the next start.

### 4. Configuration

`rabbitmq_conf`, `rabbitmq_env_conf` and the two plugin lists keep their names, shapes and files.
`rabbitmq_conf` still becomes `/etc/rabbitmq/rabbitmq.config`. RabbitMQ calls that format
deprecated, but 4.4 reads it, and it takes precedence over `rabbitmq.conf`.

The plugin tasks use `community.rabbitmq.rabbitmq_plugin`. When a plugin list is set, the role first
runs `rabbitmq-diagnostics check_running`, which never counts as a change or a failure. If the
broker answers under its configured name, plugins change online and work at once, as today: a play
may use the management API in its next task. Otherwise they change offline and work after the next
start.

### 5. A stopped broker

`rabbitmq_service_state: stopped` is documented but does not hold today: the restart handler starts
the broker again at the end of the play. With `stopped` the handler only reloads systemd's units,
and installing the package does not start the broker.

### 6. Current syntax

- `import_tasks` replaces `include`, with the tags `package`, `configuration` and `service` as they
  are. Full module names, `true`/`false`, quoted modes, and one apt call with the package list.
- The handler gets a lint-clean name and `listen: rabbitmq_restart`, so playbooks that notify
  `rabbitmq_restart` still work.
- `meta/main.yml`: `min_ansible_version: "2.21"` (the version tested), Ubuntu `noble`, Debian
  `trixie`, `galaxy_tags` instead of `categories`, and the Galaxy name `rabbitmq` stated.

### 7. Tests and CI

The controller runs inside the target container, so the same commands work on hercules and in CI:

- `tests/requirements.txt` pins `ansible` and `ansible-lint`, in one place.
- `tests/Dockerfile` takes the base image as an argument and adds systemd and the pinned `ansible`.
- `tests/test.yml` applies this checkout's role (`{{ playbook_dir }}/..`) with every setting of
  done-when 1. It is also the syntax-check target.
- `tests/verify.yml` asserts the results on the running broker, not on file contents.
- `tests/integration.sh <base image> [opt-in file]` builds, runs the cases below and removes its
  container.
- `.github/workflows/ci.yml` runs on every pull request: one job for syntax check and lint, one job
  per system for `integration.sh`.
- `.github/workflows/opt-in.yml` runs `integration.sh` with the opt-in files, only on pull requests
  that change those files, `tasks/package.yml` or the workflow itself. GitHub's runners are real
  Intel machines.
- Both workflows have read-only permissions and pin actions by commit id.

| Case | Passes when | Where |
|---|---|---|
| Each removed variable set | the run fails, names the replacement, installs nothing | CI |
| Each removed variable null | the run passes the check | CI |
| All settings, first run | `verify.yml` passes; a playbook's own `rabbitmq_restart` handler ran | CI |
| The same, second run | `changed=0` | CI |
| New plugin on the running broker | its port answers in the same play, before the restart | CI |
| `stopped`, run twice | the service is inactive; the second run is `changed=0` | CI |
| Empty package and plugin lists; check mode | `changed=0` | CI |
| Still `stopped`, new plugin, service settings that block a start | inactive, the plugin is enabled, systemd has the settings | CI |
| `started` again with a new open-files limit | the broker has the new plugin and the new limit | CI |
| New server, `stopped` | the broker never ran | CI |
| Any run above | the output holds no `DEPRECATION WARNING` | CI |
| Opt-in repositories unchanged, fresh index without them | the next run installs 4.4 | opt-in workflow |
| Each opt-in example | `verify.yml` passes and the version is 4.4 | opt-in workflow |

Each case must fail when the change it covers is reverted; I check that once per case.

## What changes for users of the role

The README gets this list:

1. RabbitMQ comes from the distribution instead of rabbitmq.com. On Ubuntu that is 3.12.
2. The four removed variables stop the run, unless they are null. `rabbitmq_repositories` and
   `rabbitmq_service_conf` replace them.
3. Only Ubuntu 24.04 and Debian 13 are supported, from ansible-core 2.21, with the
   `community.rabbitmq` collection.
4. `rabbitmq_service_state: stopped` now leaves the broker stopped.
5. A server that ran the old role still has
   `/etc/apt/sources.list.d/www_rabbitmq_com_debian.list`, which breaks `apt update`. Delete it by
   hand; the role does not.

## Rejected

- The RabbitMQ team's packages by default: Michael's answer 1.
- Keeping `rabbitmq_ppa_repo` as one string: 4.4 on Ubuntu needs two repositories, and one-line
  entries have no module that outlives ansible-core 2.25.
- Moving `rabbitmq_conf` to `rabbitmq.conf` or `advanced.config`: no current version forces it.
- Molecule: another dependency for what one short script does.
- The opt-in case on every PR: each one would then depend on RabbitMQ's servers.
- The opt-in case on hercules: emulation breaks Erlang 29, so a result there proves little.

## Risks

- **A later RabbitMQ drops the old config format.** Only opt-in users get new series; the
  distributions stay on 3.12 and 4.0. The README names the versions tested.
- **The opt-in on Ubuntu is proven only once the PR's workflow runs.** On hercules the packages
  install and the 4.4.1 broker reads the role's config, but only with Erlang's flag for emulated
  processors. The combination is the one RabbitMQ documents for Ubuntu 24.04.

## Decisions made without you

1. **A deprecation warning that is not the role's.** ansible 14.2.0 installs the newest
   `cryptography`. Since version 51 (2 December 2026) that library prints "DSA is deprecated" each
   time Ansible starts, with any role or none.
   - Options: pin an older `cryptography`, a dependency the mandate does not name; drop the check
     for warnings; filter this one message.
   - Taken: `tests/lint.sh` (syntax check and `ansible-lint --strict`, for CI and by hand) and
     `tests/cases.sh` leave that one message out and fail on any other output that contains
     "deprecat". The exit codes of the tools still count.
   - To reverse: remove the "DSA is deprecated" exception from both scripts, and pin `cryptography`
     below 51 in `tests/requirements.txt` and in the `pip install` line of `tests/Dockerfile`.
2. **When the package index is refreshed.** The signed design refreshed it whatever its age only in
   the run that changes a repository. If that refresh fails, a second run within the hour finds the
   repositories unchanged and the index "fresh". With a plain `rabbitmq-server` it then installs
   the distribution's version, and no later run corrects that.
   - Options: keep the design and leave the fault; refresh on every run that has extra repositories.
   - Taken: refresh on every such run. It costs one `apt update` per run, only with
     `rabbitmq_repositories`, and such a run needs those servers to answer.
   - Test: the opt-in runs first write the repositories without installing a package. The index then
     looks fresh but lacks them, and the next run, which finds them unchanged, must install 4.4.
   - To reverse: register the repository task again and make `cache_valid_time` depend on its result.
