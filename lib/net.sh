#!/usr/bin/env bash
# Network information helpers.

# shellcheck disable=SC2034
VT_LIB_NET=1

get_local_ip() {
    local ip_addr=""
    if have_cmd ip; then
        ip_addr="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)"
    fi
    if [ -z "$ip_addr" ] && have_cmd hostname; then
        ip_addr="$(hostname -I 2>/dev/null | awk '{print $1; exit}' || true)"
    fi
    printf '%s\n' "$ip_addr"
}

get_ip_info() {
    PUB_IPV4=""
    PUB_IPV6=""
    IP_COUNTRY=""
    IP_CITY=""
    IP_ISP=""
    if have_cmd curl; then
        PUB_IPV4="$(curl -4 -fsS --max-time 3 https://api.ipify.org 2>/dev/null || true)"
        if [ -z "$PUB_IPV4" ]; then
            PUB_IPV4="$(curl -4 -fsS --max-time 3 https://ipinfo.io/ip 2>/dev/null || true)"
        fi
        PUB_IPV6="$(curl -6 -fsS --max-time 2 https://api64.ipify.org 2>/dev/null || true)"
        if [ -z "$PUB_IPV6" ]; then
            PUB_IPV6="$(curl -6 -fsS --max-time 2 https://v6.ipinfo.io/ip 2>/dev/null || true)"
        fi
        local info=""
        info="$(curl -fsS --max-time 3 https://ipinfo.io/json 2>/dev/null || true)"
        if [ -n "$info" ] && have_cmd jq; then
            IP_COUNTRY="$(printf '%s' "$info" | jq -r '.country // empty')"
            IP_CITY="$(printf '%s' "$info" | jq -r '.city // empty')"
            IP_ISP="$(printf '%s' "$info" | jq -r '.org // empty')"
        elif [ -n "$info" ]; then
            IP_COUNTRY="$(printf '%s\n' "$info" | awk -F'"' '/"country"/ {print $4; exit}')"
            IP_CITY="$(printf '%s\n' "$info" | awk -F'"' '/"city"/ {print $4; exit}')"
            IP_ISP="$(printf '%s\n' "$info" | awk -F'"' '/"org"/ {print $4; exit}')"
        fi
    fi
    if [ -z "$PUB_IPV4" ]; then
        PUB_IPV4="$(get_local_ip)"
    fi
    return 0
}

get_net_traffic() {
    awk 'BEGIN { rx_total = 0; tx_total = 0 }
        NR > 2 {
            iface = $1
            sub(/:$/, "", iface)
            if (iface == "lo") next
            rx_total += $2
            tx_total += $10
        }
        END {
            split("B KB MB GB TB PB", u, " ")
            rx = rx_total; tx = tx_total
            ri = 1; ti = 1
            while (rx >= 1024 && ri < 6) { rx /= 1024; ri++ }
            while (tx >= 1024 && ti < 6) { tx /= 1024; ti++ }
            printf "%.2f%s %.2f%s\n", rx, u[ri], tx, u[ti]
        }' /proc/net/dev 2>/dev/null || printf '0.00B 0.00B\n'
}

cpu_usage_percent() {
    local a b
    a="$(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8, $2+$3+$4+$6+$7+$8}' /proc/stat 2>/dev/null || true)"
    sleep 0.4
    b="$(awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8, $2+$3+$4+$6+$7+$8}' /proc/stat 2>/dev/null || true)"
    awk -v a="$a" -v b="$b" 'BEGIN {
        split(a, A, " "); split(b, B, " ")
        dt = B[1] - A[1]; du = B[2] - A[2]
        if (dt <= 0) { print "N/A"; exit }
        printf "%.1f%%", (du * 100) / dt
    }'
}

detect_virt() {
    if have_cmd systemd-detect-virt; then
        systemd-detect-virt 2>/dev/null || printf 'none\n'
    elif [ -r /proc/1/environ ] && tr '\0' '\n' </proc/1/environ 2>/dev/null | grep -q '^container='; then
        tr '\0' '\n' </proc/1/environ | awk -F= '/^container=/{print $2; exit}'
    elif grep -qa container= /proc/1/environ 2>/dev/null; then
        printf 'container\n'
    else
        printf '未知\n'
    fi
}

count_proc_socks() {
    local file="$1"
    if [ -r "$file" ]; then
        awk 'NR>1{c++} END{print c+0}' "$file"
    else
        printf '0\n'
    fi
}

count_tcp_connections() {
    if have_cmd ss; then
        ss -tan 2>/dev/null | awk 'NR>1{c++} END{print c+0}'
    else
        local n4 n6
        n4="$(count_proc_socks /proc/net/tcp)"
        n6="$(count_proc_socks /proc/net/tcp6)"
        printf '%s\n' "$((n4 + n6))"
    fi
}

count_udp_connections() {
    if have_cmd ss; then
        ss -uan 2>/dev/null | awk 'NR>1{c++} END{print c+0}'
    else
        local n4 n6
        n4="$(count_proc_socks /proc/net/udp)"
        n6="$(count_proc_socks /proc/net/udp6)"
        printf '%s\n' "$((n4 + n6))"
    fi
}

dns_list() {
    awk '/^nameserver/{printf "%s ", $2}' /etc/resolv.conf 2>/dev/null
}

using_systemd_resolved() {
    is_systemd && have_cmd resolvectl && systemctl is-active --quiet systemd-resolved 2>/dev/null
}
