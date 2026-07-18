#!/usr/bin/env bash
# =============================================================================
# lib/doctor.sh — music doctor
# -----------------------------------------------------------------------------
# Runs every check the project knows how to run and prints a pass/fail report.
# Exit code is 0 only if every check passed — safe to use in a cron job or
# as a pre-flight gate before `music backup` / `music update`.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=doctor}"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic doctor%s — run the full health-check suite\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

PASS_COUNT=0
FAIL_COUNT=0

check() {
    # check "Label" 0|1 "detail"
    local ok="$2"
    if [ "$ok" = "0" ]; then PASS_COUNT=$((PASS_COUNT + 1)); else FAIL_COUNT=$((FAIL_COUNT + 1)); fi
    pass_fail_row "$1" "$ok" "$3"
}

printf '%sRunning diagnostics for %s...%s\n' "$C_BOLD" "$VMS_PROJECT_NAME" "$C_RESET"

section "Core tools"
require_cmd tmux && check "tmux installed" 0 || check "tmux installed" 1 "pkg install tmux"
require_cmd proot-distro && check "proot-distro installed" 0 || check "proot-distro installed" 1 "pkg install proot-distro"
require_cmd sqlite3 && check "sqlite3 installed" 0 "" || check "sqlite3 installed" 1 "pkg install sqlite (needed for stats/status)"
require_cmd curl && check "curl installed" 0 "" || check "curl installed" 1 "pkg install curl (needed for update/network)"

section "Runtime"
if tmux_session_exists; then check "tmux session" 0 "$VMS_TMUX_SESSION ($(tmux_session_uptime))"
else check "tmux session" 1 "not running — 'music start'"; fi

if [ -d "$VMS_UBUNTU_ROOTFS" ]; then check "Ubuntu rootfs" 0 "$VMS_UBUNTU_ROOTFS"
else check "Ubuntu rootfs" 1 "missing — 'proot-distro install ${VMS_DISTRO_NAME}'"; fi

if [ -x "${VMS_UBUNTU_ROOTFS}${VMS_ND_BIN}" ]; then check "Navidrome binary" 0 "$VMS_ND_BIN"
else check "Navidrome binary" 1 "not found — 'music update'"; fi

if [ -f "${VMS_UBUNTU_ROOTFS}${VMS_ND_CONFIG}" ]; then check "Navidrome config" 0 "$VMS_ND_CONFIG"
else check "Navidrome config" 1 "missing — $VMS_ND_CONFIG"; fi

if is_navidrome_running; then check "Navidrome process" 0 "pid $(navidrome_pid)"
else check "Navidrome process" 1 "not running — 'music start'"; fi

if is_port_listening "$VMS_ND_PORT"; then check "Port ${VMS_ND_PORT}" 0 ""
else check "Port ${VMS_ND_PORT}" 1 "not listening"; fi

section "Networking"
if pgrep -x sshd >/dev/null 2>&1 || pgrep -f sshd >/dev/null 2>&1; then check "SSH daemon" 0 ""
else check "SSH daemon" 1 "not running (optional)"; fi

if require_cmd tailscale; then
    if tailscale ip -4 >/dev/null 2>&1; then check "Tailscale" 0 "$(tailscale ip -4 2>/dev/null | head -n1)"
    else check "Tailscale" 1 "installed but not connected — 'tailscale up'"; fi
else
    check "Tailscale" 1 "not installed (optional)"
fi

if require_cmd curl; then
    if curl -s -o /dev/null --max-time 5 "https://${VMS_INTERNET_CHECK_HOST}"; then check "Internet reachability" 0 ""
    else check "Internet reachability" 1 "cannot reach ${VMS_INTERNET_CHECK_HOST}"; fi
else
    check "Internet reachability" 1 "curl not installed"
fi

section "Storage"
if [ -d "$VMS_MUSIC_INTERNAL" ] && [ -n "$(ls -A "$VMS_MUSIC_INTERNAL" 2>/dev/null)" ]; then
    check "Internal music folder" 0 "$VMS_MUSIC_INTERNAL"
else
    check "Internal music folder" 1 "missing or empty — $VMS_MUSIC_INTERNAL"
fi

if [ -d "$VMS_SD_CARD_BIND" ]; then
    check "SD card mounted" 0 "$VMS_SD_CARD_BIND"
else
    check "SD card mounted" 1 "not accessible — check it's inserted and Termux storage is set up"
fi

if [ -d "$VMS_MUSIC_SDCARD" ] && [ -n "$(ls -A "$VMS_MUSIC_SDCARD" 2>/dev/null)" ]; then
    check "SD card music folder" 0 "$VMS_MUSIC_SDCARD"
else
    check "SD card music folder" 1 "missing or empty — $VMS_MUSIC_SDCARD"
fi

for path in "$VMS_LOG_DIR" "$VMS_BACKUP_DIR" "$VMS_CACHE_DIR"; do
    if [ -w "$path" ]; then check "Writable: ${path#$VMS_HOME/}" 0 ""
    else check "Writable: ${path#$VMS_HOME/}" 1 "check permissions"; fi
done

for label_path in "Internal storage:${VMS_MUSIC_INTERNAL}" "SD card:${VMS_SD_CARD_BIND}"; do
    label="${label_path%%:*}"; path="${label_path#*:}"
    if [ -d "$path" ]; then
        avail_kb="$(df -k "$path" 2>/dev/null | awk 'NR==2{print $4}')"
        if [ -n "$avail_kb" ] && [ "$avail_kb" -lt 512000 ]; then
            check "Free space: ${label}" 1 "$(human_size $((avail_kb * 1024))) free — running low"
        else
            check "Free space: ${label}" 0 "$(human_size $((${avail_kb:-0} * 1024))) free"
        fi
    fi
done

section "Database"
db_path="$(nd_db_path)"
if [ -f "$db_path" ]; then
    check "Navidrome database exists" 0 "$db_path"
    if require_cmd sqlite3; then
        if nd_db_query "SELECT 1;" >/dev/null 2>&1; then
            check "Database readable" 0 ""
        else
            check "Database readable" 1 "sqlite3 could not query it — is it locked or corrupt?"
        fi
    fi
else
    check "Navidrome database exists" 1 "not found — has Navidrome been started at least once?"
fi

# --- Summary -------------------------------------------------------------------
section "Summary"
total=$((PASS_COUNT + FAIL_COUNT))
if [ "$FAIL_COUNT" -eq 0 ]; then
    printf '  %s%s All %d checks passed.%s\n' "$C_GREEN" "$GLYPH_OK" "$total" "$C_RESET"
    exit "$EXIT_OK"
else
    printf '  %s%s %d/%d checks passed, %d failed.%s\n' "$C_RED" "$GLYPH_FAIL" "$PASS_COUNT" "$total" "$FAIL_COUNT" "$C_RESET"
    exit "$EXIT_GENERAL"
fi
