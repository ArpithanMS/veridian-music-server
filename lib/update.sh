#!/usr/bin/env bash
# =============================================================================
# lib/update.sh — music update
# -----------------------------------------------------------------------------
# Sequence, deliberately in this order so a bad download or a bad release
# never touches the running service:
#
#   1. Look up the latest release on GitHub, compare to the installed version
#   2. Download the matching architecture's tarball to a scratch dir
#   3. Sanity-check the new binary (`--version`) BEFORE anything live is touched
#   4. Stop the service
#   5. Back up the current binary, install the new one
#   6. Start the service, verify it actually comes up
#   7. On any failure after step 4: restore the backed-up binary and restart
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=update}"

usage() {
    cat <<EOF
${C_BOLD}music update${C_RESET} — update Navidrome to the latest GitHub release

USAGE
  music update [options]

OPTIONS
  --check      Only check whether an update is available; don't install it
  --force      Reinstall even if already on the latest version
  -y, --yes    Skip the confirmation prompt
  -h, --help   Show this help

Downloads navidrome_<version>_${VMS_ND_ARCH}.tar.gz from ${VMS_ND_REPO}.
Architecture is set by VMS_ND_ARCH in etc/music.conf — confirm yours with
'uname -m' inside 'music shell' if you're not sure.
EOF
}

CHECK_ONLY=0
FORCE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --check) CHECK_ONLY=1 ;;
        --force) FORCE=1 ;;
        -h|--help) usage; exit "$EXIT_OK" ;;
        -y|--yes) : ;;
    esac
    shift
done

require_cmd curl || die "curl is not installed. Install it with: pkg install curl" "$EXIT_DEPENDENCY_MISSING"
require_cmd proot-distro || die "proot-distro is not installed." "$EXIT_DEPENDENCY_MISSING"

section "Checking for Navidrome updates"

current_version="$(ubuntu_exec "$(printf '%q' "$VMS_ND_BIN") --version" 2>/dev/null | grep -oE 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -n1)"
if [ -z "$current_version" ]; then
    log_warn "Couldn't determine the currently installed version (is Navidrome installed yet?)."
    current_version="unknown"
fi

latest_tag="$(nd_latest_version_tag)"
if [ -z "$latest_tag" ]; then
    die "Couldn't reach GitHub to check the latest release. Check your internet connection." "$EXIT_GENERAL"
fi
latest_version="${latest_tag#v}"

kv_row "Installed" "$current_version"
kv_row "Latest" "$latest_version"

if [ "$current_version" = "$latest_version" ] && [ "$FORCE" != "1" ]; then
    log_success "Already on the latest version."
    exit "$EXIT_OK"
fi

if [ "$CHECK_ONLY" = "1" ]; then
    log_info "An update is available: ${current_version} -> ${latest_version}. Run 'music update' to install it."
    exit "$EXIT_OK"
fi

if ! confirm "Update Navidrome ${current_version} -> ${latest_version}?"; then
    log_info "Update cancelled."
    exit "$EXIT_OK"
fi

# --- Download ------------------------------------------------------------------
asset_url="$(nd_latest_asset_url "$VMS_ND_ARCH")"
if [ -z "$asset_url" ]; then
    die "Couldn't find a ${VMS_ND_ARCH} asset in the ${latest_tag} release. Check VMS_ND_ARCH in etc/music.conf." "$EXIT_GENERAL"
fi
log_info "Downloading: $asset_url"

scratch="/tmp/vms-update-${latest_version}"
dl_cmd="rm -rf $(printf '%q' "$scratch") && mkdir -p $(printf '%q' "$scratch") && cd $(printf '%q' "$scratch") && curl -fL --progress-bar -o navidrome.tar.gz $(printf '%q' "$asset_url") && tar -xzf navidrome.tar.gz"
if ! ubuntu_exec "$dl_cmd"; then
    die "Download or extraction failed." "$EXIT_GENERAL"
fi

# --- Sanity-check the new binary BEFORE touching anything live -----------------
new_version="$(ubuntu_exec "${scratch}/navidrome --version" 2>/dev/null | grep -oE 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -n1)"
if [ -z "$new_version" ]; then
    ubuntu_exec "rm -rf $(printf '%q' "$scratch")" 2>/dev/null
    die "Downloaded binary failed its version check — aborting before touching the live install." "$EXIT_GENERAL"
fi
log_success "Downloaded and verified navidrome ${new_version}."

# --- Stop, backup, replace, start ----------------------------------------------
was_running=0
if is_navidrome_running || tmux_session_exists; then
    was_running=1
    log_info "Stopping the service for the swap..."
    bash "${VMS_LIB_DIR}/stop.sh" --yes || die "Failed to stop the running service — aborting update." "$EXIT_GENERAL"
fi

backup_bin="${VMS_ND_BIN}.bak-${current_version}-$(date +%Y%m%d%H%M%S)"
log_info "Backing up current binary to ${backup_bin}"
if ! ubuntu_exec "cp $(printf '%q' "$VMS_ND_BIN") $(printf '%q' "$backup_bin")" 2>/dev/null; then
    log_warn "No existing binary to back up (fresh install?)."
fi

log_info "Installing navidrome ${new_version}..."
if ! ubuntu_exec "cp ${scratch}/navidrome $(printf '%q' "$VMS_ND_BIN") && chmod +x $(printf '%q' "$VMS_ND_BIN")"; then
    log_error "Failed to install the new binary — attempting rollback."
    ubuntu_exec "cp $(printf '%q' "$backup_bin") $(printf '%q' "$VMS_ND_BIN") && chmod +x $(printf '%q' "$VMS_ND_BIN")" 2>/dev/null
    [ "$was_running" = "1" ] && bash "${VMS_LIB_DIR}/start.sh" --yes
    exit "$EXIT_GENERAL"
fi

ubuntu_exec "rm -rf $(printf '%q' "$scratch")" 2>/dev/null

if [ "$was_running" = "1" ]; then
    log_info "Starting the service back up..."
    if bash "${VMS_LIB_DIR}/start.sh" --yes --timeout 30; then
        log_success "Update complete: ${current_version} -> ${new_version}. Service is back up."
        exit "$EXIT_OK"
    else
        log_error "New version failed to start — rolling back to ${current_version}."
        ubuntu_exec "cp $(printf '%q' "$backup_bin") $(printf '%q' "$VMS_ND_BIN") && chmod +x $(printf '%q' "$VMS_ND_BIN")" 2>/dev/null
        if bash "${VMS_LIB_DIR}/start.sh" --yes --timeout 30; then
            log_warn "Rolled back to ${current_version} successfully. ${new_version} did not start cleanly — investigate before retrying 'music update'."
            exit "$EXIT_GENERAL"
        else
            die "Rollback also failed to start. Manual intervention needed — backup binary is at ${backup_bin}." "$EXIT_GENERAL"
        fi
    fi
else
    log_success "Update complete: ${current_version} -> ${new_version}. Service was not running, so it wasn't started."
    exit "$EXIT_OK"
fi
