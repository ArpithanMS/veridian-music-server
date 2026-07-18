#!/usr/bin/env bash
# =============================================================================
# lib/stop.sh — music stop
# -----------------------------------------------------------------------------
# Stop order matters: Navidrome first (graceful SIGTERM, escalating to
# SIGKILL only after a timeout + confirmation), then the tmux session, which
# takes Ubuntu (proot) down with it since tmux is the process tree root.
#
# proot-distro is ptrace-based, not namespace-based, so the Navidrome PID is
# visible in Termux's own process table — we can signal it directly without
# entering the Ubuntu shell.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=stop}"

usage() {
    cat <<EOF
${C_BOLD}music stop${C_RESET} — gracefully stop Navidrome, Ubuntu, and the tmux session

USAGE
  music stop [options]

OPTIONS
  --timeout SECS   How long to wait for a graceful stop before escalating (default 15)
  --force          Skip the graceful phase and kill immediately
  -y, --yes        Skip the force-kill confirmation prompt
  -h, --help       Show this help
EOF
}

VMS_STOP_TIMEOUT=15
VMS_FORCE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --timeout) VMS_STOP_TIMEOUT="${2:-15}"; shift ;;
        --timeout=*) VMS_STOP_TIMEOUT="${1#*=}" ;;
        --force) VMS_FORCE=1 ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
        -y|--yes) : ;;
    esac
    shift
done

_stopped() { ! is_navidrome_running; }

section "Stopping ${VMS_PROJECT_NAME}"

if ! tmux_session_exists && ! is_navidrome_running; then
    log_info "Already stopped — nothing to do."
    exit "$EXIT_OK"
fi

pid="$(navidrome_pid)"

if [ -n "$pid" ]; then
    if [ "$VMS_FORCE" = "1" ]; then
        log_info "Force-killing Navidrome (pid ${pid})..."
        kill -KILL "$pid" 2>/dev/null
    else
        log_info "Sending SIGTERM to Navidrome (pid ${pid})..."
        kill -TERM "$pid" 2>/dev/null
        if spin_until "Waiting for Navidrome to exit" "$VMS_STOP_TIMEOUT" _stopped; then
            log_success "Navidrome stopped gracefully."
        else
            log_warn "Navidrome didn't exit within ${VMS_STOP_TIMEOUT}s."
            if confirm "Force-kill it now?"; then
                kill -KILL "$pid" 2>/dev/null
                sleep 1
                if is_navidrome_running; then
                    log_error "Navidrome (pid ${pid}) survived SIGKILL — check for a stuck process manually."
                else
                    log_success "Navidrome force-killed."
                fi
            else
                log_warn "Leaving Navidrome running at your request. tmux session will NOT be closed."
                exit "$EXIT_GENERAL"
            fi
        fi
    fi
else
    log_info "Navidrome wasn't running."
fi

if tmux_session_exists; then
    tmux kill-session -t "$VMS_TMUX_SESSION" 2>>"$VMS_LOG_FILE"
    log_success "tmux session '${VMS_TMUX_SESSION}' removed (Ubuntu exits with it)."
else
    log_info "No tmux session to remove."
fi

exit "$EXIT_OK"
