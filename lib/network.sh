#!/usr/bin/env bash
# =============================================================================
# lib/network.sh — music network
# -----------------------------------------------------------------------------
# Everything you'd need to point Symfonium (or any Subsonic client) at this
# server, plus a quick reachability check.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=network}"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic network%s — LAN / Tailscale / SSH connectivity summary\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

lan_ip() {
    if require_cmd ip; then
        ip -4 route get 1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if ($i=="src") print $(i+1)}'
    elif require_cmd ifconfig; then
        ifconfig 2>/dev/null | awk '/inet /{print $2}' | grep -v '^127\.' | head -n1
    fi
}

section "Network"
kv_row "Hostname" "$(uname -n 2>/dev/null || echo unknown)"

ip_addr="$(lan_ip)"
kv_row "LAN IP" "${ip_addr:-${C_DIM}unavailable — install iproute2: pkg install iproute2${C_RESET}}"

if require_cmd tailscale; then
    ts_ip="$(tailscale ip -4 2>/dev/null | head -n1)"
    if [ -n "$ts_ip" ]; then
        kv_row "Tailscale IP" "${C_GREEN}${ts_ip}${C_RESET}"
        peers="$(tailscale status 2>/dev/null | grep -vc '^#')"
        kv_row "Tailscale peers seen" "${peers:-0}"
    else
        kv_row "Tailscale IP" "${C_YELLOW}not connected — run: tailscale up${C_RESET}"
    fi
else
    kv_row "Tailscale" "${C_DIM}not installed${C_RESET}"
fi

section "Navidrome"
if is_port_listening "$VMS_ND_PORT"; then
    kv_row "Port ${VMS_ND_PORT}" "${C_GREEN}listening${C_RESET}"
    [ -n "$ip_addr" ] && kv_row "LAN URL" "http://${ip_addr}:${VMS_ND_PORT}"
    [ -n "${ts_ip:-}" ] && kv_row "Tailscale URL" "http://${ts_ip}:${VMS_ND_PORT}"
else
    kv_row "Port ${VMS_ND_PORT}" "${C_RED}closed — server not running${C_RESET}"
fi

section "SSH"
if pgrep -x sshd >/dev/null 2>&1 || pgrep -f sshd >/dev/null 2>&1; then
    kv_row "sshd" "${C_GREEN}running${C_RESET}"
    if is_port_listening "$VMS_SSH_PORT"; then
        kv_row "Port ${VMS_SSH_PORT}" "${C_GREEN}listening${C_RESET}"
        [ -n "$ip_addr" ] && kv_row "SSH (LAN)" "ssh -p ${VMS_SSH_PORT} $(whoami)@${ip_addr}"
        [ -n "${ts_ip:-}" ] && kv_row "SSH (Tailscale)" "ssh -p ${VMS_SSH_PORT} $(whoami)@${ts_ip}"
    else
        kv_row "Port ${VMS_SSH_PORT}" "${C_YELLOW}sshd running but port not confirmed listening${C_RESET}"
    fi
else
    kv_row "sshd" "${C_DIM}not running${C_RESET}"
fi

section "Internet"
if require_cmd curl && curl -s -o /dev/null --max-time 5 "https://${VMS_INTERNET_CHECK_HOST}"; then
    kv_row "Reachability" "${C_GREEN}online${C_RESET} (via ${VMS_INTERNET_CHECK_HOST})"
else
    kv_row "Reachability" "${C_RED}no internet, or ${VMS_INTERNET_CHECK_HOST} unreachable${C_RESET}"
fi
