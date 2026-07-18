# Installing Veridian Music Server

This walks through setting everything up from a bare Termux install. If
you already have Termux + tmux + proot-distro + Ubuntu + Navidrome
running (matching the architecture in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)), skip to
[Installing the CLI](#installing-the-cli).

## 1. Termux packages

Install Termux from [F-Droid](https://f-droid.org/packages/com.termux/)
or GitHub releases — **not** the Play Store version, which is
unmaintained and can't install newer packages.

```
pkg update && pkg upgrade
pkg install tmux proot-distro sqlite curl jq openssh
```

`sqlite` gives you the `sqlite3` binary `music status`/`stats`/`doctor`
use to read Navidrome's database directly. `jq` makes `music update`'s
GitHub API parsing reliable (it falls back to a grep-based parser without
it, but jq is recommended). `iproute2` (for the `ip` command used by
`music network`) is worth adding too:

```
pkg install iproute2
```

## 2. Storage access

Grant Termux storage permission so it can see `/storage/emulated/0` and
any SD card:

```
termux-setup-storage
```

Confirm the permission prompt on your phone. Your music paths
(`/storage/emulated/0/Music` and, if you use one, your SD card's `Music`
folder) should now be readable from Termux.

## 3. Ubuntu via proot-distro

```
proot-distro install ubuntu
proot-distro login ubuntu
```

You're now inside the Ubuntu userland. Install what Navidrome needs:

```
apt update && apt install -y ffmpeg ca-certificates curl
```

`exit` back to Termux when done.

## 4. Install Navidrome

Grab the latest release for your architecture (check with `uname -m`
inside Ubuntu — `aarch64` maps to the `linux_arm64` release asset on most
phones):

```
proot-distro login ubuntu
mkdir -p /root/navidrome
cd /root/navidrome
curl -fLO https://github.com/navidrome/navidrome/releases/latest/download/navidrome_linux_arm64.tar.gz
tar -xzf navidrome_linux_arm64.tar.gz
chmod +x navidrome
```

Create `/root/navidrome/navidrome.toml` — keep it minimal, since `music
start` supplies `MusicFolder`/`DataFolder`/`LogLevel` as environment
variables at launch time (see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
for why):

```toml
# /root/navidrome/navidrome.toml
# Intentionally minimal — MusicFolder, DataFolder, LogLevel and Port are
# supplied by `music start` as ND_* environment variables so they always
# match etc/music.conf. Add settings here that vms doesn't manage, e.g.:
# [Backup]
# Path = "/root/navidrome/backups"
```

Setting `[Backup] Path` now is worth doing — `music backup` calls
Navidrome's own `backup create`/`backup prune` CLI commands, which need it
configured to know where to write and prune backups.

`exit` back to Termux.

## 5. SD card bind (if you use one)

If your music library spans internal storage and an SD card, note the SD
card's mount path (`ls /storage/` in Termux to find it — usually a
hex-looking ID like `43CD-2B00`). You'll set this in `etc/music.conf` as
`VMS_SD_CARD_BIND` in the next step.

## 6. Tailscale + SSH (optional, for remote access)

Tailscale: install the [Tailscale Android app](https://tailscale.com/download)
from the Play Store or F-Droid and sign in — no Termux-side install needed,
it runs as a normal Android app and its network is visible to Termux
processes.

SSH, for remote administration:

```
pkg install openssh
sshd
passwd   # set a password, or set up key-based auth instead
```

Termux's sshd defaults to port 8022.

## Installing the CLI

Copy (or `git clone`) this `Veridian/` directory anywhere in Termux's
home, e.g. `~/Veridian`. Then:

```
chmod +x ~/Veridian/bin/music ~/Veridian/lib/*.sh
```

Add it to your `PATH` so you can just type `music` from anywhere:

```
mkdir -p ~/.local/bin
ln -s ~/Veridian/bin/music ~/.local/bin/music
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

## Configure

Edit `Veridian/etc/music.conf` to match your setup — at minimum, check:

- `VMS_SD_CARD_BIND` / `VMS_MUSIC_SDCARD` — your actual SD card path
- `VMS_ND_ARCH` — the release architecture `music update` should download
  (`linux_arm64` for most phones; confirm with `uname -m` inside Ubuntu)
- `VMS_MUSIC_UNIFIED` — the folder Navidrome's `MusicFolder` actually
  points at (see the comment in `music.conf` — this project assumes
  you've already combined internal + SD card into one browsable folder)

## Verify

```
music doctor
```

should report every check passing (Tailscale/SSH checks are optional and
fine to skip if you're not using them). Then:

```
music start
music status
```

and you should see Navidrome answering on port 4533. Point Symfonium (or
any Subsonic client) at your phone's Tailscale IP — `music network` prints
it — on port 4533.
