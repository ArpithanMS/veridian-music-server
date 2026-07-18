#!/usr/bin/env bash
# =============================================================================
# lib/monitor.sh — music monitor
# -----------------------------------------------------------------------------
# A lightweight, dependency-free "htop for Navidrome": redraws every second
# until Ctrl+C. "Connections" counts established sockets on the Navidrome
# port as a proxy for activity — a true requests/sec figure needs Navidrome's
# own Prometheus metrics endpoint enabled (Metrics.Enabled in navidrome.toml,
# added in Navidrome 0.57+); this stays honest about that rather than
# inventing a number.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=monitor}"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic monitor%s — real-time dashboard, updates every second (Ctrl+C to exit)\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

trap 'printf "\n"; exit 0' INT TERM

established_connections() {
    local port="$1"
    if require_cmd ss; then
        ss -tn state established "( dport = :${port} or sport = :${port} )" 2>/dev/null | tail -n +2 | wc -l
    elif require_cmd netstat; then
        netstat -tn 2>/dev/null | grep ":${port} " | grep -c ESTABLISHED
    else
        echo "?"
    fi
}

db_path="$(nd_db_path)"

while true; do
    printf '\033[2J\033[H'   # clear screen, cursor home — cheaper than `clear` in a tight loop
    printf '%s%s%s  %sv%s%s   %s(Ctrl+C to exit)%s\n' \
        "$C_BOLD" "$VMS_PROJECT_NAME" "$C_RESET" "$C_DIM" "$VMS_VERSION" "$C_RESET" "$C_DIM" "$C_RESET"
    printf '%s\n' "$(date '+%Y-%m-%d %H:%M:%S')"

    section "Service"
    if is_navidrome_running; then
        kv_row "Navidrome" "${C_GREEN}${GLYPH_DOT} running${C_RESET} (pid $(navidrome_pid))"
    else
        kv_row "Navidrome" "${C_RED}${GLYPH_DOT} not running${C_RESET}"
    fi
    kv_row "Uptime" "$(tmux_session_uptime)"

    section "Resources"
    kv_row "CPU load (1/5/15m)" "$(cpu_load_avg)"
    kv_row "Memory" "$(mem_summary)"

    section "Network"
    if is_port_listening "$VMS_ND_PORT"; then
        kv_row "Port ${VMS_ND_PORT}" "${C_GREEN}listening${C_RESET}"
        kv_row "Established connections" "$(established_connections "$VMS_ND_PORT")"
    else
        kv_row "Port ${VMS_ND_PORT}" "${C_RED}closed${C_RESET}"
    fi

    section "Library"
    if require_cmd sqlite3 && [ -f "$db_path" ]; then
        now_playing="$(nd_db_query "SELECT COUNT(*) FROM now_playing;" 2>/dev/null)"
        kv_row "Songs playing" "${now_playing:-n/a} ${C_DIM}(best effort)${C_RESET}"
        kv_row "Songs" "$(nd_count media_file)"
    else
        kv_row "Songs playing" "${C_DIM}unavailable${C_RESET}"
    fi

    printf '\n%sTip:%s a real requests/sec figure needs Navidrome'"'"'s Prometheus metrics enabled.\n' "$C_DIM" "$C_RESET"

    sleep 1
done
