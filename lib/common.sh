#!/usr/bin/env bash
# =============================================================================
# lib/common.sh — Veridian Music Server (vms)
# -----------------------------------------------------------------------------
# Shared runtime library sourced by every command module in lib/*.sh.
#
# This file owns:
#   - Terminal colors / Unicode glyphs
#   - Logging (console + persistent log file)
#   - Standard exit codes
#   - Small, reusable helpers (confirm prompts, spinners, byte formatting,
#     tmux/port/process introspection, Navidrome DB access)
#
# CONTRACT
#   A command module (lib/<name>.sh) must, before sourcing this file, define:
#       VMS_HOME   — absolute path to the Veridian project root
#   common.sh then derives VMS_LIB, VMS_ETC, VMS_LOG_DIR, VMS_BACKUP_DIR,
#   VMS_CACHE_DIR from VMS_HOME and creates the runtime dirs if missing.
#
#   Nothing in this file should be duplicated in a command module. If two
#   modules need the same logic, it belongs here.
# =============================================================================

# Guard against double-sourcing (modules may chain-source each other, e.g.
# restart.sh sourcing stop.sh's logic).
# shellcheck disable=SC2034
# ^ Every constant, color and glyph below is consumed by the modules that
#   source this file (lib/*.sh), not by common.sh itself — shellcheck only
#   sees one file at a time, so it flags all of them as unused. Verified
#   against the whole project with: shellcheck -x bin/music lib/*.sh

if [ -n "${VMS_COMMON_LOADED:-}" ]; then
    return 0 2>/dev/null || exit 0
fi
VMS_COMMON_LOADED=1

if [ -z "${VMS_HOME:-}" ]; then
    echo "vms: internal error: VMS_HOME not set before sourcing common.sh" >&2
    exit 70
fi

set -o pipefail

# --- Derived paths -----------------------------------------------------------
VMS_LIB_DIR="${VMS_HOME}/lib"
VMS_ETC_DIR="${VMS_HOME}/etc"
VMS_LOG_DIR="${VMS_HOME}/logs"
VMS_BACKUP_DIR="${VMS_HOME}/backups"
VMS_CACHE_DIR="${VMS_HOME}/cache"
VMS_LOG_FILE="${VMS_LOG_DIR}/vms.log"

mkdir -p "$VMS_LOG_DIR" "$VMS_BACKUP_DIR" "$VMS_CACHE_DIR" 2>/dev/null

# --- Standard exit codes ------------------------------------------------------
# Kept consistent across every module so `music <cmd>; echo $?` is meaningful
# in scripts/automation (e.g. `music doctor` in a cron job).
readonly EXIT_OK=0
readonly EXIT_GENERAL=1
readonly EXIT_USAGE=2
readonly EXIT_NOT_RUNNING=3
readonly EXIT_ALREADY_RUNNING=4
readonly EXIT_DEPENDENCY_MISSING=5
readonly EXIT_TIMEOUT=6
readonly EXIT_CONFIG_ERROR=78

# --- Colors / glyphs -----------------------------------------------------------
# Disabled automatically when stdout isn't a terminal or NO_COLOR is set,
# so piping `music status` into a file or `less` stays clean.
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && command -v tput >/dev/null 2>&1 && [ "$(tput colors 2>/dev/null || echo 0)" -ge 8 ]; then
    C_RESET="$(tput sgr0)"
    C_BOLD="$(tput bold)"
    C_DIM="$(tput dim)"
    C_RED="$(tput setaf 1)"
    C_GREEN="$(tput setaf 2)"
    C_YELLOW="$(tput setaf 3)"
    C_BLUE="$(tput setaf 4)"
    C_MAGENTA="$(tput setaf 5)"
    C_CYAN="$(tput setaf 6)"
else
    C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE="" C_MAGENTA="" C_CYAN=""
fi

GLYPH_OK="✓"
GLYPH_FAIL="✗"
GLYPH_WARN="⚠"
GLYPH_ARROW="➜"
GLYPH_DOT="●"
GLYPH_NOTE="ℹ"

# --- Logging -------------------------------------------------------------------
# log_to_file: always writes; console fns below both print AND log.
log_to_file() {
    printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "${VMS_CMD:-vms}" "$*" >> "$VMS_LOG_FILE" 2>/dev/null
}

