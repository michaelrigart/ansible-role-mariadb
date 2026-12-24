# Modernize the MariaDB role: implementation plan

> **For agentic workers:** the line's own session implements every task (small and tightly
> coupled), under the `plan-run` skill. Steps use checkboxes.

**Goal:** the role installs and configures MariaDB on Ubuntu 24.04 and Debian 13 with current
Ansible, and CI proves it on every PR.

**Architecture:** the role keeps its files and tags. The database login is set once, in
`tasks/main.yml`. One script, `tests/run.sh`, starts a primary and a replica in systemd containers,
applies the role twice and verifies the result; CI and local runs both use it.

**Tech stack:** ansible 14.2.0 (ansible-core 2.21), `ansible.mysql` 5.x, ansible-lint 26.11.1,
Docker, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-design.md`

**Status:** completed, do not run again; https://github.com/michaelrigart/ansible-role-mariadb/pull/1

## Global constraints

- Touch only this repository, on `feat/modernize`.
- Supported: Ubuntu 24.04 (`noble`) and Debian 13 (`trixie`), distribution packages only.
- Public variable names, the tags (`package`, `configuration`, `replication`, `service`) and the
  handler name `mariadb_restart` keep working; exceptions are only those the spec lists.
- No dependency beyond the mandate's list.
- Every `register` name starts with `mariadb_`. File modes are quoted. Every module name is fully
  qualified.
- No password reaches Ansible's output. A password goes only into a module parameter that Ansible
  hides itself (`password`); a task that passes one any other way has `no_log`. No
  loop item holds one: a label is not enough, because a failed item is printed whole.

## Review focus

1. A root or replication password with quotes, `%`, `$` or a backslash: it is set as typed and works.
   (Tasks 1 and 2, the test's passwords)
2. A numeric root password, as the old default was: it works like a string. (Task 3)
3. A host whose name is `localhost`: "remove root at the host's name" must not remove
   `root@localhost`. (Task 3)
4. A `master` without `mariadb_replication_user`: no error, no users. (Task 3)
5. A primary whose binary log is off: the run fails with that reason, and the replica is left
   unconfigured. (Task 3)

---

### Task 1: The role without replication, and its test

**Depends on:** nothing.

**Files:**
- Create: `tests/Dockerfile`, `tests/run.sh`, `tests/seed.yml`, `tests/verify.yml`,
  `tests/group_vars/mariadb.yml`,
  `tests/host_vars/mariadb-primary.yml`, `tests/host_vars/mariadb-replica.yml`
- Rewrite: `tests/inventory`, `tests/test.yml`, `tasks/main.yml`, `tasks/package.yml`,
  `tasks/configuration.yml`, `handlers/main.yml`, `meta/main.yml`, both templates
- Modify: `defaults/main.yml`

**Interfaces (used by tasks 2 and 3):**
- `tests/run.sh <image>`: exit 0 when everything passed. Container names are
  `$MARIADB_TEST_PREFIX-primary` and `-replica`, where the script sets
  `MARIADB_TEST_PREFIX=mariadb-role-<image with : and / as ->`, so both systems can run at once.
- Inventory group `mariadb`, hosts `mariadb-primary` and `mariadb-replica`. These are also the
  containers' names on their network, so a host can be both `delegate_to` and `primary_host`.
- `tasks/main.yml`: the block with `module_defaults` for `group/ansible.mysql.all` (`login_user`,
  `login_password`, `login_unix_socket`), into which task 2 adds replication.
- Handler `Restart mariadb`, `listen: mariadb_restart`.

- [x] **Step 1: Write the test.**
  - `tests/Dockerfile`: `ARG IMAGE`, `FROM ${IMAGE}`; installs `python3 python3-apt systemd
    systemd-sysv` without recommends; removes `/usr/sbin/policy-rc.d`, which would stop the package
    from starting the server as on a real host; runs `/sbin/init`.
  - `tests/run.sh`: `set -eu`; builds, creates the network, starts both containers, waits at most 60
    seconds for systemd, runs `tests/test.yml` twice, fails when the second recap has a `changed=`
    other than 0, runs `tests/seed.yml`, `tests/test.yml` once more and `tests/verify.yml`. A trap
    removes containers and network on every exit.
  - `tests/seed.yml` creates on the replica what the role must remove, because a fresh install has
    none of it: the anonymous user at `localhost` and at the host's name, root at the host's name,
    and the `test` database. It checks that all four exist. Only on the replica: on the primary the
    removals would also reach the replica through the binary log, and fail there.
  - `tests/group_vars/mariadb.yml`: reads the role's own default `mariadb_config_files` from
    `defaults/main.yml`, so the test covers the defaults, and adds one file per host with
    `server_id` (primary 1, replica 2); on the primary also `log_bin = mysql-bin` and
    `bind-address = 0.0.0.0`.
  - The primary sets `mariadb_root_password` to a value containing `'`, `"`, `%s`, `$` and `\`. The
    replica sets none.
  - `tests/test.yml` applies the role by path, with `# noqa: role-name[path]`, because the
    checkout's folder name differs per worktree.
  - `tests/verify.yml` asserts, per the spec's Tests table:

    | Host | Assertion |
    |---|---|
    | both | service `mariadb` is active and enabled |
    | both | `mariadb -NBe 'SELECT CURRENT_USER()'` as root, no password: `root@localhost` |
    | primary | as `nobody`, over `127.0.0.1`, with the password: `root@localhost` |
    | replica | as `nobody`, over `127.0.0.1`, with `123456789` and with none: fails with `Access denied for user 'root'` |
    | both | `mariadb-binlog --version` exits 0 |
    | both | `@@max_binlog_size` is `104857600`; `@@server_id` is the host's |
    | both | `mariadb --defaults-file=/etc/mysql/debian.cnf -NBe 'SELECT CURRENT_USER()'`: `root@localhost` |
    | both | the journal of the current server start has no `Can't create file` |
    | both | no account with an empty name, none for root except at `localhost`, no `test` database |

