# sysadmin-toolkit

Simple Bash scripts for disk, service, backup and network checks on Linux.

| Script | What it does |
| --- | --- |
| `disk-check.sh` | Warns when a filesystem is low on space or inodes |
| `service-check.sh` | Shows systemd services that are down or failed |
| `backup.sh` | Makes a dated, verified backup of a folder and removes old copies |
| `network-check.sh` | Tests DNS names, TCP ports and ping |

The three check scripts only read information. `backup.sh` writes to the
destination you choose and deletes its own old backups there.

## Install

```bash
git clone https://github.com/Arunragava/sysadmin-toolkit.git
cd sysadmin-toolkit
```

You need Bash and the standard GNU tools found on Ubuntu, Debian, Fedora and
similar systems. `service-check.sh` needs systemd. `network-check.sh` needs
`ping` only when you give it a host without a port.

## Use

```bash
# Warn at 75% full, critical at 90%
./disk-check.sh -w 75 -c 90

# Check named services, or list every failed one
./service-check.sh ssh nginx
./service-check.sh

# Back up a folder and keep the newest 7 copies
./backup.sh -s /etc -d /var/backups/etc -k 7

# Test a web port, a DNS server and a ping
./network-check.sh example.com:443 1.1.1.1:53 192.168.1.1
```

Run any script with `-h` to see all its options.

## Restore a backup

Check the file first, then unpack it into an empty folder:

```bash
cd /var/backups/etc
sha256sum -c etc-20260101-020000.tar.gz.sha256
mkdir /tmp/restore
tar -xzf etc-20260101-020000.tar.gz -C /tmp/restore
```

Backups are not encrypted. Keep a copy on another machine, because a backup on
the same disk is lost if that disk fails.

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Everything is OK |
| 1 | Warning |
| 2 | Critical, down or failed |
| 3 | Wrong options, or the check could not run |

This makes the scripts easy to run from cron. For example, to back up every
night at 2:00:

```cron
0 2 * * * /opt/sysadmin-toolkit/backup.sh -s /etc -d /var/backups/etc -k 7
```

## Tests

```bash
./tests/run-tests.sh
```

The tests need Python 3. They use temporary files and stand-ins for `df`, `systemctl`
and `ping`, so they do not touch your real services or data.

## Contributing

Bug reports and pull requests are welcome. Please run the tests first.

## License

[MIT](LICENSE)
