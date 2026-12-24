# Modernize the MariaDB role

**Date:** 2026-12-24
**Status:** In progress
**PR:** https://github.com/michaelrigart/ansible-role-mariadb/pull/1
**Sign-off:** Michaël Rigart, 2026-12-24, in the line's pane: "I follow your recommendations"
**Size:** about 350 lines of non-test code, added plus deleted: every file under `tasks/`,
`defaults/`, `handlers/`, `meta/` and `templates/` (about 330 lines today, many rewritten in place)
and one new workflow. Tests, README and records are not counted. One increment.

## Summary

- The role works again on current Ansible (ansible 14.2, ansible-core 2.21) and is correct on Ubuntu
  24.04 (MariaDB 10.11) and Debian 13 (MariaDB 11.8), with the distribution's own packages.
- Done when a first run succeeds and a second changes nothing on both systems, replication
  included; syntax check and lint pass without deprecation warnings; and CI runs all of it per PR.
- Michael's choices: no default root password, so root logs in over the socket only until one is
  set; CI also runs the role for real on both systems; the dependencies named in the mandate.
- What changes for a playbook that uses the role is listed under Changes for users.

## Mandate

- **Goal.** The role installs and configures MariaDB on Ubuntu 24.04 and Debian 13 with current
  Ansible, and CI proves it on every PR.
- **Done when.**
  1. On both systems the first run of `tests/test.yml` succeeds, the second reports `changed=0`, and
     `tests/verify.yml` passes. Together they cover root login, the config files and
     primary/replica replication.
  2. `ansible-playbook --syntax-check` and `ansible-lint` pass with no deprecation warnings.
  3. A GitHub Actions workflow runs 1 and 2 on every PR, and is green on this one.
