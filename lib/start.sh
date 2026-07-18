#!/usr/bin/env bash
# =============================================================================
# lib/start.sh — music start
# -----------------------------------------------------------------------------
# Creates the tmux session (if it doesn't already exist), which becomes the
# parent process keeping Ubuntu (proot) and Navidrome alive after Termux
# detaches. See docs/ARCHITECTURE.md for why tmux is load-bearing here.
#
# Idempotent: running `music start` against an already-running server is a
# no-op that reports success, matching `systemctl start` semantics.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=start}"

usage() {
    cat <<EOF
${C_BOLD}music start${C_RESET} — start Ubuntu + Navidrome in a persistent tmux session

USAGE
  music start [options]

OPTIONS
  --timeout SECS   How long to wait for Navidrome to come up (default 30)
  -y, --yes        Skip confirmation prompts
  -h, --help       Show this help
EOF
}

VMS_START_TIMEOUT=30
while [ $# -gt 0 ]; do
    case "$1" in
        --timeout) VMS_START_TIMEOUT="${2:-30}"; shift ;;
        --timeout=*) VMS_START_TIMEOUT="${1#*=}" ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
        -y|--yes) : ;; # already handled globally by bin/music, accepted here too
    esac
    shift
done

_port_ready() { is_port_listening "${VMS_ND_PORT}"; }

section "Starting ${VMS_PROJECT_NAME}"

# --- Already running? ---------------------------------------------------------
if tmux_session_exists; then
    if is_navidrome_running; then
        log_success "Already running — tmux session '${VMS_TMUX_SESSION}' and Navidrome are both up."
        kv_row "Port" "${VMS_ND_PORT}"
        kv_row "Uptime" "$(tmux_session_uptime)"
        exit "$EXIT_OK"
    else
        log_warn "tmux session '${VMS_TMUX_SESSION}' exists but Navidrome isn't answering."
        log_info "Try 'music logs' to inspect it, or 'music restart' to force a clean restart."
        exit "$EXIT_GENERAL"
    fi
fi

# --- Preflight checks ----------------------------------------------------------
require_cmd tmux || die "tmux is not installed. Install it with: pkg install tmux" "$EXIT_DEPENDENCY_MISSING"
require_cmd proot-distro || die "proot-distro is not installed. Install it with: pkg install proot-distro" "$EXIT_DEPENDENCY_MISSING"

if [ ! -d "$VMS_UBUNTU_ROOTFS" ]; then
    die "Ubuntu rootfs not found at ${VMS_UBUNTU_ROOTFS}. Run: proot-distro install ${VMS_DISTRO_NAME}" "$EXIT_CONFIG_ERROR"
fi
if [ ! -x "${VMS_UBUNTU_ROOTFS}${VMS_ND_BIN}" ]; then
    log_warn "Navidrome binary not found at ${VMS_ND_BIN} inside the rootfs — 'music doctor' can confirm this."
fi
if [ ! -d "$VMS_MUSIC_UNIFIED" ] || [ -z "$(ls -A "$VMS_MUSIC_UNIFIED" 2>/dev/null)" ]; then
    log_warn "Music folder '${VMS_MUSIC_UNIFIED}' is missing or empty — Navidrome will start with nothing to scan."
fi

# --- Launch ----------------------------------------------------------------
inner_cmd="$(navidrome_start_cmdline)"
proot_cmd="proot-distro login $(printf '%q' "$VMS_DISTRO_NAME") --bind $(printf '%q' "$VMS_SD_CARD_BIND") -- bash -lc $(printf '%q' "$inner_cmd")"

log_debug "tmux new-session -d -s ${VMS_TMUX_SESSION} ${proot_cmd}"
if ! tmux new-session -d -s "$VMS_TMUX_SESSION" "$proot_cmd" 2>>"$VMS_LOG_FILE"; then
    die "Failed to create tmux session. See ${VMS_LOG_FILE} for details." "$EXIT_GENERAL"
fi

log_info "tmux session '${VMS_TMUX_SESSION}' created — waiting for Navidrome on port ${VMS_ND_PORT}..."

if spin_until "Waiting for Navidrome" "$VMS_START_TIMEOUT" _port_ready; then
    log_success "${VMS_PROJECT_NAME} is up."
    kv_row "Session" "$VMS_TMUX_SESSION"
    kv_row "Port" "$VMS_ND_PORT"
    kv_row "Music folder" "$VMS_MUSIC_UNIFIED"
    printf '\n%sTip:%s run %smusic logs%s to watch the console, or %smusic status%s for the full picture.\n' \
        "$C_DIM" "$C_RESET" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
    exit "$EXIT_OK"
else
    log_warn "tmux session is running but Navidrome hasn't opened port ${VMS_ND_PORT} after ${VMS_START_TIMEOUT}s."
    log_info "Run 'music logs' to see what it's doing, or 'music doctor' for a full diagnostic."
    exit "$EXIT_TIMEOUT"
fi
