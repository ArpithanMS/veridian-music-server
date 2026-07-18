#!/usr/bin/env bash
# =============================================================================
# lib/logs.sh — music logs
# -----------------------------------------------------------------------------
# Default: attaches to the live tmux session so you see Navidrome's actual
# console output. --file instead tails the vms CLI's own log.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=logs}"

usage() {
    cat <<EOF
${C_BOLD}music logs${C_RESET} — view logs

USAGE
  music logs            Attach to the live tmux session (Navidrome's console)
  music logs --file      Tail the vms CLI's own log file instead
EOF
}

MODE="attach"
for arg in "$@"; do
    case "$arg" in
        --file) MODE="file" ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
    esac
done

if [ "$MODE" = "file" ]; then
    log_info "Tailing ${VMS_LOG_FILE} — Ctrl+C to stop."
    exec tail -n 50 -f "$VMS_LOG_FILE"
fi

if ! tmux_session_exists; then
    die "No live session to attach to — run 'music start' first, or use 'music logs --file' for past logs." "$EXIT_NOT_RUNNING"
fi

printf '%s%s%s Attaching to the live console.\n' "$C_CYAN" "$GLYPH_NOTE" "$C_RESET"
printf '  %sDetach without stopping the server:%s Ctrl+B, then D\n\n' "$C_BOLD" "$C_RESET"
sleep 1
exec tmux attach -t "$VMS_TMUX_SESSION"