log_info()    { printf '%s%s%s %s\n' "$C_BLUE"  "$GLYPH_ARROW" "$C_RESET" "$*"; log_to_file "INFO  $*"; }
log_success() { printf '%s%s%s %s\n' "$C_GREEN" "$GLYPH_OK"    "$C_RESET" "$*"; log_to_file "OK    $*"; }
log_warn()    { printf '%s%s%s %s\n' "$C_YELLOW" "$GLYPH_WARN" "$C_RESET" "$*" >&2; log_to_file "WARN  $*"; }
log_error()   { printf '%s%s%s %s\n' "$C_RED"    "$GLYPH_FAIL" "$C_RESET" "$*" >&2; log_to_file "ERROR $*"; }
log_debug()   { [ "${VMS_DEBUG:-0}" = "1" ] && printf '%s[debug]%s %s\n' "$C_DIM" "$C_RESET" "$*" >&2; log_to_file "DEBUG $*"; return 0; }

# die MESSAGE [EXIT_CODE]  — print error, log it, exit non-zero.
die() {
    local msg="$1"; local code="${2:-$EXIT_GENERAL}"
    log_error "$msg"
    exit "$code"
}

section() {
    printf '\n%s%s %s%s\n' "$C_BOLD" "$C_CYAN" "$*" "$C_RESET"
}

# --- Prompts -------------------------------------------------------------------
# confirm PROMPT — returns 0 (yes) / 1 (no). Auto-yes if VMS_ASSUME_YES=1
# (set by --yes on the CLI) or non-interactive stdin.
confirm() {
    local prompt="${1:-Are you sure?}"
    if [ "${VMS_ASSUME_YES:-0}" = "1" ]; then
        return 0
    fi
    if [ ! -t 0 ]; then
        log_warn "Non-interactive shell, assuming 'no' for: $prompt (pass --yes to override)"
        return 1
    fi
    local reply
    printf '%s%s%s %s [y/N] ' "$C_YELLOW" "$GLYPH_WARN" "$C_RESET" "$prompt"
    read -r reply
    case "$reply" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

# --- Spinner ---------------------------------------------------------------
# spin_until "message" seconds_timeout check_fn [check_fn_args...]
# Polls check_fn once per second until it returns 0 or timeout is hit.
spin_until() {
    local msg="$1"; local timeout="$2"; shift 2
    local check_fn="$1"; shift
    local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    local i=0
    local elapsed=0
    local interactive=1
    [ -t 1 ] || interactive=0

    while [ "$elapsed" -lt "$timeout" ]; do
        if "$check_fn" "$@"; then
            [ "$interactive" = "1" ] && printf '\r\033[K'
            return 0
        fi
        if [ "$interactive" = "1" ]; then
            local frame="${frames:$((i % ${#frames})):1}"
            printf '\r%s%s%s %s (%ss)' "$C_CYAN" "$frame" "$C_RESET" "$msg" "$elapsed"
        fi
        sleep 1
        i=$((i + 1))
        elapsed=$((elapsed + 1))
    done
    [ "$interactive" = "1" ] && printf '\r\033[K'
    return 1
}

# --- Formatting helpers ------------------------------------------------------
# human_size BYTES — render bytes as a human-readable size (KiB/MiB/GiB).
human_size() {
    local bytes="${1:-0}"
    awk -v b="$bytes" 'BEGIN {
        split("B KiB MiB GiB TiB", units, " ")
        u = 1
        while (b >= 1024 && u < 5) { b /= 1024; u++ }
        printf "%.1f %s", b, units[u]
    }'
}

# dir_size PATH — total size of a directory in bytes (0 if missing).
dir_size_bytes() {
    local path="$1"
    [ -e "$path" ] || { echo 0; return; }
    du -sk "$path" 2>/dev/null | awk '{print $1 * 1024}'
}

# kv_row LABEL VALUE — aligned "label: value" line for status-style output.
kv_row() {
    printf '  %s%-22s%s %s\n' "$C_DIM" "$1" "$C_RESET" "$2"
}

pass_fail_row() {
    # pass_fail_row LABEL 0|1 [DETAIL]
    local label="$1" ok="$2" detail="${3:-}"
    if [ "$ok" = "0" ]; then
        printf '  %s%s%s %-24s %s\n' "$C_GREEN" "$GLYPH_OK" "$C_RESET" "$label" "$detail"
    else
        printf '  %s%s%s %-24s %s\n' "$C_RED" "$GLYPH_FAIL" "$C_RESET" "$label" "$detail"
    fi
}

# --- Dependency check ---------------------------------------------------------
require_cmd() {
    # require_cmd CMD [INSTALL_HINT]
    command -v "$1" >/dev/null 2>&1
}

