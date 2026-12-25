Ansible RabbitMQ Role
=====================

An ansible role for installing RabbitMQ.

For more information on RabbitMQ, [visit the RabbitMQ website](https://www.rabbitmq.com/)

Requirements
------------

- Ubuntu 24.04 or Debian 13
- ansible-core 2.21 or later
- the `community.rabbitmq` collection. The `ansible` package includes it; with `ansible-core` alone,
  run `ansible-galaxy collection install community.rabbitmq`.

Role Variables
--------------

| Variable | Default | Purpose |
|---|---|---|
| `rabbitmq_repositories` | `[]` | extra apt repositories, see [RabbitMQ 4.4](#rabbitmq-44) |
| `rabbitmq_packages` | `[rabbitmq-server]` | packages to install |
| `rabbitmq_service_state` | `started` | state of the service; `stopped` keeps the broker stopped |
| `rabbitmq_service_enabled` | `true` | whether the service starts at boot |
| `rabbitmq_service_conf` | null | lines for the `[Service]` section of the systemd unit |
| `rabbitmq_env_conf` | null | lines for `/etc/rabbitmq/rabbitmq-env.conf` |
| `rabbitmq_conf` | null | nested list of settings for `/etc/rabbitmq/rabbitmq.config` |
| `rabbitmq_enable_plugins` | null | plugins to enable; every plugin not in the list is disabled |
| `rabbitmq_disable_plugins` | null | plugins to disable; use it only without an enable list |

A variable that is null leaves its file or its plugins alone, and so does an empty plugin list.

`rabbitmq_conf` is converted to RabbitMQ's Erlang configuration format. RabbitMQ calls that format
deprecated, but still reads it.

Example Playbook
----------------

```yaml
- hosts: servers
  roles:
    - role: michaelrigart.rabbitmq
      become: true
      vars:
        rabbitmq_env_conf:
          - NODENAME=rabbit@localhost
        rabbitmq_conf:
          - rabbit:
              - tcp_listeners: [5673]
              - heartbeat: 45
        rabbitmq_service_conf:
          - LimitNOFILE=70000
        rabbitmq_enable_plugins:
          - rabbitmq_management
```

A playbook can restart the broker with `notify: rabbitmq_restart`. Its own handlers that listen on
`rabbitmq_restart` run when the role changes something.

RabbitMQ 4.4
------------

By default the role installs the distribution's RabbitMQ: 3.12 on Ubuntu 24.04 and 4.0 on Debian
13. The RabbitMQ team no longer supports these series, so fixes come from Ubuntu and Debian.

To install RabbitMQ 4.4 from the RabbitMQ team instead, use the variables in
[tests/vars/opt-in-ubuntu.yml](tests/vars/opt-in-ubuntu.yml) or
[tests/vars/opt-in-debian.yml](tests/vars/opt-in-debian.yml).

- Choose before you install. Moving a server from 3.12 to 4.4 later goes through 3.13 and 4.2.
- The Ubuntu example needs an Intel or AMD server: the Erlang repository has no ARM packages.
- With `rabbitmq-server=4.4.*`, a later run of the role installs a newer 4.4 release and restarts
  the broker. Give an exact version to decide on upgrades yourself.
- The version in `rabbitmq_packages` binds the role only: `apt upgrade` can still move the server to
  a later series. An apt preferences file that pins `rabbitmq-server` to `version 4.4.*` prevents
  that. `apt-mark hold` does too, but then the role fails when a newer 4.4 release appears.

Upgrading from the previous version of the role
-----------------------------------------------

- RabbitMQ now comes from the distribution. The old repository on rabbitmq.com no longer exists.
- `rabbitmq_ppa_repo`, `rabbitmq_ppa_key` and `rabbitmq_ppa_key_id` are gone; use
  `rabbitmq_repositories`. `rabbitmq_default_conf` is gone, because systemd ignores the file it
  wrote; use `rabbitmq_service_conf`. The role stops when one of them is set to anything but null.
- Only the systems and versions under [Requirements](#requirements) are supported.
- `rabbitmq_service_state: stopped` now leaves the broker stopped.
- A server that ran the old role still has
  `/etc/apt/sources.list.d/www_rabbitmq_com_debian.list`, which breaks `apt update`. Delete it.

Tests
-----

Both scripts need `pip install -r tests/requirements.txt`.

- `tests/lint.sh` runs the syntax check and `ansible-lint`.
- `tests/run.sh debian:13` runs the role in a privileged Docker container and checks the broker;
  `ubuntu:24.04` works too. The tested versions are RabbitMQ 3.12.1, 4.0.5 and 4.4.1. For
  `debian:13` it first runs `ansible-lint` once more, with all its default rules.

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>