- [x] **Step 2: Run it against the unchanged role.** `tests/run.sh debian:13`. Expected: FAIL, the
  role does not parse (`ansible.builtin.include` was removed).

- [x] **Step 3: Write the role.**
  - `tasks/package.yml`, two tasks. Server: `mariadb-server` (with `=<version>` when
    `mariadb_server_pkg_version` is set) and `python3-pymysql`; client: `mariadb-client` likewise.
    `state` is `present` for a pinned version, else the `_pkg_state` variable.
  - `tasks/configuration.yml`, in this order: main file; sub files (label: the file name); start
    `mariadb` unless the wanted state is `stopped`; `stat` the socket; then a block, only when the
    socket exists, with the accounts:
    1. with a root password set, one `SELECT` on `mysql.global_priv` that counts `root@localhost`
       with plugin `mysql_native_password`, `authentication_string = PASSWORD(%s)` and a
       `unix_socket` method; `no_log`; it also runs in check mode;
    2. when that count is 0, `ALTER USER root@localhost IDENTIFIED VIA mysql_native_password USING
       PASSWORD(%s) OR unix_socket`; `no_log`. The password is passed as a positional argument,
       cast to a string;
    3. remove the anonymous user at `localhost` and at the host's name;
    4. remove root at the host's name, unless that name is `localhost`;
    5. remove the `test` database.
  - `tasks/main.yml`: imports with their present tags; the login block has no `when`. The service
    task stays last and uses `mariadb`.
  - `handlers/main.yml`: skipped when the wanted state is `stopped`.
  - `defaults/main.yml`: the changes in the spec's Configuration section; both `_pkg_state` values
    `present`; `mariadb_root_password` empty; `mariadb_replication_user: []`; no
    `mariadb_root_config`.
  - Templates: `items()` for `iteritems()`; the rendered output stays the same.
  - `meta/main.yml`: as in the spec, plus `role_name: mariadb` and `namespace: michaelrigart`, which
    lint needs because the folder name is not the role's name.

- [x] **Step 4: Run it.** `tests/run.sh debian:13` and `tests/run.sh ubuntu:24.04`, at the same
  time. Expected: exit 0 for both.

- [x] **Step 5: Lint.** `ansible-playbook -i tests/inventory --syntax-check tests/test.yml` and
  `ansible-lint --strict`, on everything but `tasks/replication.yml`. Expected: no findings.

- [x] **Step 6: Commit** the test and the role together; the old role cannot run under any test.
  Then a task review by `sp-reviewer`: it handles root's login, and later tasks use its interfaces.

### Task 2: Replication

**Depends on:** task 1 (the login block, the handler, the test).

**Files:**
- Rewrite: `tasks/replication.yml`
- Modify: `tasks/main.yml`, `tests/verify.yml`, both files in `tests/host_vars/`

- [x] **Step 1: Extend the test.** Primary: `mariadb_role: master` and one replication user.
  Replica: `mariadb_role: slave`, `mariadb_replication_master: mariadb-primary` and the same user.
  The user's password contains `'`, `"`, `%s` and `\`.
  `tests/verify.yml` writes a row on the primary, then asserts on the replica that both threads read
  `Yes` and that the row arrives within 30 seconds.
