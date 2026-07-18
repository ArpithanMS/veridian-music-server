#!/usr/bin/env bash
# =============================================================================
# lib/status.sh — music status
# -----------------------------------------------------------------------------
# One-shot snapshot of everything: service state, network, storage, resources,
# and library stats. For a continuously-updating view, see lib/monitor.sh.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=status}"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic status%s — full status report (server, network, storage, library)\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

printf '%s%s%s  %sv%s%s\n' "$C_BOLD" "$VMS_PROJECT_NAME" "$C_RESET" "$C_DIM" "$VMS_VERSION" "$C_RESET"

# --- Server ------------------------------------------------------------------
section "Server"
if tmux_session_exists; then
    kv_row "tmux session" "${C_GREEN}${GLYPH_DOT} running${C_RESET} (${VMS_TMUX_SESSION})"
    kv_row "Uptime" "$(tmux_session_uptime)"
else
    kv_row "tmux session" "${C_RED}${GLYPH_DOT} not running${C_RESET}"
fi

if is_navidrome_running; then
    kv_row "Navidrome" "${C_GREEN}${GLYPH_DOT} running${C_RESET} (pid $(navidrome_pid))"
else
    kv_row "Navidrome" "${C_RED}${GLYPH_DOT} not running${C_RESET}"
fi

if is_port_listening "$VMS_ND_PORT"; then
    kv_row "Port ${VMS_ND_PORT}" "${C_GREEN}listening${C_RESET}"
else
    kv_row "Port ${VMS_ND_PORT}" "${C_RED}closed${C_RESET}"
fi

if pgrep -x sshd >/dev/null 2>&1 || pgrep -f sshd >/dev/null 2>&1; then
    kv_row "SSH" "${C_GREEN}${GLYPH_DOT} running${C_RESET} (port ${VMS_SSH_PORT})"
else
    kv_row "SSH" "${C_DIM}not running${C_RESET}"
fi

if require_cmd tailscale; then
    ts_ip="$(tailscale ip -4 2>/dev/null | head -n1)"
    if [ -n "$ts_ip" ]; then
        kv_row "Tailscale" "${C_GREEN}${GLYPH_DOT} connected${C_RESET} (${ts_ip})"
    else
        kv_row "Tailscale" "${C_YELLOW}installed, not connected${C_RESET}"
    fi
else
    kv_row "Tailscale" "${C_DIM}not installed${C_RESET}"
fi

# --- Storage -------------------------------------------------------------------
section "Storage"
for label_path in "Internal Music:${VMS_MUSIC_INTERNAL}" "SD Card Music:${VMS_MUSIC_SDCARD}"; do
    label="${label_path%%:*}"
    path="${label_path#*:}"
    if [ -d "$path" ]; then
        avail="$(df -h "$path" 2>/dev/null | awk 'NR==2{print $4}')"
        kv_row "$label" "${path}  ${C_DIM}(${avail:-?} free)${C_RESET}"
    else
        kv_row "$label" "${C_RED}not found${C_RESET} (${path})"
    fi
done

db_path="$(nd_db_path)"
kv_row "Database size" "$(human_size "$(dir_size_bytes "$db_path")")"
kv_row "Cache size" "$(human_size "$(dir_size_bytes "${VMS_UBUNTU_ROOTFS}${VMS_ND_DATA_DIR}/cache")")"

# --- Resources -------------------------------------------------------------
section "Resources"
kv_row "CPU load (1/5/15m)" "$(cpu_load_avg)"
kv_row "Memory" "$(mem_summary)"

# --- Library -----------------------------------------------------------------
section "Library"
if require_cmd sqlite3 && [ -f "$db_path" ]; then
    kv_row "Artists" "$(nd_count artist)"
    kv_row "Albums" "$(nd_count album)"
    kv_row "Songs" "$(nd_count media_file)"
    kv_row "Playlists" "$(nd_count playlist)"
    kv_row "Users" "$(nd_count user)"
else
    kv_row "Library stats" "${C_DIM}unavailable — install sqlite3 (pkg install sqlite) and ensure Navidrome has started at least once${C_RESET}"
fi

printf '\n%sRun%s music doctor %sfor a full health check, or%s music stats %sfor more detail.%s\n' \
    "$C_DIM" "$C_RESET" "$C_CYAN" "$C_DIM" "$C_CYAN" "$C_RESET"
