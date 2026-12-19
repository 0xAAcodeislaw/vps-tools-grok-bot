#!/usr/bin/env bash
# Input validators used by menus and CLI helpers.

# shellcheck disable=SC2034
VT_LIB_VALIDATE=1

is_uint() {
    [[ "${1:-}" =~ ^[0-9]+$ ]]
}

valid_port() {
    local p="${1:-}"
    is_uint "$p" || return 1
    [ "$p" -ge 1 ] && [ "$p" -le 65535 ]
}

valid_pkg_name() {
    # Conservative: letters, digits, plus, dot, underscore, hyphen. No spaces or globs.
    [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9+._:-]*$ ]]
}

valid_cmd_name() {
    [[ "${1:-}" =~ ^[A-Za-z0-9._+-]+$ ]]
}

valid_shortcut() {
    [[ "${1:-}" =~ ^[A-Za-z0-9_-]+$ ]]
}

valid_hostname() {
    local h="${1:-}"
    [ "${#h}" -ge 1 ] && [ "${#h}" -le 253 ] || return 1
    [[ "$h" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$ ]]
}

valid_username() {
    [[ "${1:-}" =~ ^[a-z_][a-z0-9_-]*$ ]]
}

valid_github_user() {
    [[ "${1:-}" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,37}[A-Za-z0-9])?$ ]]
}

valid_https_url() {
    local url="${1:-}"
    [[ "$url" == https://* ]] || return 1
    if [[ "$url" =~ [[:space:]] ]]; then
        return 1
    fi
    if [[ "$url" == *';'* || "$url" == *'|'* || "$url" == *'`'* ]]; then
        return 1
    fi
    if [[ "$url" == *'$'* || "$url" == *'<'* || "$url" == *'>'* ]]; then
        return 1
    fi
    if [[ "$url" == *'"'* || "$url" == *"'"* || "$url" == *\\* ]]; then
        return 1
    fi
    return 0
}

valid_ipv4() {
    local ip="${1:-}" o
    local -a octets=()
    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    IFS='.' read -r -a octets <<<"$ip"
    [ "${#octets[@]}" -eq 4 ] || return 1
    for o in "${octets[@]}"; do
        [ "$o" -le 255 ] || return 1
    done
}

valid_ipv6() {
    local ip="${1:-}"
    [[ "$ip" == *:* ]] || return 1
    [[ "$ip" =~ ^[0-9A-Fa-f:]+$ ]] || return 1
    [[ "$ip" != *:::* ]]
}

valid_cidr() {
    local cidr="${1:-}" ip prefix
    if [[ "$cidr" == */* ]]; then
        ip="${cidr%/*}"
        prefix="${cidr##*/}"
        is_uint "$prefix" || return 1
        if valid_ipv4 "$ip"; then
            [ "$prefix" -le 32 ]
            return
        fi
        if valid_ipv6 "$ip"; then
            [ "$prefix" -le 128 ]
            return
        fi
        return 1
    fi
    valid_ipv4 "$cidr" || valid_ipv6 "$cidr"
}

valid_ssh_pubkey() {
    local key="${1:-}"
    [[ "$key" =~ ^(ssh-(rsa|ed25519)|ecdsa-sha2-nistp(256|384|521)|sk-ssh-ed25519@openssh.com|sk-ecdsa-sha2-nistp256@openssh.com)[[:space:]]+[A-Za-z0-9+/=]+ ]]
}

valid_timezone() {
    local tz="${1:-}"
    [[ "$tz" =~ ^[A-Za-z0-9/_+-]+$ ]] || return 1
    [[ "$tz" != *..* ]] || return 1
    [ -e "/usr/share/zoneinfo/${tz}" ]
}

valid_docker_name() {
    [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]]
}

valid_image_ref() {
    # Allow registry/name:tag@digest style without shell metacharacters.
    [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9._/:@-]*$ ]]
}

valid_swap_mb() {
    is_uint "${1:-}" && [ "$1" -ge 64 ] && [ "$1" -le 1048576 ]
}

valid_cron_expr() {
    local expr="${1:-}"
    # Five or six whitespace-separated fields; reject shell metacharacters.
    case "$expr" in
        *';'*|*'|'*|*'&'*|*'`'*|*'$'*|*'<'*|*'>'*) return 1 ;;
    esac
    local -a fields=()
    split_words "$expr" fields
    [ "${#fields[@]}" -eq 5 ] || [ "${#fields[@]}" -eq 6 ]
}

contains_shell_meta() {
    local s="${1:-}"
    if [[ "$s" == *';'* || "$s" == *'|'* || "$s" == *'&'* || "$s" == *'$'* ]]; then
        return 0
    fi
    if [[ "$s" == *'`'* || "$s" == *'<'* || "$s" == *'>'* || "$s" == *'('* ]]; then
        return 0
    fi
    if [[ "$s" == *')'* || "$s" == *'{'* || "$s" == *'}'* || "$s" == *\\* ]]; then
        return 0
    fi
    return 1
}