# --- tmux helpers --------------------------------------------------------------
tmux_session_exists() {
    tmux has-session -t "${VMS_TMUX_SESSION}" 2>/dev/null
}

tmux_session_uptime() {
    # Prints a human string like "2h 14m", or "-" if not running.
    if ! tmux_session_exists; then
        echo "-"
        return
    fi
    local created
    created="$(tmux display-message -p -t "${VMS_TMUX_SESSION}" '#{session_created}' 2>/dev/null)"
    [ -z "$created" ] && { echo "-"; return; }
    local now secs
    now="$(date +%s)"
    secs=$((now - created))
    local h=$((secs / 3600))
    local m=$(((secs % 3600) / 60))
    if [ "$h" -gt 0 ]; then
        echo "${h}h ${m}m"
    else
        echo "${m}m"
    fi
}

# --- Process / port helpers -----------------------------------------------
navidrome_pid() {
    # proot is ptrace-based, not a PID-namespace container, so the Navidrome
    # process is visible directly from Termux's own process table.
    pgrep -f "[n]avidrome.*--configfile" 2>/dev/null | head -n1
}

is_navidrome_running() {
    [ -n "$(navidrome_pid)" ]
}

is_port_listening() {
    local port="$1"
    if require_cmd ss; then
        ss -tln 2>/dev/null | awk '{print $4}' | grep -qE "[.:]${port}\$"
    elif require_cmd netstat; then
        netstat -tln 2>/dev/null | awk '{print $4}' | grep -qE "[.:]${port}\$"
    else
        # Last resort: try to open the port ourselves.
        (exec 3<>"/dev/tcp/127.0.0.1/${port}") 2>/dev/null && { exec 3>&-; return 0; } || return 1
    fi
}

# --- Navidrome SQLite DB access ------------------------------------------------
# proot-distro's rootfs is plain files on Termux's own filesystem (proot does
# not create a real chroot/namespace), so we can read the Navidrome SQLite DB
# straight from Termux without entering the Ubuntu shell.
nd_db_path() {
    echo "${VMS_UBUNTU_ROOTFS}${VMS_ND_DATA_DIR}/navidrome.db"
}

nd_db_query() {
    # nd_db_query "SELECT ...;" — prints result or nothing on any failure.
    # Every caller MUST treat empty output as "unavailable", not "zero".
    local sql="$1"
    local db
    db="$(nd_db_path)"
    if ! require_cmd sqlite3; then
        return 1
    fi
    [ -f "$db" ] || return 1
    sqlite3 -readonly -noheader "$db" "$sql" 2>/dev/null
}

# nd_count TABLE — row count, or "?" when the DB/table/sqlite3 is unavailable.
# Navidrome's schema is internal and can change between versions, so every
# caller treats "?" as "unknown", never as zero.
nd_count() {
    local result
    result="$(nd_db_query "SELECT COUNT(*) FROM ${1};")"
    [ -z "$result" ] && result="?"
    echo "$result"
}

# --- Resource snapshot (shared by status.sh, stats.sh, monitor.sh) -------------
cpu_load_avg() {
    if [ -r /proc/loadavg ]; then
        awk '{print $1", "$2", "$3}' /proc/loadavg
    elif require_cmd uptime; then
        uptime | sed -E 's/.*load average[s]?: *//'
    else
        echo "unavailable"
    fi
}

mem_summary() {
    # "used MiB / total MiB (pct%)" — /proc/meminfo is present on every
    # Linux kernel, Android included, so this needs no external binary.
    if [ -r /proc/meminfo ]; then
        awk '
            /^MemTotal:/     {total=$2}
            /^MemAvailable:/ {avail=$2}
            END {
                if (total <= 0) { print "unavailable"; exit }
                used = total - avail
                pct = used / total * 100
                printf "%.0f MiB / %.0f MiB (%.0f%%)", used/1024, total/1024, pct
            }
        ' /proc/meminfo
    else
        echo "unavailable"
    fi
}

# --- GitHub release lookup (shared by version.sh, update.sh) -------------------
# Cached for VMS_RELEASE_CACHE_TTL seconds in cache/ so `music version --check`
# and `music update` run back-to-back don't hit the API twice.
VMS_RELEASE_CACHE_TTL=300

