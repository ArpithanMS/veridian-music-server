# Changelog

All notable changes to this project are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning
follows [Semantic Versioning](https://semver.org/).

## [1.0.0] — Initial release

### Added

- `music` CLI with 16 commands, each its own module under `lib/`:
  `start`, `stop`, `restart`, `status`, `logs`, `shell`, `doctor`,
  `stats`, `network`, `monitor`, `scan`, `backup`, `clean`, `update`,
  `config`, `version`, `about`.
- Central configuration (`etc/music.conf`) — no hardcoded paths in any
  command module.
- Shared runtime library (`lib/common.sh`): colored/Unicode output,
  logging to `logs/vms.log`, standard exit codes, tmux/proot-distro/port
  helpers, direct read access to Navidrome's SQLite database, and a
  cached GitHub release lookup used by both `version --check` and
  `update`.
- `music start` / `stop` / `restart` are idempotent and safe to run
  repeatedly — matching `systemctl` semantics rather than erroring on a
  no-op.
- `music doctor` runs a full pass/fail health check (tmux, proot-distro,
  Navidrome, SSH, Tailscale, SD card, internal storage, database, port,
  cache, permissions, free space, internet) with a script-friendly exit
  code.
- `music update` downloads the matching-architecture release from
  GitHub, verifies the new binary with `--version` *before* touching
  anything live, then stops the service, backs up the old binary,
  installs the new one, restarts, and automatically rolls back to the
  backed-up binary if the new version fails to come up.
- `music backup` uses Navidrome's own `backup create`/`backup prune` CLI
  commands (not a hand-rolled file copy) plus a small manifest archive of
  Veridian's own config.
- `music scan` and `music backup` invoke the Navidrome CLI with the same
  `ND_MUSICFOLDER`/`ND_DATAFOLDER` environment the live server uses, so
  they always operate on the same database — this matters because
  `navidrome.toml` doesn't hardcode those paths in this project's setup.
- `music monitor` — a dependency-free, second-by-second dashboard.

### Known limitations

- `music scan`'s "Scans" history and `music monitor`'s "Songs playing"
  read from tables Navidrome doesn't document as a stable public schema;
  both degrade to `n/a` rather than guessing if a query fails on a given
  Navidrome version.
- `music monitor`'s "Established connections" needs `ss` or `netstat` in
  Termux; without either it shows `?` rather than a wrong number.
