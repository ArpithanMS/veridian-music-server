# Architecture

## The stack

```
Samsung Galaxy A23 (Android)
└── Termux
    └── tmux session ("veridian")
        └── proot-distro login ubuntu --bind <sd-card>
            └── bash -lc 'export ND_MUSICFOLDER=... ND_DATAFOLDER=...; exec navidrome --configfile ...'
                └── navidrome (PID replaces the bash -lc process via exec)
```

Every layer here exists for a specific reason. None of it is
accidental, and `music start`/`stop` are built around this exact tree —
see [Why tmux](#why-tmux) below before changing it.

## Why tmux

proot is not a container. It's ptrace-based process-level syscall
interception — there's no separate PID namespace, no separate mount
namespace, nothing the kernel would call "isolation." A proot-distro
Ubuntu session is, as far as the Android kernel is concerned, just
another process tree hanging off whatever started it.

That matters because of what happens when the parent exits:

```
music-on
  → proot-distro login
    → navidrome starts
      → script exits
        → proot-distro process exits
          → navidrome dies (it was a child of the now-dead process tree)
```

A plain `proot-distro login ubuntu -- navidrome ...` run from a Termux
shell dies the moment that shell closes — which happens the instant you
switch apps on Android or the OS decides to reclaim the session.

tmux fixes this by becoming the parent process instead. `tmux new-session
-d` detaches from the terminal but the tmux **server** (a real background
daemon, not tied to any particular terminal) keeps the session's process
tree alive. Termux can be closed entirely; tmux's server process persists
independently, and Navidrome — several process generations down from
it — keeps running.

```
tmux server (daemon, survives Termux closing)
└── session "veridian"
    └── pane 0: proot-distro login ... -- bash -lc '... exec navidrome ...'
```

This is why `music stop` kills Navidrome *first*, then the tmux session —
not the other way around. Killing the session first would SIGHUP the pane
and take Navidrome down anyway, just less gracefully (no chance for
Navidrome to flush its SQLite WAL cleanly on SIGTERM).

## Why `exec`, not just running the binary

Look closely at the command `music start` hands to tmux:

```
proot-distro login ubuntu --bind <sd-card> -- bash -lc \
  'export ND_MUSICFOLDER=... ND_DATAFOLDER=... ND_PORT=... ND_LOGLEVEL=... ND_CONFIGFILE=...; exec navidrome --configfile ...'
```

The `exec` before `navidrome` replaces the `bash -lc` process image with
Navidrome itself, rather than running it as a child of that shell. Two
consequences:

1. **Signal delivery is direct.** `music stop` sends SIGTERM straight to
   Navidrome's PID (found via `pgrep -f`, since proot doesn't hide it —
   see below). Without `exec`, that PID would belong to the wrapper
   shell, and SIGTERM would need to propagate through an extra process
   hop that bash doesn't always forward cleanly.
2. **One less process in the tree**, which makes `music status`/`doctor`
   simpler: "is Navidrome running" is a single `pgrep` away, not "is the
   wrapper shell running AND does it have a navidrome child."

## Why Termux can read Navidrome's database directly

Because proot has no filesystem namespace either — the "rootfs" a
proot-distro Ubuntu sees is just an ordinary directory tree on Termux's
own storage. On Termux specifically, that's under Termux's own `$PREFIX`,
conventionally
`/data/data/com.termux/files/usr/var/lib/proot-distro/installed-rootfs/ubuntu/`
(this differs from proot-distro on regular desktop Linux, which keeps it
under `~/.local/share/proot-distro/` instead — `etc/music.conf`'s
`VMS_UBUNTU_ROOTFS` uses the Termux path). Everything inside
it — `/root/navidrome/data/navidrome.db` from Ubuntu's point of view — is
simultaneously an ordinary file at
`<rootfs>/root/navidrome/data/navidrome.db` from Termux's point of view.

`lib/common.sh`'s `nd_db_path()` does exactly this path-prefixing, which
is what lets `music status`, `music stats`, and `music doctor` query the
library directly with `sqlite3` **without** entering the Ubuntu shell —
faster, and it works even if Navidrome itself isn't running.

The same fact is why `music stop`'s `pgrep -f` approach works at all:
Navidrome's process is visible in Termux's own `ps` output, full command
line included, because there's no PID namespace hiding it.

## Why environment variables, not just `navidrome.toml`

`navidrome.toml` in this project is intentionally close to empty. Every
value that `etc/music.conf` also controls — `MusicFolder`, `DataFolder`,
`LogLevel`, the port — is passed as an `ND_*` environment variable at
launch time instead of being duplicated into the toml file. This is a
single-source-of-truth decision: change a path in `etc/music.conf`, run
`music restart`, and there's no second file to remember to update.

This has one sharp edge worth knowing: **any direct invocation of the
`navidrome` binary must set the same environment**, or it'll fall back to
Navidrome's own defaults and silently operate on a *different* data
directory than the live server. `lib/common.sh`'s `ubuntu_exec_nd()`
helper exists specifically to prevent this — `music scan` and `music
backup` both go through it rather than calling the binary directly, so
they can never drift from what `music start` set up. (This is not a
hypothetical: it's how a real bug was caught while building this
project — see `CHANGELOG.md`.)

## The `shell` vs `logs` distinction

`music logs` attaches to the *existing* tmux window running Navidrome —
you see its live console output, and detaching (`Ctrl+B D`) leaves it
running untouched.

`music shell` opens a **second** tmux window in the same session, so you
get an interactive Ubuntu shell for poking around (checking `ffmpeg`,
inspecting files, whatever) without ever touching the pane Navidrome is
running in. If the server isn't running at all, `music shell` falls back
to a plain, throwaway `proot-distro login` — explicitly warning you that
it won't persist, since there's no tmux session to keep it alive.

## Extending this later

The project structure — one config file, one module per command, a
shared library for anything reusable — isn't specific to Navidrome. The
same shape (a tmux-anchored proot-distro service, a `music.conf`-style
central config, `doctor`/`status`/`backup`/`update` commands per service)
is intended to extend to Jellyfin, Syncthing, or anything else that fits
"long-running service inside proot-distro." When that day comes, the
natural approach is a `VMS_SERVICE` prefix pattern in `etc/music.conf`
(e.g. `VMS_JELLYFIN_PORT` alongside `VMS_ND_PORT`) and a second family of
`lib/jellyfin-*.sh` modules reusing the same `common.sh` helpers — not a
rewrite of the dispatcher in `bin/music`.
