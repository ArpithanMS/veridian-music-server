#!/usr/bin/env bash
# =============================================================================
# lib/backup.sh — music backup
# -----------------------------------------------------------------------------
# Two things get backed up, separately, because they change at different
# rates and live in different places:
#
#   1. Navidrome's own database — via its native `navidrome backup create`
#      CLI command (requires Backup.Path set in navidrome.toml; see
#      https://www.navidrome.org/docs/usage/admin/cli/). This is Navidrome's
#      own backup mechanism, not a hand-rolled file copy, so it's safe to run
#      while the server is live.
#   2. Veridian's own config (etc/music.conf) + a manifest — tarred into
#      backups/ so a fresh install can be restored to a known state.
#
# This does NOT back up the music library itself — that's the user's media,
# not application state, and is expected to be far too large for routine
# CLI-triggered backups. Back up your music library with a tool suited to
# bulk file sync (rsync, Syncthing) instead.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=backup}"

usage() {
    cat <<EOF
${C_BOLD}music backup${C_RESET} — create a timestamped backup

USAGE
  music backup [options]

OPTIONS
  --keep N     Prune to the newest N backups after this one (default: from config, ${VMS_BACKUP_KEEP})
  --db-only    Skip Veridian's own config manifest, back up the Navidrome DB only
  -h, --help   Show this help

Backs up Navidrome's database (via its native CLI) and Veridian's own
config. Does NOT back up your music library — use rsync/Syncthing for that.
EOF
}

KEEP="$VMS_BACKUP_KEEP"
DB_ONLY=0
while [ $# -gt 0 ]; do
    case "$1" in
        --keep) KEEP="${2:-$VMS_BACKUP_KEEP}"; shift ;;
        --keep=*) KEEP="${1#*=}" ;;
        --db-only) DB_ONLY=1 ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
    esac
    shift
done

require_cmd proot-distro || die "proot-distro is not installed." "$EXIT_DEPENDENCY_MISSING"

section "Backing up ${VMS_PROJECT_NAME}"

TS="$(date '+%Y%m%d-%H%M%S')"

# --- 1. Navidrome's native database backup -----------------------------------
log_info "Running 'navidrome backup create' inside Ubuntu..."
nd_out="$(ubuntu_exec_nd backup create 2>&1)"
nd_rc=$?
printf '%s\n' "$nd_out" | sed "s/^/  ${C_DIM}[navidrome]${C_RESET} /"

if [ "$nd_rc" -eq 0 ]; then
    log_success "Navidrome database backup created."
else
    log_warn "Navidrome's backup command exited with status ${nd_rc}."
    log_warn "If this is the first run, set [Backup] Path in navidrome.toml — see:"
    log_warn "  https://www.navidrome.org/docs/usage/admin/backup/"
fi

if [ "$KEEP" -gt 0 ] 2>/dev/null; then
    log_info "Pruning Navidrome backups to the newest ${KEEP}..."
    prune_out="$(ubuntu_exec_nd backup prune --keep-count "$KEEP" 2>&1)"
    prune_rc=$?
    printf '%s\n' "$prune_out" | sed "s/^/  ${C_DIM}[navidrome]${C_RESET} /"
    if [ "$prune_rc" -eq 0 ]; then
        log_success "Old Navidrome backups pruned."
    else
        log_warn "Pruning failed (exit ${prune_rc}) — likely [Backup] Path isn't set in navidrome.toml yet."
        log_warn "  https://www.navidrome.org/docs/usage/admin/backup/"
    fi
fi

# --- 2. Veridian's own config manifest -----------------------------------------
if [ "$DB_ONLY" != "1" ]; then
    manifest_dir="$(mktemp -d)"
    trap 'rm -rf "$manifest_dir"' EXIT

    cp "${VMS_ETC_DIR}/music.conf" "${manifest_dir}/music.conf"
    {
        echo "Veridian Music Server — backup manifest"
        echo "Created:      $(date -Iseconds 2>/dev/null || date)"
        echo "vms version:  ${VMS_VERSION}"
        echo "Navidrome:    $(ubuntu_exec "$(printf '%q' "$VMS_ND_BIN") --version" 2>/dev/null | head -n1)"
        echo "tmux session: ${VMS_TMUX_SESSION}"
    } > "${manifest_dir}/MANIFEST.txt"

    archive="${VMS_BACKUP_DIR}/vms-backup-${TS}.tar.gz"
    tar -czf "$archive" -C "$manifest_dir" music.conf MANIFEST.txt
    log_success "Veridian config manifest saved: ${archive}"

    if [ "$KEEP" -gt 0 ] 2>/dev/null; then
        # shellcheck disable=SC2012
        ls -1t "${VMS_BACKUP_DIR}"/vms-backup-*.tar.gz 2>/dev/null | tail -n "+$((KEEP + 1))" | while read -r old; do
            rm -f "$old"
            log_debug "Pruned old manifest: $old"
        done
    fi
fi

exit "$EXIT_OK"