- [x] **Step 2: Run it.** Expected: FAIL in `verify.yml`, no replica status.
- [x] **Step 3: Write it.**
  - `tasks/main.yml`: inside the login block, after the configuration import: `meta:
    flush_handlers`, then the import of `replication.yml`. Both only when `mariadb_role` is defined
    and `mariadb_service_state` is not `stopped`; tags `configuration` and `replication`.
  - `tasks/replication.yml`: the spec's Replication section.
    - Users: `mysql_user`, looping over the names and looking each password up by the loop's index.
    - Status: `mysql_replication` with `getreplica`, and with `getprimary`, delegated and failing
      unless `Is_Primary`.
    - Pointing the replica: `mysql_query` with `CHANGE MASTER TO MASTER_HOST=%s, MASTER_USER=%s,
      MASTER_PASSWORD=%s, MASTER_LOG_FILE=%s, MASTER_LOG_POS=%s` and positional arguments, `no_log`
      and `changed_when: true` (the module does not count this statement as a change). Not the
      module's `changeprimary`: it puts values into the statement unescaped, so a quote or a
      backslash in the password breaks it. Checked with and without `NO_BACKSLASH_ESCAPES`.
    - Start: `mysql_replication` with `startreplica` and `fail_on_error: true`.
- [x] **Step 4: Run it** on both systems at the same time. Expected: exit 0, second run `changed=0`.
- [x] **Step 5: Lint, then commit.** The controller's own check; no later task builds on it.

### Task 3: The cases the test does not cover

**Depends on:** tasks 1 and 2.

**Files:** none, unless a case fails; a failing case is fixed in the file that owns it, test first.

- [x] **Step 1:** in containers kept from the same image, one system each, check and record:

  | Case | Expected |
  |---|---|
  | Server and client pinned to the available version | installed; second run `changed=0` |
  | Root password changed | new one works, old one refused, socket login works |
  | Root with a password and no socket login | the run succeeds and restores socket login |
  | Numeric root password | works; second run `changed=0` |
  | Host named `localhost` | `root@localhost` still exists |
  | Client only (`mariadb_server_install: false`) | client installed, no server, no database task |
  | `master` without `mariadb_replication_user` | succeeds |
  | Primary with the binary log off | fails naming the binary log; replica not configured |
  | Replica configured but stopped | the next run starts it |
  | Replica with `sql_mode = NO_BACKSLASH_ESCAPES` and the test's password | replication runs |
  | Fresh pair with `stopped`, twice, then a changed root password, then `started` | second run `changed=0` and server down; after `started`: replication runs and the new password works |
  | `--check --diff` on a configured host with one changed setting | shows the change, no failure |

- [x] **Step 2: Commit** any fix, one commit per cause.

### Task 4: CI, collection requirement and README

**Depends on:** tasks 1 and 2.

**Files:**
- Create: `.github/workflows/ci.yml`, `requirements.yml`
- Rewrite: `README.md`

- [x] **Step 1: `requirements.yml`:** collection `ansible.mysql`, version `>=5.0.0,<6.0.0`.
- [x] **Step 2: `.github/workflows/ci.yml`:** `on: pull_request`; `permissions: contents: read`;
  Python 3.13; `pip install ansible==14.2.0 ansible-lint==26.11.1`; `persist-credentials: false`.
  - `actions/checkout` at `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1),
    `actions/setup-python` at `6d4fd22b20465ccc0f7354476588e8df7c9ca0e0` (v7.1.0).
  - Job `lint`: the syntax check, whose output must not contain `DEPRECATION WARNING`, then
    `ansible-lint --strict`.
  - Job `role`: matrix `ubuntu:24.04` and `debian:13`, `fail-fast: false`, `tests/run.sh`.
- [x] **Step 3: README:** requirements, every variable with its default and meaning, an example with
  a root password and one with replication, how to run the tests, and "Upgrading" with the ten
  points of the spec's Changes for users.
- [x] **Step 4: Verify:** both lint commands pass on the whole repository; a deliberate
  `include:` and a deliberate deprecated call each make the lint job's commands fail, then are
  reverted.
- [x] **Step 5: Commit.**

### Finish

- [x] Run the full suite on the final commit: both lint commands and `tests/run.sh` for both images.
- [x] `change-facts origin/master...HEAD` against the spec's size estimate.
- [x] Final review by `sp-architect`, Codex's pre-merge review, spec status `Implemented`.

Then push and open the PR. Its CI result is on the PR, not in this plan.
