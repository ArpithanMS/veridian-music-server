#!/usr/bin/env bash
# =============================================================================
# lib/config.sh — music config
# -----------------------------------------------------------------------------
# Interactive menu over etc/music.conf. Falls back to a read-only dump when
# stdin isn't a TTY (e.g. piped/scripted invocation) since a menu can't do
# anything useful there.
# =============================================================================
set -o pipefail

VMS_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${VMS_HOME:=$(cd "${VMS_LIB_DIR}/.." && pwd)}"
export VMS_HOME
source "${VMS_LIB_DIR}/common.sh"
[ -z "${VMS_ND_BIN:-}" ] && source "${VMS_ETC_DIR}/music.conf"
: "${VMS_CMD:=config}"

CONF_FILE="${VMS_ETC_DIR}/music.conf"

for arg in "$@"; do
    case "$arg" in
        -h|--help)
            printf '%smusic config%s — interactive configuration menu\n' "$C_BOLD" "$C_RESET"
            exit "$EXIT_OK"
            ;;
    esac
done

show_config() {
    section "Current configuration (${CONF_FILE})"
    # Redact anything that looks like a credential.
    sed -E 's/^(VMS_ND_API_PASS=).*/\1"***redacted***"/' "$CONF_FILE" \
        | grep -E '^[A-Z_]+=' \
        | while IFS='=' read -r key val; do
            kv_row "$key" "$val"
        done
}

set_kv() {
    # set_kv KEY VALUE — updates a `KEY="..."` or `KEY=...` line in place.
    local key="$1" val="$2"
    if grep -qE "^${key}=" "$CONF_FILE"; then
        # Use a temp file rather than sed -i for portability (BusyBox sed on
        # some Termux setups doesn't support -i the same way GNU sed does).
        local tmp
        tmp="$(mktemp)"
        awk -v k="$key" -v v="$val" -F'=' '
            $1 == k { print k "=\"" v "\""; next }
            { print }
        ' "$CONF_FILE" > "$tmp" && mv "$tmp" "$CONF_FILE"
        log_success "${key} set to ${val}"
        log_info "Run 'music restart' for this to take effect."
    else
        log_error "Unknown config key: ${key}"
    fi
}

menu() {
    cat <<EOF

${C_BOLD}${VMS_PROJECT_NAME} — configuration${C_RESET}
  1) Show current configuration
  2) Edit music.conf in \$EDITOR
  3) Change Navidrome port     (currently: ${VMS_ND_PORT})
  4) Change Navidrome log level (currently: ${VMS_ND_LOG_LEVEL})
  5) Validate configuration (runs a subset of 'music doctor')
  0) Exit
EOF
}

if [ ! -t 0 ]; then
    log_warn "Not an interactive terminal — showing current config only."
    show_config
    exit "$EXIT_OK"
fi

while true; do
    menu
    printf '%sChoice:%s ' "$C_CYAN" "$C_RESET"
    read -r choice
    case "$choice" in
        1) show_config ;;
        2)
            "${EDITOR:-nano}" "$CONF_FILE"
            log_info "Reloading... run 'music restart' if you changed anything live-affecting."
            ;;
        3)
            printf 'New port [%s]: ' "$VMS_ND_PORT"
            read -r new_port
            [ -n "$new_port" ] && set_kv "VMS_ND_PORT" "$new_port"
            ;;
        4)
            printf 'New log level (trace/debug/info/warn/error) [%s]: ' "$VMS_ND_LOG_LEVEL"
            read -r new_level
            [ -n "$new_level" ] && set_kv "VMS_ND_LOG_LEVEL" "$new_level"
            ;;
        5)
            bash "${VMS_LIB_DIR}/doctor.sh"
            ;;
        0) exit "$EXIT_OK" ;;
        *) log_warn "Unrecognized choice: ${choice}" ;;
    esac
done
