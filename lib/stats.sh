#!/usr/bin/env bash
# =============================================================================
# lib/stats.sh — music stats
# -----------------------------------------------------------------------------
# Library counts come straight from Navidrome's SQLite database — fast, and
# doesn't require the server to be running. "Scans" and "Listening Sessions"
# depend on tables Navidrome's own schema doesn't document as stable across
# versions, so they're best-effort and clearly labelled as such.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=stats}"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic stats%s — library and resource statistics\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

db_path="$(nd_db_path)"

section "Library"
if require_cmd sqlite3 && [ -f "$db_path" ]; then
    kv_row "Artists"   "$(nd_count artist)"
    kv_row "Albums"    "$(nd_count album)"
    kv_row "Songs"     "$(nd_count media_file)"
    kv_row "Playlists" "$(nd_count playlist)"
    kv_row "Users"     "$(nd_count user)"

    # Best-effort: Navidrome's internal schema for scan history / now-playing
    # state isn't a stable public API and can change between releases, so
    # these fall back to "n/a" instead of guessing.
    last_scan="$(nd_db_query "SELECT value FROM property WHERE id='LastScan';" 2>/dev/null)"
    kv_row "Last scan" "${last_scan:-n/a}"

    listening="$(nd_db_query "SELECT COUNT(*) FROM annotation WHERE play_count > 0;" 2>/dev/null)"
    kv_row "Tracks with play history" "${listening:-n/a} ${C_DIM}(best effort — schema varies by version)${C_RESET}"
else
    log_warn "Library stats unavailable — install sqlite3 (pkg install sqlite) and start Navidrome at least once."
fi

section "Resources"
kv_row "CPU load (1/5/15m)" "$(cpu_load_avg)"
kv_row "Memory" "$(mem_summary)"
kv_row "Database size" "$(human_size "$(dir_size_bytes "$db_path")")"
kv_row "Cache size" "$(human_size "$(dir_size_bytes "${VMS_UBUNTU_ROOTFS}${VMS_ND_DATA_DIR}/cache")")"

if is_navidrome_running; then
    pid="$(navidrome_pid)"
    if [ -r "/proc/${pid}/status" ]; then
        rss_kb="$(awk '/VmRSS/{print $2}' "/proc/${pid}/status" 2>/dev/null)"
        [ -n "$rss_kb" ] && kv_row "Navidrome memory (RSS)" "$(human_size $((rss_kb * 1024)))"
    fi
fi
