Ansible MariaDB Role
====================

An ansible role for installing and configuring MariaDB client / server, with optional
primary/replica replication. It uses the distribution's own packages.

Requirements
------------

- Ubuntu 24.04 (MariaDB 10.11) or Debian 13 (MariaDB 11.8) on the managed host
- ansible-core 2.21
- the `ansible.mysql` collection, version 5. The `ansible` package includes it; with only
  ansible-core, run `ansible-galaxy collection install -r requirements.yml`

Role Variables
--------------

| Variable | Default | Meaning |
|---|---|---|
| `mariadb_server_install` | `true` | Install and manage the server |
| `mariadb_server_pkg_version` | empty | Install this exact version, for example `1:10.11.7-2ubuntu2`, of the server and the client |
| `mariadb_server_pkg_state` | `present` | `present` or `latest`, when no version is set |
| `mariadb_client_install` | `true` | Install the client |
| `mariadb_client_pkg_version` | empty | The same for the client, on a host without the server |
| `mariadb_client_pkg_state` | `present` | `present` or `latest`, when no version is set |
| `mariadb_service_state` | `started` | Wanted state of the service. See below for `stopped` |
| `mariadb_service_enabled` | `true` | Start the service at boot |
| `mariadb_root_password` | empty | Password for `root@localhost`. See below |
| `mariadb_config` | see `defaults/main.yml` | Sections and lines of `/etc/mysql/mariadb.cnf` |
| `mariadb_config_files` | see `defaults/main.yml` | The other configuration files: `name`, `location` under `/etc/mysql`, and `config` with sections and lines |
| `mariadb_role` | not set | `master` or `slave`. Leave it out for a standalone server |
| `mariadb_replication_master` | not set | On a `slave`: the primary. The name must be the primary's name in the inventory and must resolve on the replica |
| `mariadb_replication_user` | `[]` | Replication users, each with `name` and `password`. A `master` creates all of them; a `slave` uses the first |

**Root login.** The system's root user logs in to MariaDB over the socket, without a password. That
always keeps working. Set `mariadb_root_password` to allow a password as well, also for other system
users and over TCP. It applies to that host only: a replica needs the variable too. Removing the
variable later does not remove the password. Characters outside Latin-1, such as `€`, do not work in
it. The role always logs in as `root`; a user or socket in `/root/.my.cnf` is ignored.

**Socket.** The role logs in at `/run/mysqld/mysqld.sock`, so leave the server's `socket` setting
there.

**Stopped servers.** With `mariadb_service_state: stopped` the role never starts the server. While it
is down, its accounts and passwords stay as they are, and replication is not set up. Both happen on
the next run with another state.

**Pinned versions.** On a host with the server, set only `mariadb_server_pkg_version`; it covers the
client too. The role fails when `mariadb_client_pkg_version` says something else there.

**Check mode.** On a host that does not have the packages yet, `python3-pymysql` included, `--check`
stops at the first task that needs them, after it has shown the changes to the files.

Example Playbook
----------------

```yaml
- hosts: servers
  become: true
  roles:
    - role: michaelrigart.mariadb
      vars:
        mariadb_root_password: "{{ vault_mariadb_root_password }}"
```

Replication needs a server id on both sides, and on the primary a binary log and an address the
replica can reach. `mariadb_config_files` replaces the default list, so copy the entries you want to
keep from `defaults/main.yml`. Run the role on the primary first, or on both in one play.

```yaml
# host_vars of the primary, db1
mariadb_role: master
mariadb_replication_user:
  - name: replicator
    password: "{{ vault_mariadb_replication_password }}"
mariadb_config_files:
  - name: 90-replication
    location: mariadb.conf.d
    config:
      mysqld:
        - server_id = 1
        - log_bin = mysql-bin
        - bind-address = 0.0.0.0

# host_vars of the replica: the same user, server_id = 2, no log_bin, and
mariadb_role: slave
mariadb_replication_master: db1
```

The role starts replication at the primary's current position. It does not copy data that is already
there. A replica keeps the primary, user and password it was first given, also when the variables
change later.

The role does not wait for the replica to reach the primary, so check it once:
`mariadb -e 'SHOW REPLICA STATUS\G'` must say `Yes` for both threads. `Connecting` comes with the
reason in `Last_IO_Error`. A Debian 13 replica only connects with TLS. An Ubuntu 24.04 primary does
not offer that until you give it a certificate, issued for its name and trusted by the replica.

If a run fails after it changed the configuration files, MariaDB still runs with the old ones and the
next run does not restart it. Restart it yourself.

Upgrading
---------

What changes for a playbook that used the role before it supported ansible-core 2.21:

1. ansible-core 2.21 and the `ansible.mysql` collection are required.
2. `mariadb_root_password` has no default. A playbook that relied on `123456789` must set it.
3. The root password no longer replaces socket login; both work. The role always logs in as
   `root`, whatever user or socket `/root/.my.cnf` names. A password set on a primary no longer
   reaches its replicas.
4. `mariadb_server_pkg_state` and `mariadb_client_pkg_state` default to `present`. Ansible no longer
   accepts `installed`.
5. In the default configuration, `log_error`, `lc-messages-dir` and the client section's
   `default-character-set` are gone, and `myisam-recover` is now `myisam-recover-options`. The server
   logs to the journal. A playbook with its own `mariadb_config_files` keeps what it has.
6. On a host with `mariadb_role`, a changed configuration restarts MariaDB during the role instead of
   at the end of the play. Handlers that other roles have already notified run at that point too.
7. A `slave` with `mariadb_replication_master` is started once it is configured, and again when a
   later run finds it stopped, also when it was stopped on purpose.
8. With `mariadb_service_state: stopped`, a server that is down keeps its accounts and passwords, and
   replication is not set up.
9. `mariadb_root_config` is gone. It never had an effect.
10. Only Ubuntu 24.04 and Debian 13 are supported. Other versions are untested.
11. A pinned version also covers the packages that belong to it, the server's compression plugins
    included. A pinned server decides the client's version, and a different client version is refused.

Tests
-----

`tests/run.sh <image>` needs Docker and the Python packages in `tests/requirements.txt`. It applies the
role to a primary and a replica in containers, twice, and checks the result:

```sh
tests/run.sh ubuntu:24.04
tests/run.sh debian:13
```

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>
