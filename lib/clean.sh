#!/usr/bin/env bash
# =============================================================================
# lib/clean.sh — music clean
# -----------------------------------------------------------------------------
# Clears Navidrome's transcoding/image cache, rotates vms's own log, and
# clears Veridian's scratch cache dir. Never touches the database or the
# music library.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=clean}"

usage() {
    cat <<EOF
${C_BOLD}music clean${C_RESET} — remove cache, old logs, and temp files

USAGE
  music clean [options]

OPTIONS
  --cache-only   Only clear Navidrome's cache (transcode/image thumbnails)
  --logs-only    Only rotate/prune vms's own log
  -y, --yes      Skip the confirmation prompt
  -h, --help     Show this help
EOF
}

DO_CACHE=1
DO_LOGS=1
while [ $# -gt 0 ]; do
    case "$1" in
        --cache-only) DO_LOGS=0 ;;
        --logs-only) DO_CACHE=0 ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
        -y|--yes) : ;;
    esac
    shift
done

section "Cleaning ${VMS_PROJECT_NAME}"

nd_cache_dir="${VMS_UBUNTU_ROOTFS}${VMS_ND_DATA_DIR}/cache"
before=0

if [ "$DO_CACHE" = "1" ]; then
    cache_size="$(dir_size_bytes "$nd_cache_dir")"
    if [ "$cache_size" -gt 0 ]; then
        log_info "Navidrome cache (${nd_cache_dir}): $(human_size "$cache_size")"
        if confirm "Delete contents of Navidrome's cache?"; then
            before=$((before + cache_size))
            find "$nd_cache_dir" -mindepth 1 -delete 2>/dev/null
            log_success "Navidrome cache cleared."
        else
            log_info "Skipped Navidrome cache."
        fi
    else
        log_info "Navidrome cache is already empty (or not found)."
    fi

    vms_cache_size="$(dir_size_bytes "$VMS_CACHE_DIR")"
    if [ "$vms_cache_size" -gt 0 ]; then
        before=$((before + vms_cache_size))
        find "$VMS_CACHE_DIR" -mindepth 1 -delete 2>/dev/null
        log_success "Veridian scratch cache cleared ($(human_size "$vms_cache_size"))."
    fi
fi

if [ "$DO_LOGS" = "1" ]; then
    if [ -f "$VMS_LOG_FILE" ]; then
        log_size="$(dir_size_bytes "$VMS_LOG_FILE")"
        # Rotate if the active log has grown past 5 MiB.
        if [ "$log_size" -gt $((5 * 1024 * 1024)) ]; then
            rotated="${VMS_LOG_DIR}/vms.log.$(date +%Y%m%d%H%M%S)"
            mv "$VMS_LOG_FILE" "$rotated"
            gzip "$rotated" 2>/dev/null
            : > "$VMS_LOG_FILE"
            log_success "Rotated vms.log (was $(human_size "$log_size"))."
        fi
    fi
    # Prune rotated logs older than the configured retention window.
    pruned=0
    while IFS= read -r old; do
        rm -f "$old"
        pruned=$((pruned + 1))
    done < <(find "$VMS_LOG_DIR" -maxdepth 1 -name 'vms.log.*' -mtime "+${VMS_LOG_RETENTION_DAYS}" 2>/dev/null)
    [ "$pruned" -gt 0 ] && log_success "Pruned ${pruned} rotated log(s) older than ${VMS_LOG_RETENTION_DAYS} days."
fi

if [ "$before" -gt 0 ]; then
    printf '\n%sReclaimed approximately %s.%s\n' "$C_GREEN" "$(human_size "$before")" "$C_RESET"
fi
