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
- Today's `ansible-lint --strict` has no profile and is online. The shared settings are offline with the
  profile `production`. The profile drops the rules `args`, `complexity`, `event-query`, `loop-var-prefix`
  and `run-once`; offline drops the check of the role's name on Galaxy and that a collection satisfies
  `requirements.yml`. `tests/run.sh` therefore also runs two lints without the shared settings. The
  offline one keeps the five rules. It is the exact command that the spec requires before a release, in
  the second entry of its section "Decisions made without you" (in aliases since `d231b8c`). The online
  one is today's command and keeps the check of the name.
- The online lint can download a collection the playbooks never load, so the script first checks that the
  installed one satisfies `requirements.yml`.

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
- [x] **Step 2:** Before it builds the image it runs three checks. `ansible-galaxy collection install
  --offline -r requirements.yml` installs nothing and succeeds only when the collection that Ansible
  loads satisfies the file. `ansible-lint --strict --offline --config-file /dev/null` runs every default
  rule with none of the settings in `.ansible-lint`. The same without `--offline` is today's lint.
- [x] **Step 3:** With a stand-in `docker` first on the `PATH` that records its calls and fails: without an
  argument and with two, the script exits non-zero and never calls the stand-in. The same with each of
  these, which `tests/lint.sh` accepts: `pth` for `path` in the `stat` task of
  `tasks/configuration.yml`, no `namespace` in `meta/main.yml`, and `>=4.0.0,<5.0.0` in `requirements.yml`.
  The same with the files as they are and an `ansible.mysql` 4.0.0 in `~/.ansible/collections`, which
  Ansible loads instead of the bundled 5.2.1. Without it the script reaches the build. Restore the files.
  `sh -n tests/run.sh` passes.
- [x] **Step 4:** Commit: `Keep today's full lint in the test script`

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
- [ ] **Step 2:** Push the branch and open the PR, with the table below and a link to the spec. It needs no
  hold: aliases `v1.0.0` is published, and the shared files equal those of that tag. `lint`, both `role`
  jobs and `ci` are green; `publish` is skipped.
- [ ] **Step 3:** Push one commit with `test_server_id: 3` in `tests/host_vars/mariadb-replica.yml`. Both
  `role` jobs fail at `Read values the role configured` and `ci` turns red, not skipped. Then put the
  branch back on the reviewed head with `--force-with-lease`, and wait for green.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` | `tests/lint.sh`, every playbook in `tests/` |
| No deprecation warning in the syntax check | `tests/lint.sh`, in `ansible-lint` too |
| `ansible-lint --strict`, online, with `args`, `complexity`, `event-query`, `loop-var-prefix` and `run-once` | `tests/run.sh`, on both systems; also `tests/lint.sh` with the shared settings |
| `tests/run.sh` in `ubuntu:24.04` and `debian:13`: a first run, a second run that changes nothing, the result, and all three again after an upgrade | the same, unchanged |
| Ansible 14.2.0 | 14.7.0 |
| On pull requests | the same, and on pushes to `main` and version tags |
