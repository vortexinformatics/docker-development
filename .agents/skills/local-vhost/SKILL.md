---
name: local-vhost
description: Manage local Docker Desktop Nginx virtual hosts in docker-development. Use for adding or changing local *.st.hu frontend sites, resolving localhost alias or TLS problems, and verifying the web root during application setup.
---

# Local virtual hosts

Work from the [docker-development root](../../..) in PowerShell 7.4+. Read its
[local guidance](../../../AGENTS.md). If invoked from a frontend checkout,
resolve the sibling of `server` named `docker-development`. Check the live
`php8-webserver` mounts before treating edits here as active. Older machines
may still mount files under `php8`.

## Application handoff

Take the agreed local hostname and intended application root from the caller.
The frontend application workflow owns the app repository, theme, office,
database and matching `domains` record. Return the exact hostname to that
workflow. A verified web root alone cannot confirm the selected application.

## Configure and verify

- Inspect the site file, active Windows hosts lines and related changes in Git.
  For a new shared frontend run `.\add-site.ps1 -hostname example.st.hu`
  with the agreed lower-case name. The script supports `-WhatIf` and rejects
  duplicates. Use the existing file for edits. Preserve the dedicated SQL and Gate Main API roots.
- The [shared web snippet](../../../phpdocker/nginx/snippets/web.conf)
  preserves the framework's path rewrite. Confirm a different root and its
  entry point before adapting the template for an API or a public-root app.
  Keep the Markdown block, the unknown-host 404 and the PHP routing checks.
- Follow [machine setup](../../../readme.md#local-hosts-and-https) on each PC.
  Obtain specific consent before replacing local keys or changing trust.
  For a legacy certificate, changed names or impending expiry, record the old
  thumbprint before `.\certificates.ps1 -renew`. The signing key is discarded.
  Match the new thumbprint before trusting only `.local\sites-root.crt` in
  `Cert:\CurrentUser\Root`. Never trust `sites.crt` as a root.
- Run `.\verify.ps1 -sites_only` before installing trust. It checks files
  and isolated routes. A new web root needs its own dummy fixture in
  [verify.sh](../../../phpdocker/nginx/verify.sh).
- Use the generated `.local\hosts.txt` as a reference. Update only the intended
  entries. Obtain specific consent before changing Windows hosts or the trust
  store. Keep private keys, local overrides and application data out of Git.
- For an authorized live reload, confirm the active mounts point here and run
  `docker exec php8-webserver nginx -t` before `docker exec php8-webserver nginx -s reload`.
  Leave the working process alone on failure. Verify live Windows TLS for each
  name and alias and check browser trust. Remove a superseded trust entry only
  by its exact approved thumbprint. Report the checked names, web roots,
  certificate coverage and any remaining machine or application steps.
