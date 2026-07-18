#!/usr/bin/env bash
# =============================================================================
# lib/shell.sh — music shell
# -----------------------------------------------------------------------------
# If the server is running, opens a second tmux window in the SAME session
# for an interactive Ubuntu shell — Navidrome keeps running undisturbed in
# window 0. If nothing is running, drops into a throwaway proot shell
# directly (with a warning that nothing will persist after you exit it).
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=shell}"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic shell%s — open an interactive Ubuntu shell\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

require_cmd proot-distro || die "proot-distro is not installed." "$EXIT_DEPENDENCY_MISSING"

if tmux_session_exists; then
    if tmux list-windows -t "$VMS_TMUX_SESSION" -F '#{window_name}' 2>/dev/null | grep -qx "shell"; then
        log_info "Reattaching to the existing 'shell' window."
    else
        log_info "Opening a new 'shell' window in session '${VMS_TMUX_SESSION}' (Navidrome keeps running)."
        tmux new-window -t "$VMS_TMUX_SESSION" -n shell \
            "proot-distro login $(printf '%q' "$VMS_DISTRO_NAME") --bind $(printf '%q' "$VMS_SD_CARD_BIND")"
    fi
    printf '  %sDetach without stopping anything:%s Ctrl+B, then D\n\n' "$C_BOLD" "$C_RESET"
    sleep 1
    exec tmux attach -t "${VMS_TMUX_SESSION}:shell"
else
    log_warn "Server isn't running — this will be a standalone shell."
    log_warn "It will NOT keep Navidrome alive, and exits the moment you leave it."
    if ! confirm "Continue with a throwaway Ubuntu shell?"; then
        exit "$EXIT_OK"
    fi
    exec proot-distro login "$VMS_DISTRO_NAME" --bind "$VMS_SD_CARD_BIND"
fi
