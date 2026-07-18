#!/usr/bin/env bash
# =============================================================================
# lib/version.sh — music version
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=version}"

CHECK=0
for arg in "$@"; do
    case "$arg" in
        --check) CHECK=1 ;;
        -h|--help)
            printf '%smusic version%s — print version info (add --check to look for updates)\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

VMS_VERSION="$(cat "${VMS_HOME}/VERSION" 2>/dev/null || echo "0.0.0")"

printf '%s%s%s\n' "$C_BOLD" "$VMS_PROJECT_NAME" "$C_RESET"
kv_row "vms CLI" "v${VMS_VERSION}"

nd_version="$(ubuntu_exec "$(printf '%q' "$VMS_ND_BIN") --version" 2>/dev/null | grep -oE 'v?[0-9]+\.[0-9]+\.[0-9]+' | head -n1)"
kv_row "Navidrome" "${nd_version:-${C_DIM}unknown — is it installed?${C_RESET}}"

if [ "$CHECK" = "1" ]; then
    latest_tag="$(nd_latest_version_tag)"
    if [ -n "$latest_tag" ]; then
        latest="${latest_tag#v}"
        if [ "$latest" = "$nd_version" ]; then
            log_success "Navidrome is up to date."
        else
            log_info "Update available: ${nd_version:-unknown} -> ${latest}. Run 'music update'."
        fi
    else
        log_warn "Couldn't reach GitHub to check for updates."
    fi
fi