github_latest_release_json() {
    # github_latest_release_json REPO — prints raw JSON on stdout.
    local repo="$1"
    local cache_file
    cache_file="${VMS_CACHE_DIR}/gh-release-$(echo "$repo" | tr '/' '_').json"
    if [ -f "$cache_file" ]; then
        local age
        age=$(( $(date +%s) - $(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null || echo 0) ))
        if [ "$age" -lt "$VMS_RELEASE_CACHE_TTL" ]; then
            cat "$cache_file"
            return 0
        fi
    fi
    require_cmd curl || return 1
    local json
    json="$(curl -fsSL --max-time 10 "https://api.github.com/repos/${repo}/releases/latest" 2>/dev/null)" || return 1
    [ -z "$json" ] && return 1
    echo "$json" > "$cache_file" 2>/dev/null
    echo "$json"
}

nd_latest_version_tag() {
    # Prints the latest release tag (e.g. "v0.63.2"), or nothing on failure.
    local json
    json="$(github_latest_release_json "${VMS_ND_REPO}")" || return 1
    if require_cmd jq; then
        echo "$json" | jq -r '.tag_name // empty'
    else
        echo "$json" | grep -m1 '"tag_name"' | sed -E 's/.*"tag_name": *"([^"]+)".*/\1/'
    fi
}

nd_latest_asset_url() {
    # nd_latest_asset_url ARCH_SUFFIX — browser_download_url of the .tar.gz
    # asset matching e.g. "linux_arm64", or nothing on failure.
    local arch="$1"
    local json
    json="$(github_latest_release_json "${VMS_ND_REPO}")" || return 1
    if require_cmd jq; then
        echo "$json" | jq -r --arg a "_${arch}.tar.gz" \
            '.assets[]? | select(.name | endswith($a)) | .browser_download_url' | head -n1
    else
        # Best-effort parse without jq: find the asset object whose "name"
        # ends with the wanted suffix, then the browser_download_url that
        # follows it. Fragile by nature of grep-based JSON handling — this
        # is the fallback path; installing jq in Termux is recommended.
        echo "$json" | tr ',' '\n' | grep -B2 "\"name\": *\"[^\"]*_${arch}\.tar\.gz\"" \
            | grep '"browser_download_url"' | head -n1 \
            | sed -E 's/.*"browser_download_url": *"([^"]+)".*/\1/'
    fi
}

# --- proot / Ubuntu exec helper -------------------------------------------------
# ubuntu_exec CMD... — runs a command inside the Ubuntu rootfs via
# proot-distro, with the SD card bind mount the project relies on. Used for
# anything that must run Navidrome's own binary/CLI (scan, backup, update,
# version checks) rather than touching its files directly.
ubuntu_exec() {
    proot-distro login "${VMS_DISTRO_NAME}" --bind "${VMS_SD_CARD_BIND}" -- bash -lc "$*"
}

# --- Startup command construction ----------------------------------------------
# The environment every Navidrome invocation — server OR CLI — needs so it
# resolves the same MusicFolder/DataFolder as the live service, regardless
# of what is or isn't hardcoded in navidrome.toml. This is the single most
# important piece of shared state in the project: scan.sh and backup.sh
# invoking the CLI WITHOUT this would silently talk to a different (likely
# freshly-created, empty) database than the one the running server uses.
nd_env_exports() {
    printf 'export ND_MUSICFOLDER=%q ND_DATAFOLDER=%q ND_LOGLEVEL=%q ND_CONFIGFILE=%q' \
        "${VMS_MUSIC_UNIFIED}" "${VMS_ND_DATA_DIR}" "${VMS_ND_LOG_LEVEL}" "${VMS_ND_CONFIG}"
}

# The exact command line tmux hands to proot-distro to bring the server up.
navidrome_start_cmdline() {
    printf '%s ND_PORT=%q; exec %q --configfile %q' \
        "$(nd_env_exports)" "${VMS_ND_PORT}" "${VMS_ND_BIN}" "${VMS_ND_CONFIG}"
}

# ubuntu_exec_nd ARG... — run the Navidrome binary itself (not the server
# it's currently running as) inside Ubuntu, with the same environment as
# the live service, so its view of the library/database matches. Use this
# for scan/backup/user-management CLI calls; a bare `--version` check needs
# no DB access so it doesn't require this.
ubuntu_exec_nd() {
    local q_args="" a
    for a in "$@"; do
        q_args="${q_args} $(printf '%q' "$a")"
    done
    ubuntu_exec "$(nd_env_exports); exec $(printf '%q' "$VMS_ND_BIN") --configfile $(printf '%q' "$VMS_ND_CONFIG")${q_args}"
}

export VMS_LIB_DIR VMS_ETC_DIR VMS_LOG_DIR VMS_BACKUP_DIR VMS_CACHE_DIR VMS_LOG_FILE
