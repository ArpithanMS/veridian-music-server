#!/usr/bin/env bash
# =============================================================================
# lib/scan.sh — music scan
# -----------------------------------------------------------------------------
# Uses Navidrome's own `navidrome scan` CLI subcommand rather than touching
# the database directly. This is a blocking operation on Navidrome's side —
# expect it to take a while on a large library.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=scan}"

usage() {
    cat <<EOF
${C_BOLD}music scan${C_RESET} — force a Navidrome library scan

USAGE
  music scan [options]

OPTIONS
  --quick      Incremental scan (navidrome scan) instead of a full rescan
  -h, --help   Show this help

Default is a FULL scan ('navidrome scan --full'), matching "force a scan".
EOF
}

FULL=1
for arg in "$@"; do
    case "$arg" in
        --quick) FULL=0 ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
    esac
done

require_cmd proot-distro || die "proot-distro is not installed." "$EXIT_DEPENDENCY_MISSING"

if ! is_navidrome_running; then
    log_warn "Navidrome doesn't appear to be running. The CLI scan still works directly against the database, but you won't see progress in the web UI until it's up."
fi

section "Scanning library"
start_ts="$(date +%s)"

if [ "$FULL" = "1" ]; then
    log_info "Running full scan (navidrome scan --full)..."
    scan_result="$(ubuntu_exec_nd scan --full 2>&1)"
else
    log_info "Running incremental scan (navidrome scan)..."
    scan_result="$(ubuntu_exec_nd scan 2>&1)"
fi
scan_rc=$?
printf '%s\n' "$scan_result" | sed "s/^/  ${C_DIM}[navidrome]${C_RESET} /"

if [ "$scan_rc" -eq 0 ]; then
    elapsed=$(( $(date +%s) - start_ts ))
    log_success "Scan finished in ${elapsed}s."
    if require_cmd sqlite3; then
        kv_row "Artists" "$(nd_count artist)"
        kv_row "Albums" "$(nd_count album)"
        kv_row "Songs" "$(nd_count media_file)"
    fi
    exit "$EXIT_OK"
else
    die "Scan failed — see output above." "$EXIT_GENERAL"
fi
