# Standard CI for the mariadb role

> **For agentic workers:** the line's own session does these tasks in order; they are small and build
> on each other. Steps use checkboxes for tracking.

**Goal:** the mariadb role runs the standard CI, loses no check, and is ready to publish from a tag.

**Spec:** step 3 of
[One standard CI and Galaxy release for the 26 roles](https://github.com/michaelrigart/ansible-role-aliases/blob/609a894b6ab9e0be755699931f11b58093425dab/docs/superpowers/specs/2026-12-25-standard-ci-design.md)
in `michaelrigart/ansible-role-aliases`, signed in `609a894`

**Status:** Implemented by the pull request from `feat/standard-ci`; the rest of Task 4 runs on that pull
request

## What is special here

- `tests/run.sh <image>` already runs on the host and does every check, from the host, through
  Ansible's Docker connection. Nothing has to run as a script inside a container, so there is no
  `tests/cases.sh`.
- The tests use the collections `ansible.mysql` and `community.docker`, so `tests/requirements.txt`
  also has `ansible==14.7.0`.
- `test.yml`, `seed.yml` and `verify.yml` are playbooks, and the only YAML files directly in `tests/`.
  Nothing moves.
- `meta/main.yml` already has `namespace: michaelrigart`.
- Today's lint job also installs `requirements.yml`, because `ansible-lint` does that unless it is
  offline. A version range that nothing satisfies fails there. The shared settings are offline, so
  `tests/run.sh` takes this check over.

## Global constraints

- `.github/workflows/ci.yml`, `tests/lint.sh` and `.ansible-lint` equal those of aliases, byte for byte
  and with the same file mode.
- Pins, exactly: `ansible==14.7.0`, `ansible-core==2.21.7`, `ansible-lint==26.11.1`,
  `cryptography==50.0.2`. No other dependency.
- `tasks`, `handlers`, `templates`, `defaults` and `vars` do not change.
- Nothing in this plan pushes a tag.
- No container test runs locally: the CI of the pull request runs them, for every image. Local checks are
  `tests/lint.sh`, shell syntax, metadata, and the parts of `tests/run.sh` that come before Docker.

## Task 1: The shared files

**Depends on:** nothing

**Files:** replace `.github/workflows/ci.yml`; create `tests/lint.sh`, `.ansible-lint`,
`tests/requirements.txt`

- [x] **Step 1:** Copy the three shared files from `origin/feat/standard-ci` of aliases, or from its
  `main` once merged, and write `tests/requirements.txt` with the four pins.
- [x] **Step 2:** For each shared file, `git ls-tree` prints the same mode and id here and in aliases.
- [x] **Step 3:** With exactly these versions installed, `tests/lint.sh` passes and names all three
  playbooks. With an unknown play key in `tests/verify.yml`, which today's syntax check does not read,
  it fails. Restore the file.
- [x] **Step 4:** Commit: `Run the standard CI and publish from a version tag`

## Task 2: The test script

**Depends on:** Task 1 (`tests/requirements.txt`)

**Files:** modify `tests/run.sh`

- [x] **Step 1:** Without exactly one argument it prints `usage: tests/run.sh <image>` to stderr and
  exits 1, before it touches Docker.
- [x] **Step 2:** Before it builds the image it runs
  `ansible-galaxy collection install --offline -r requirements.yml`. That installs nothing: it succeeds
  only when the installed collections satisfy the file.
- [x] **Step 3:** With a stand-in `docker` first on the `PATH` that records its calls and fails: without an
  argument, with two, and with `>=99.0.0` in `requirements.yml`, the script exits non-zero and the
  stand-in is never called for a build, a network or a container. With the file as it is, the script
  reaches the build. Restore the file. `sh -n tests/run.sh` passes.
- [x] **Step 4:** Commit: `Check the arguments and the collection versions in the test script`

## Task 3: README

**Depends on:** Task 1 (`tests/requirements.txt`)

**Files:** modify `README.md`

- [x] **Step 1:** Use `michaelrigart.mariadb` in the example, and name `tests/requirements.txt` in the
  Tests section.
- [x] **Step 2:** `MichaelRigart.` appears nowhere in `README.md`, `meta` or `tests`. Galaxy's importer
  0.4.45, in scratch, loads the role: name `mariadb`, namespace `michaelrigart`, no error.
- [x] **Step 3:** Commit: `Use the lower-case Galaxy name in the README`

## Task 4: On GitHub

**Depends on:** Tasks 1 to 3, the final review and Codex's approval

- [x] **Step 1:** The shared files still equal those of aliases; otherwise copy them again before the
  pre-merge review.
- [ ] **Step 2:** Push the branch and open the PR, with the table below and a link to the spec, on hold
  until the first release of aliases is published (`v1.0.0`, or `v1.0.1` if decision 2 of the spec
  applies) and the shared files still match. `lint`, both `role` jobs and `ci` are green; `publish` is
  skipped.
- [ ] **Step 3:** Push one commit with `test_server_id: 3` in `tests/host_vars/mariadb-replica.yml`. Both
  `role` jobs fail at `Read values the role configured` and `ci` turns red, not skipped. Then put the
  branch back on the reviewed head with `--force-with-lease`, and wait for green.
- [ ] **Step 4:** Once that release's `publish` job is green and the shared files equal those on the
  `main` of aliases, end the hold.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` | `tests/lint.sh`, every playbook in `tests/` |
| No deprecation warning in the syntax check | `tests/lint.sh`, in `ansible-lint` too |
| `ansible-lint --strict` | `tests/lint.sh`, `strict: true` in `.ansible-lint`, with the profile `production` |
| `ansible-lint` installs `requirements.yml` | `tests/run.sh`: the installed collections must satisfy it |
| `tests/run.sh` in `ubuntu:24.04` and `debian:13`: a first run, a second run that changes nothing, the result, and all three again after an upgrade | the same, unchanged |
| Ansible 14.2.0 | 14.7.0 |
| On pull requests | the same, and on pushes to `main` and version tags |
