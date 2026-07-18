#!/usr/bin/env bash
# =============================================================================
# lib/about.sh — music about
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=about}"

VMS_VERSION="$(cat "${VMS_HOME}/VERSION" 2>/dev/null || echo "0.0.0")"

cat <<EOF
${C_BOLD}${C_CYAN}${VMS_PROJECT_NAME}${C_RESET}  ${C_DIM}v${VMS_VERSION}${C_RESET}

A self-hosted music server built on top of an Android phone, run entirely
through Termux — no root, no dedicated hardware.

${C_BOLD}Architecture${C_RESET}
  Termux
  └── tmux session            ${C_DIM}(the parent process that keeps everything alive)${C_RESET}
      └── Ubuntu (proot-distro)
          └── Navidrome        ${C_DIM}(serves your library over the Subsonic API)${C_RESET}

  tmux exists because proot is a process, not a container: when its parent
  exits, everything inside it exits too. Making tmux the parent means
  detaching from the terminal — or closing Termux entirely — no longer
  takes Navidrome down with it. See docs/ARCHITECTURE.md for the full story.

${C_BOLD}Storage${C_RESET}
  Internal   ${VMS_MUSIC_INTERNAL}
  SD card    ${VMS_MUSIC_SDCARD}

${C_BOLD}Reach it from${C_RESET}
  LAN, or remotely via Tailscale + Symfonium (or any Subsonic client).
  Run 'music network' for connection details.

${C_BOLD}This CLI${C_RESET}
  Every command is its own module under lib/ — see 'music --help' for the
  full list, or docs/ARCHITECTURE.md for how it's put together.

${C_BOLD}Roadmap${C_RESET}
  The project structure is deliberately generic (etc/, lib/, backups/,
  logs/) so it can grow to manage more than Navidrome later — Jellyfin,
  Syncthing, and similar self-hosted services fit the same pattern.
EOF
