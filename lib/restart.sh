#!/usr/bin/env bash
# =============================================================================
# lib/restart.sh — music restart
# -----------------------------------------------------------------------------
# Pure orchestration: calls stop.sh then start.sh as subprocesses so the
# stop/start logic itself lives in exactly one place each.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=restart}"

usage() {
    cat <<EOF
${C_BOLD}music restart${C_RESET} — stop then start ${VMS_PROJECT_NAME}

USAGE
  music restart [options]

OPTIONS
  --timeout SECS   Passed through to both stop and start phases
  -y, --yes        Skip confirmation prompts
  -h, --help       Show this help
EOF
}

for arg in "$@"; do
    [ "$arg" = "-h" ] || [ "$arg" = "--help" ] && { usage; exit "$EXIT_OK"; }
done

section "Restarting ${VMS_PROJECT_NAME}"

bash "${VMS_LIB_DIR}/stop.sh" "$@"
stop_rc=$?
if [ "$stop_rc" -ne "$EXIT_OK" ]; then
    log_error "Stop phase failed (exit ${stop_rc}) — aborting restart."
    exit "$stop_rc"
fi

log_info "Pausing briefly for the port to free up..."
sleep 2

bash "${VMS_LIB_DIR}/start.sh" "$@"
exit $?
