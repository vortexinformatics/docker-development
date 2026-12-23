# Local Docker development

- Read [setup and machine boundaries](readme.md) before changing the stack.
  The older php8 folder and this repository address the same Compose project.
  Check live mounts before a reload or switch.
- Use [local-vhost](.agents/skills/local-vhost/SKILL.md) for virtual hosts,
  aliases and local HTTPS. Keep application and database changes with their
  owning projects.
- Use PowerShell 7.4+, lowercase filenames, literal tabs where the format
  supports them, snake_case variables and camelCase functions. Keep LF for
  container scripts. Preserve Dockerfile and skill filename conventions.
- Run `.\verify.ps1 -sites_only` for routing or `.\verify.ps1` for the complete
  offline checks. Use [the runner](offline-test/readme.md) for inspected offline
  PHP tests. Setup can pull or build images and create missing volumes.
- Protect live data and credentials. Use `docker compose config --quiet`
  for validation. Never commit machine settings, database contents, private
  keys, generated launchers or backups. Do not start a scheduler on a second PC.
