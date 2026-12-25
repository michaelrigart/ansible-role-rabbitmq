# Standard CI for the rabbitmq role

**Status:** Implemented by the pull request from `feat/standard-ci`; Task 3 runs on that pull request

> **For agentic workers:** the line's own session does these tasks in order; they are small and build
> on each other. Steps use checkboxes for tracking.

**Goal:** the rabbitmq role runs the standard CI and is ready to publish from a version tag. Nothing it
checks today is lost, and the workflow for RabbitMQ 4.4 stays.

**Spec:** [One standard CI and Galaxy release for the 26 roles](https://github.com/michaelrigart/ansible-role-aliases/blob/main/docs/superpowers/specs/2026-12-25-standard-ci-design.md)
in `michaelrigart/ansible-role-aliases`, signed in commit `609a894b6ab9e0be755699931f11b58093425dab`;
this is the rabbitmq part of step 4. Michael asked on 2026-12-25 to run all role lines in parallel, so
this plan lives here and not in aliases.

## Special here

- `tests/run.sh` takes an optional second argument, the variables file of an opt-in. `ci.yml` never
  passes it; `opt-in.yml` does.
- The two opt-in files hold variables and are no playbooks, so they move to `tests/vars/`. The README
  links to them and the path filter of `opt-in.yml` names them; both follow.
- The tests need the collection `community.rabbitmq`, so `tests/requirements.txt` keeps `ansible`.
- Ansible runs inside a systemd container, built from `tests/Dockerfile`. It takes its versions from
  `tests/requirements.txt`.
- The profile in the shared `.ansible-lint` switches off default rules that ran here. By
  [decision 2 of the spec's "Decisions made without you"](https://github.com/michaelrigart/ansible-role-aliases/blob/d231b8c5c2cf5eb5d8bee4ee9a81eef409972185/docs/superpowers/specs/2026-12-25-standard-ci-design.md#decisions-made-without-you)
  `tests/run.sh` therefore also runs the old lint command, for `debian:13`.
- `meta/main.yml` already has `namespace: michaelrigart`.

## Global constraints

- `.github/workflows/ci.yml`, `tests/lint.sh` and `.ansible-lint` equal those of aliases byte for byte.
- Pins, exactly: `ansible-core==2.21.7`, `ansible-lint==26.11.1`, `cryptography==50.0.2`,
  `ansible==14.7.0`. No other dependency.
- `tasks`, `handlers`, `templates` and `defaults` do not change. Nothing here pushes a tag.
- The role tests run in GitHub's CI on the pull request, not on hercules. Checks without a container
  (`tests/lint.sh`, shell syntax, YAML, metadata) run locally.

## Task 1: The tests

**Depends on:** nothing

**Files:** copy `tests/lint.sh`, `.ansible-lint`; modify `tests/requirements.txt`, `tests/Dockerfile`,
`tests/cases.sh`, `.github/workflows/opt-in.yml`, `README.md`; rename `tests/integration.sh` to
`tests/run.sh` and `tests/opt-in-{debian,ubuntu}.yml` to `tests/vars/`

- [x] **Step 1:** Copy the two shared files and set the four pins. `tests/lint.sh` now fails on
  `tests/opt-in-debian.yml`, which is no playbook.
- [x] **Step 2:** Move the opt-in files. `tests/lint.sh` passes with
  `Profile 'production' was required, and it passed`. The path filter and matrix of `opt-in.yml` and the
  README's links name the new paths.
- [x] **Step 3:** Rename `integration.sh` to `run.sh`, in `opt-in.yml`, the README and the comment in
  `cases.sh` too. Without an image, or with more than two arguments, it prints
  `usage: tests/run.sh <image> [opt-in file]` and exits 1.
- [x] **Step 4:** The `Dockerfile` installs `ansible` with `tests/requirements.txt` as pip's constraints,
  so that `ansible-core` and `cryptography` have the pinned versions in the container too.
- [x] **Step 5:** Remove the exception for `DSA is deprecated` from `cases.sh`, so that every deprecation
  warning fails again. With the new pins Debian 13 does not print it: a trial passed all 11 cases
  without the exception.
- [x] **Step 6:** `bash -n` accepts the three scripts, and the YAML files parse. Commit.
- [x] **Step 7:** For `debian:13` without an opt-in file, `run.sh` first runs
  `ansible-lint --strict --offline --config-file /dev/null` with `ANSIBLE_DEPRECATION_WARNINGS=true`. A
  finding fails it, and so does a match of the pattern of `tests/lint.sh`, except on a line with
  `DSA is deprecated`. `opt-in.yml` installs no linter, so its runs skip this. Checked with a stand-in for
  `docker`: with `broker_stat` for `broker_state` in `tasks`, `tests/lint.sh` passes and `run.sh debian:13`
  fails; a deprecation warning from the linter fails it too; `ubuntu:24.04` and the opt-in run without it.

## Task 2: The workflow and the README

**Depends on:** Task 1

**Files:** copy `.github/workflows/ci.yml`; modify `README.md`

- [x] **Step 1:** Copy the workflow. `git hash-object` gives the same id as in aliases for all three
  shared files.
- [x] **Step 2:** The README's example uses `michaelrigart.rabbitmq`. `MichaelRigart.` appears nowhere in
  `README.md`, `meta` or `tests`.
- [x] **Step 3:** Galaxy's importer 0.4.45, in scratch, accepts the role as `michaelrigart.rabbitmq`.
- [x] **Step 4:** `tests/lint.sh` passes. Commit.

## Task 3: On GitHub

**Depends on:** Tasks 1 and 2, the final review and Codex's approval

- [ ] **Step 1:** Right before the pre-merge review, compare the shared files with aliases again.
- [ ] **Step 2:** Open the pull request with the table below. `lint`, both `role` jobs, `ci` and both jobs
  of `RabbitMQ 4.4` are green; `publish` is skipped. The logs show 11 cases per `role` job and 3 per
  `RabbitMQ 4.4` job.
- [ ] **Step 3:** Push one commit that expects heartbeat 46 in `tests/verify.yml`. Both `role` jobs fail at
  case 2 and `ci` turns red. Then put the branch back on the reviewed head with `--force-with-lease`, and
  wait for green.
- [x] **Step 4:** The pull request waits until aliases `v1.0.0` is published and the shared files still
  match. Both held before it opened: the publish job was green on 2026-12-25 and the three files equal
  those of the tag, so it never needed a hold.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` | `tests/lint.sh`, also for `tests/verify.yml` |
| `ansible-lint --strict`, all default rules | profile `production` with `strict` in `tests/lint.sh`, and the old command with all default rules in `tests/run.sh debian:13` |
| No line with `deprecat` in the output of either, but for one exception | Ansible's and Python's deprecation warnings still fail `tests/lint.sh`; for the rest, see below |
| No line with `deprecat` in any run of the role, but for one exception | the same, without the exception (Task 1, step 5) |
| `tests/integration.sh` on `ubuntu:24.04` and `debian:13`: 11 cases | `tests/run.sh`, the same cases |
| `RabbitMQ 4.4` with the opt-in files on both systems: 3 cases, on its path filter | the same workflow with `tests/run.sh`; the filter follows the moved files |
| Both on pull requests | the same; `ci.yml` also on pushes to `main` and on version tags |

## What the shared lint pattern leaves out

The shared `tests/lint.sh` fails on `[DEPRECATION WARNING]`, `[DEPRECATED]` and Python's
`…DeprecationWarning`. Today's script fails on any line with `deprecat`. What goes unnoticed is a line
with the word but not in one of the three forms, printed by a syntax check or an `ansible-lint` that
passes. When the playbooks print such a line as they run, `tests/cases.sh` still fails on it. Decision 2 linked above
counts this as no loss. To reverse it, widen the pattern in aliases and copy the
file to all roles.