- **May touch.** This repository, on `feat/modernize` only. No other repository, never `master`.
- **Increments.** One.
- **Dependencies.**
  - Role: the `ansible.mysql` collection, `>=5.0.0,<6.0.0`
    (https://galaxy.ansible.com/ui/repo/published/ansible/mysql/; ansible 14.2.0 ships 5.1.0). On
    the managed host `python3-pymysql`, from the distribution, replaces `python-mysqldb`.
  - CI: `ansible` 14.2.0 (https://pypi.org/project/ansible/), `ansible-lint` 26.11.1
    (https://pypi.org/project/ansible-lint/), `actions/checkout` v7.0.1
    (https://github.com/actions/checkout), `actions/setup-python` v7.1.0
    (https://github.com/actions/setup-python).
  - Test images: `ubuntu:24.04` and `debian:13` from Docker Hub.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. Another old default turns out to fail on one of the systems: I remove or rename only that line
     and list it in the README.
  2. A lint rule conflicts with a public name: the name stays, with an exception on that line.
  3. systemd containers do not run on GitHub's runners as they do locally: I change how the
     containers are started, not what is tested.
  4. A newer ansible release exists (15.1.0 does): the pins stay as signed.

## What is wrong today

Tested in systemd containers of both systems, except where noted as read from the code.

| Part | Today | Effect on a current system |
|---|---|---|
| `include:` | removed from ansible-core | the role does not parse |
| Root password | `mysql_user` with `password` | fails without the socket path; with it, it removes root's socket login, so the next task and every later run fail, and so do Debian's own maintenance commands (`/etc/mysql/debian.cnf` logs in as root without a password) |
| Default password | `123456789` | once applied, any local user can log in as database root over TCP |
| Replication modes | `getslave`, `getmaster`, `changemaster` | removed from the module |
| Replica check | expects the module to fail when there is no replica | the module now succeeds with `Is_Replica: false`, so replication would never be set up |
| Replication start | never started explicitly | works only if a later restart happens to start it |
| Stopped server | account tasks run before the service task | with `mariadb_service_state: stopped`, every later run fails, also one that sets it back to `started` (read from the code) |
| Binary log position | read before the config restart | the primary has no binary log yet on a first run |
| `community.mysql` | the collection the old names map to | 5.x is a deprecated redirect to `ansible.mysql` |
| `log_error` default | `/var/log/mysql/error.log` | the directory does not exist; the server logs an error and falls back to the journal |
| `[client] default-character-set` | set in `50-client.cnf` | `mariadb-binlog` refuses to start |
| `lc-messages-dir` default | `/usr/share/mysql` | the directory does not exist on Debian 13 |
| `myisam-recover` default | shortened option name | works, with a notice that it can break |
| Client version pin | package `mariadb_client` | no such package (read from the code) |
| Server version pin | installs no Python driver | the database tasks cannot run (read from the code) |
| Templates | `iteritems()` | fails on Python 3 (read from the code) |
| `mariadb_root_config` | documented, never used | none; its default names an undefined variable |

## Design

**Packages.** The distribution's packages, as today; the role adds no repository. `mariadb-server`
and `mariadb-client` keep their install, version and state variables. A pinned version is installed
with `state: present` and covers the packages that belong to it (Decisions made without you, 1).
`python3-pymysql` is installed whenever the server is.

**Database login.** `tasks/main.yml` sets the login once, with `module_defaults` for the
`ansible.mysql` group on a block around the configuration and replication imports: user `root`,
the socket `/run/mysqld/mysqld.sock`, and `mariadb_root_password` when it is set. This one login
was tested to work in every state a host can be in: fresh, socket plus password, and password only.
The block carries no `when`; each import keeps its own.

**Root password.**
- Not set (the new default): the role leaves the root account as it is, which on a fresh install
  means socket login for the system's root user only.
- Set: the role compares the account with the wanted state and, only when it differs, runs
  `ALTER USER root@localhost IDENTIFIED VIA mysql_native_password USING PASSWORD(…) OR unix_socket`
  through `mysql_query`. Password login works, and socket login stays. Both tasks use `no_log`.
- Unsetting it later does not remove a password that was set. The README says so.

**Configuration.** Both templates and both variables (`mariadb_config`, `mariadb_config_files`)
stay. Four default lines change, because each fails or points nowhere on a current system:

| Default | Change |
|---|---|
| `log_error` | removed; the server logs to the journal, as both distributions intend |
| `lc-messages-dir` | removed; the server knows its own path |
| `[client] default-character-set` | removed; `[mysql]` still sets it for the command-line client |
| `myisam-recover` | written in full as `myisam-recover-options`, same value |

The empty `mariadb-10.0` section goes too. All other defaults keep their values, also where the
distribution now ships others (`thread_stack`, the query cache): they still work.

The anonymous users, root at the host's name and the `test` database are still removed. The
separate `FLUSH PRIVILEGES` task goes: account statements take effect at once.

**Order and service state.** The configuration import writes the files first, then makes sure the
server runs, then handles the accounts. A corrected file can so repair a server that does not start.
- `mariadb_service_state` other than `stopped`: the server is started before the account tasks.
- `stopped`: the role never starts the server. The account tasks run only while its socket exists,
  as on a first install, where the package has just started it. Replication is not set up at all:
  it needs a running server on both sides.

**Restart.** The handler becomes `Restart mariadb`, still listens to `mariadb_restart`, and does
nothing when the wanted state is `stopped`. It runs at the end of the play, as today. Only where
replication is set up does `meta: flush_handlers` run it earlier, between configuration and
replication, so that the binary log is active before its position is read. The service is addressed
as `mariadb` instead of its alias `mysql`.

**Replication.** Set up when `mariadb_role` is defined and the wanted state is not `stopped`. The
role keeps its values `master` and `slave`.
1. On a `master`: create the users in `mariadb_replication_user`, showing only their names.
2. On a `slave` with `mariadb_replication_master` set, read the replica status. Then:
   a. not a replica yet: read the binary log position on the primary (delegated), fail with a clear
      message when its binary log is off, and point the replica at the primary;
   b. just pointed, or one of its two threads reads `No`: start it, with `fail_on_error`.

Step b looks at the threads because the module calls a configured but stopped server a replica, so
a run that broke off after step a would otherwise never be finished. It is conditional because the
module reports a change every time it starts a replica. Tested on both systems: replication runs,
and Debian 13's default TLS verification between the servers passes.
As before, the user supplies `server_id`, `log_bin` and `bind-address` in `mariadb_config_files`.
The primary must have been configured by the role first.

**Metadata.** Platforms are Ubuntu `noble` and Debian `trixie`; `min_ansible_version` is `"2.21"`,
the version it is tested with; `galaxy_tags` replaces `categories`. `requirements.yml` names the
collection, for users who install only ansible-core.

**CI.** `.github/workflows/ci.yml` runs on `pull_request`, with read-only permissions and each
action pinned to the commit of its release. Two jobs:
- `lint`: the syntax check, failing on any `DEPRECATION WARNING` in its output, then
  `ansible-lint --strict`.
- `role`, once per system: `tests/run.sh <image>`, the same script used locally.

## Changes for users

The README lists these under "Upgrading".

1. ansible-core 2.21 and the `ansible.mysql` collection are required.
2. `mariadb_root_password` has no default. A playbook that relied on `123456789` must set it.
3. The password no longer replaces socket login; both work.
4. `mariadb_server_pkg_state` and `mariadb_client_pkg_state` default to `present`; Ansible no longer
   accepts `installed`.
5. The four configuration defaults above. A playbook that sets its own `mariadb_config_files` is not
   affected.
6. On a host with `mariadb_role`, a changed configuration restarts MariaDB during the role, not at
   the end of the play. Handlers already notified by other roles run at that point too.
7. A `slave` with `mariadb_replication_master` set is started when it is configured, and again
   when a later run finds it stopped.
8. With `mariadb_service_state: stopped`, a server that is already down keeps its accounts and
   passwords as they are, and replication is not set up. Both happen on the next run with another
   state.
9. `mariadb_root_config` is gone; it never had an effect.
10. Only Ubuntu 24.04 and Debian 13 are supported. Other versions are untested.

## Tests

`tests/run.sh <image>` builds a small systemd image from `tests/Dockerfile`, starts a primary and a
replica on their own network, runs `tests/test.yml` twice and then `tests/verify.yml`, and removes
what it started, also after a failure.

The primary sets a root password; the replica leaves it unset. That covers both root cases.

| Check | Expected |
|---|---|
| Second run | `changed=0`, `failed=0` on both hosts |
| Primary: root over the socket | logs in without a password |
| Primary: ordinary user with the password over TCP | logs in as root |
| Replica: ordinary user, with `123456789` and with no password | refused |
| Service | active and enabled as `mariadb` |
| Client tools | `mariadb-binlog --version` exits 0 |
| Running server | uses values from the role's files (`max_binlog_size`, `server_id`) |
| Error log | the journal has no "Can't create file" since the last start |
| Replication | both threads run; a row written on the primary appears on the replica |
| Accounts | no anonymous user, no root at the host's name, no `test` database |

Also checked by hand during the run, on one system each: a pinned server and client version, a
changed root password, a host whose root has a password but no socket login,
a replica that was configured but never started, a client-only host, and a fresh primary and replica
run with `mariadb_service_state: stopped` twice and then with `started`, with a changed root
password in between.

## Rejected alternatives

- **`community.mysql`:** deprecated, and its modules are removed in 6.0.0.
- **`mysql_user` for the root password:** it cannot express "password or socket" and removes the
  socket login.
- **A `/root/.my.cnf` with the password:** a secret on disk that socket login makes unnecessary, and
  Debian's maintenance commands would still fail.
- **MariaDB's own package repository:** the role never added one; both systems ship a maintained
  version.
- **The distribution's current defaults instead of the role's:** changes tuning that still works.
- **Molecule:** another dependency for what one short script does.

## Risks

- **An existing server gets new defaults and restarts.** Anyone who runs the role again on a live
  server sees this. It is in the README; `--check --diff` shows the file changes first.
- **The early restart reaches other roles' handlers**, on replication hosts only. Named in the
  README; the alternative is a replica that cannot be configured in one run.
- **A replica stopped on purpose is started by the next run.** Named in the README; `slave` states
  that the host replicates.

## Decisions made without you

1. **A pinned version covers the packages that belong to it.** The programs themselves are in
   `mariadb-server-core` and `mariadb-client-core`, and the packages refuse to be mixed with other
   versions. Checked on Ubuntu 24.04, which offers three versions: `mariadb-server=<older version>`
   alone does not install, and with only the client pinned beside it apt installs the newest server
   program under the older package. The five `mariadb-plugin-provider-*` packages (bzip2, lz4, lzma,
   lzo, snappy), which `mariadb-server` recommends on both systems, belong to it too: left out, they
   arrive in the newest version, the older server refuses to load them and does not restart.
   - Options: pin only the named package, as the signed text said; pin what belongs to it; write an
     apt preferences file.
   - Taken: the second, with one rule for hosts that run both: **where the role installs the server,
     the server's version decides alone.**
     - Server pinned: one apt transaction installs `mariadb-server`, `mariadb-server-core`,
       `mariadb-client` and `mariadb-client-core` in that version, and with them the provider
       packages the host gets or has: all five where apt installs recommended packages, only those
       already installed where `APT::Install-Recommends` is off. The role reads both, apt's setting
       and the installed providers, only for a pinned server. The separate client task is skipped,
       so neither a client pin nor `mariadb_client_pkg_state: latest` can move the server.
     - A client pin that differs from the server's, also when the server has none: the role fails
       with a message that names both variables, before it installs anything. Left to apt, the
       outcome depends on the versions: it refuses, or upgrades the pinned server.
     - Without the server: a client pin installs `mariadb-client` and `mariadb-client-core`.
   - The first option cannot install an older version, and the third leaves a file on the host that
     outlives the variable.
   - To reverse: in `tasks/package.yml`, list only the named package and drop the check
     and the two lookups.
2. **Passwords stay out of the server's own logs.** MariaDB receives a password as part of a
   statement. The primary's binary log kept `ALTER USER root` with the password readable and passed it
   to every replica, whose root then accepted it. The general and the slow query log, when they are
   on, kept root's and the replication user's password.
   - Options: leave it; send only hashes; switch the logging off for the role's own session.
   - Taken: the third. `ALTER USER root` runs with `sql_log_bin = 0`, and every statement that
     carries a password with `sql_log_off = 1` and `slow_query_log = 0`. Ansible has no filter for
     MariaDB's hash, `CHANGE MASTER` needs the password itself, and the module that creates the
     replication user sends the password to the server to hash it.
   - A user notices one thing: a root password set on a primary no longer reaches its replicas. Each
     host gets its own, as Root password above says. The README names it under Upgrading.
   - Checked in CI on both systems: the test servers run with the general and the slow query log on
     and a threshold of zero. After a fresh installation and again after the upgrade step, neither
     password may appear in either log or in the primary's binary log, and each log must hold an
     ordinary statement of the test.
   - To reverse: drop `session_vars` from the tasks that set a password.
