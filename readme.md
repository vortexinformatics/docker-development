# Docker development on Windows

Use this checkout on each PC beside the existing `server` directory. It
runs the `php8` Compose project on Docker Desktop with Linux containers.
Keep application checkouts and database contents separate from this Git repository.

| Local host | Directory under `..\server\www` |
| --- | --- |
| `gatemain.st.hu`, `dreamurlaub.st.hu`, `gtabeds.st.hu` | `vortexinformatics\web` |
| `nocode.st.hu`, `channelgatex.st.hu`, `globalgate24.st.hu` | `vortexinformatics\web` |
| `gatemainapi.st.hu` | `vortexinformatics\gatemainapi` |
| `sql.st.hu` | `phpmyadmin` |

Each host also accepts its short name under `.localhost`. Unknown hosts
return 404. The web ports 80 and 443, MariaDB 3307 and MongoDB 27017 bind
to IPv4 loopback on the PC.

## First setup

Use PowerShell 7.4 or later, Git, Docker Desktop in the `desktop-linux`
context and the Windows .NET Framework 4.x compiler. The first PHP build
and missing image pulls require internet access. Check out the repository
as `C:\Users\tibor\docker-development` on both machines. Use a normal user
shell from that directory.

```powershell
.\setup.ps1
```

Setup prepares machine settings, local certificates, the hosts list, missing
images, the compiled [offline runner](offline-test/readme.md) and external
volumes. It checks Compose, isolated Nginx routing and both test modes.
It leaves the application stack stopped or running as it was.

On a **fresh laptop**, setup creates a random MariaDB password in the ignored
`.env`. Supply matching local application connection settings and restore
authorized data separately. Setup creates no application accounts or schemas.
For an **existing php8 machine** with the old sibling checkout, use
`.\setup.ps1 -import_php8` on first setup while its containers still exist.
This reads the old Compose password locally and discovers the current MongoDB
volumes. An existing `.env` is preserved. For a different configuration, use
[.env.example](.env.example) with the actual local values. Changing the file
does not reset an initialized database password.

MariaDB retains `php8_mariadb_data`. MongoDB uses its two existing volume names
or, on a fresh machine, `php8_mongo_data` and `php8_mongo_config`. If a machine
has old anonymous volumes but no MongoDB container, identify them and set
both names in `.env` before setup. Keep backups off Git. Local Compose overrides
belong in ignored `docker-compose.override.yml`.

## Local hosts and HTTPS

1. Compare `.local\hosts.txt` with `C:\Windows\System32\drivers\etc\hosts`.
   Add only missing loopback entries with administrator access. Preserve
   unrelated names. The generated list covers the canonical application domains.
2. Setup creates a self-signed, one-year server certificate for these hosts and
   their localhost aliases. For browser trust, review the locally generated
   `phpdocker\nginx\certs\sites.crt` and import that public certificate into
   the current user's Trusted Root Certification Authorities on this PC.
   Some browsers have their own certificate store. Keep `sites.key` private.
   Setup never changes Windows hosts or trust.
3. For changed hostnames or expiry, run `.\certificates.ps1 -renew`, review the
   updated list, replace trust for this local certificate and verify again.
   Reload Nginx if it already mounts this folder.

## Start and synchronize

```powershell
docker compose --dry-run up -d
docker compose up -d
docker compose ps
```

Both folders use the **same project and container names**. Switching an existing
desktop to this checkout recreates services and briefly interrupts them.
Check backups and volume names first. Use one checkout for Compose operations
after switching. Avoid taking the old stack down before identifying the volumes.

The Gate Main static-data cron is opt-in. Enable `COMPOSE_PROFILES=staticdata`
in the local `.env` only on the designated machine when its app and database
are ready. A previously running scheduler can remain active even with the
profile disabled. Check `docker ps` before enabling another copy.

After a pull, review changes and rerun `.\setup.ps1`. Use `.\setup.ps1 -rebuild`
when the PHP Dockerfile changes. Start with `docker compose up -d`. For changes
to bind-mounted Nginx files, verify the live mount, then run
`docker exec php8-webserver nginx -t` and reload with
`docker exec php8-webserver nginx -s reload` after a successful check.
Image digests and PECL versions are pinned. Debian packages still come from
the configured repositories during a fresh build.

## Local virtual hosts

Use the repository [local-vhost skill](.agents/skills/local-vhost/SKILL.md).
A frontend application workflow running in another checkout can read
`C:\Users\tibor\docker-development\.agents\skills\local-vhost\SKILL.md`
directly and pass the chosen hostname and document root. Application setup
owns the matching database domain, theme and office.

```powershell
.\add-site.ps1 -hostname example.st.hu -WhatIf
.\verify.ps1 -sites_only
```

Omit `-WhatIf` to create a shared frontend file. Follow the certificate and
hosts steps above on both PCs. Each active `*.st.hu.vhost` file drives the
certificate names, hosts list and routing tests. The HTTP probes use synthetic
files in a disposable, offline container. They check routing independently of
Windows DNS, browser trust, application code and database configuration.
Use `.\verify.ps1` for the full check.
