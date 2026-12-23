# Offline PHP regression runner

Run these commands from the repository root in PowerShell 7.4 or later.
The test path starts under `..\server\www` and uses forward
slashes. Verify the test and its arguments first. No project or
individual test registration is needed. Codex approvals are local to each machine.

```powershell
.\offline-test\offline-test.exe vortexinformatics/hub2/test/cache.php
.\offline-test\offline-test.exe vortexinformatics/web/packages/hub2-admin/test/offices.php dreamurlaub
.\offline-test\offline-test.exe --database vortexinformatics/web/packages/hub2-admin/test/paymentreport.php gtabeds
.\offline-test\offline-test.exe --database vortexinformatics/web/packages/hub2-admin/test/office-managers.php gatemain
```

## Runtime

- Standard mode starts one temporary PHP CLI container with loopback only.
- `--database` starts MariaDB 10.11 with no external network, then puts
  PHP in that network namespace. The name `php8-mysql` maps to loopback
  within the pair. Each run has an empty database named `offline`, or the
  application name if the first test argument is `dreamurlaub`, `gatemain`
  or `gtabeds`. The unprivileged database login has access to that schema.
  Use `DB_MIGRATE_TEST_HOST`, `DB_MIGRATE_TEST_USER`,
  `DB_MIGRATE_TEST_PASSWORD` and `OFFLINE_DATABASE`. Tests must supply
  their own schema and fixtures. Credentials change on every run.
- Both modes use the local Docker Desktop Linux engine and pinned image IDs
  with pulling disabled. Containers use temporary in-memory filesystems,
  no published ports, no Docker socket and no host source mounts.
  PHP runs as UID 65534 without capabilities. Write temporary data under
  `/tmp`. The working directory is `/var/www`.
- Tests run for at most 300 seconds. MariaDB has a 420-second fallback
  lifetime. Each invocation has unique container names and automatic removal.
  Check leftovers with `docker ps --filter label=local.offline-test=1`.
- Run `--verify` and `--database --verify` to check isolation. Each database
  verification creates the same probe table in a fresh instance, so both
  consecutive invocations should succeed. Test output and the PHP exit
  status are forwarded. A launcher failure returns 125.

## Source and compatibility

Only relative PHP entrypoints below a `test` or `tests` directory are
accepted. The launcher passes up to 24 simple arguments to the test after
the PHP end-of-options marker. Docker flags, host paths and the engine
are controlled by the launcher. Use the runner only for trusted offline
tests. Existing consent requirements still apply to privileged or destructive
operations, including tests that drop a database.

The launcher sends an in-memory archive over stdin. It includes PHP, Twig,
XSD and GraphQL sources, installed Composer metadata and timestamped SQL
migrations. It skips hidden files, links, runtime data, working connection
files and common secret filenames. Vortex bootstrap files are generated
from default templates and synthetic settings. The Hub2 and Web profiles
limit sibling services to reduce copying. The source selection is a filename
filter, not a scanner for credentials embedded in ordinary code. Keep secrets
out of source code and test output. New bootstrap requirements, JS assets,
JSON fixtures, populated schemas, multi-schema administration, MongoDB and
Memcached may require additional offline adapters.

## Maintenance

After reviewing source changes, run `.\offline-test\build.ps1` from the
repository root and repeat both verification modes. The .NET Framework
compiler embeds the helpers, the absolute path of the neighboring
`server\www` and the IDs of the installed PHP and MariaDB images. Build on
each PC. Rebuild after changing images or moving the checkout.

A Codex rule that approves an installed launcher is specific to its absolute
path. This checkout does not edit global rules. Keep any trusted installation
outside project write access. Review the launcher and its embedded helpers
before replacing an approved executable. No unrestricted Docker or shell
permission is required for a launcher rule.
