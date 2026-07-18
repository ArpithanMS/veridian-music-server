# Veridian Music Server

A self-hosted music server built entirely on an Android phone — no root, no
dedicated hardware, no cloud. `music`, the CLI in this repo, manages the
whole stack (tmux, Ubuntu, Navidrome) the way `systemctl` or `docker`
manage theirs: one verb per command, predictable exit codes, idempotent
operations, and a `doctor` command when something's wrong.

```
$ music start
➜ tmux session 'veridian' created — waiting for Navidrome on port 4533...
✓ Veridian Music Server is up.
  Session       veridian
  Port          4533
  Music folder  /storage/emulated/0/Music

$ music status
Veridian Music Server  v1.0.0

Server
  tmux session           ● running (veridian)
  Navidrome               ● running (pid 14213)
  Port 4533               listening
  Tailscale                ● connected (100.x.x.x)
...
```

## Why this exists

Android phones are surprisingly capable little Linux boxes once you put
[Termux](https://termux.dev) on them. This project turns a spare phone
(charging on a shelf) into a [Navidrome](https://www.navidrome.org)
server you can stream from anywhere via [Tailscale](https://tailscale.com)
and [Symfonium](https://symfonium.app) (or any Subsonic-API client) — while
the phone doubles as a portable FLAC player the rest of the time.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the full technical
story of how Termux, tmux, proot-distro, and Navidrome fit together, and
why tmux specifically is load-bearing here.

## Quick start

Already have Termux, tmux, proot-distro, and an Ubuntu distro with
Navidrome installed inside it? Point `etc/music.conf` at your paths (see
[INSTALL.md](INSTALL.md)) and you're ready:

```
music doctor    # confirm everything's wired up correctly
music start      # bring the server up
music status     # check on it
```

Starting from scratch? [INSTALL.md](INSTALL.md) walks through the whole
setup, Termux packages included.

## Commands

| Category | Command | What it does |
|---|---|---|
| Service | `music start` | Start Ubuntu + Navidrome in a persistent tmux session |
| | `music stop` | Gracefully stop Navidrome, Ubuntu, and the tmux session |
| | `music restart` | Stop then start |
| | `music status` | Full status report: services, ports, storage, library |
| | `music logs` | Attach to the live tmux session (`Ctrl+B D` to detach) |
| | `music shell` | Open an interactive Ubuntu shell alongside the running server |
| Diagnostics | `music doctor` | Run the full health-check suite (pass/fail report) |
| | `music stats` | Library and resource statistics |
| | `music network` | LAN / Tailscale / SSH connectivity summary |
| | `music monitor` | Real-time dashboard, refreshes every second |
| Maintenance | `music scan` | Force a Navidrome library scan |
| | `music backup` | Timestamped backup (Navidrome DB + vms config) |
| | `music clean` | Clear cache, rotate logs, remove temp files |
| | `music update` | Update Navidrome to the latest GitHub release, with rollback |
| | `music config` | Interactive configuration menu |
| Info | `music version` | Version info (`--check` for updates) |
| | `music about` | Project and architecture summary |

Every command supports `-h`/`--help` for its specific options, and the
global `-y`/`--yes` (skip confirmations) and `--debug` (verbose logging)
flags work anywhere: `music clean -y`, `music -y clean`, and
`music --debug start` all do what you'd expect.

## Project layout

```
Veridian/
  bin/music          The CLI entry point — thin dispatcher, no logic of its own
  lib/
    common.sh          Shared library: colors, logging, tmux/proot/DB helpers
    start.sh …         One file per command — see the table above
  etc/
    music.conf          Central config — every path and port lives here
  logs/                 vms.log (rotated by 'music clean')
  backups/              Timestamped backups
  cache/                Scratch space (GitHub release cache, etc.)
  docs/
    ARCHITECTURE.md      Why tmux + proot-distro, and how it fits together
  VERSION
  README.md               You are here
  INSTALL.md
  CHANGELOG.md
```

**No monolithic script.** Every command is its own file in `lib/`, each
runnable standalone (`bash lib/status.sh`) as well as through `bin/music`.
Shared logic — colors, logging, tmux/proot helpers, Navidrome database
access — lives in exactly one place: `lib/common.sh`. If you're adding a
new command, copy the short preamble at the top of any existing
`lib/*.sh` file and you're set up the same way.

## Configuration

Everything configurable lives in `etc/music.conf` — ports, paths, the
tmux session name, GitHub release architecture for `music update`, log
retention, all of it. No script hardcodes a path outside this file. Run
`music config` for an interactive editor, or edit it directly and run
`music doctor` to confirm the change is consistent with the running
system.

## Roadmap

The folder structure (`etc/`, `lib/`, `backups/`, `logs/`) is deliberately
generic so the same pattern can grow to manage more than Navidrome later —
Jellyfin, Audiobookshelf, Syncthing, and similar self-hosted services all
fit the same "one config file, one module per command" shape. Nothing here
is Navidrome-specific except the command modules themselves.

## License

MIT — see [LICENSE](LICENSE).
