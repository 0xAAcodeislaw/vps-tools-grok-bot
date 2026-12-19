#!/usr/bin/env bash
# System information report.

sys_info() {
    safe_clear
    log_info "正在查询系统信息..."

    get_ip_info

    local hostname os_info kernel_ver virt_type
    hostname="$(uname -n)"
    os_info="$(os_pretty)"
    kernel_ver="$(uname -r)"
    virt_type="$(detect_virt)"

    local cpu_arch cpu_model cpu_cores cpu_freq cpu_usage
    cpu_arch="$(uname -m)"
    cpu_model="$(lscpu 2>/dev/null | awk -F': +' '/Model name:/ {print $2; exit}')"
    if [ -z "$cpu_model" ]; then
        cpu_model="$(awk -F': +' '/model name|Hardware|Processor/ {print $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
    fi
    if [ -z "$cpu_model" ]; then
        cpu_model="未知"
    fi
    cpu_cores="$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || printf '1')"
    cpu_freq="$(awk -F': +' '/cpu MHz/ {printf "%.2f GHz", $2/1000; exit}' /proc/cpuinfo 2>/dev/null || true)"
    if [ -z "$cpu_freq" ]; then
        cpu_freq="未知"
    fi
    cpu_usage="$(cpu_usage_percent)"

    local load mem_info swap_info disk_info
    load="$(awk '{print $1, $2, $3}' /proc/loadavg 2>/dev/null || uptime)"
    if have_cmd free; then
        mem_info="$(free -m 2>/dev/null | awk 'NR==2{printf "%sM / %sM (%.1f%%)", $3, $2, ($2>0 ? $3*100/$2 : 0)}')"
        swap_info="$(free -m 2>/dev/null | awk 'NR==3{printf "%sM / %sM (%.1f%%)", $3, $2, ($2>0 ? $3*100/$2 : 0)}')"
    else
        mem_info="$(awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{u=t-a; printf "%.0fM / %.0fM (%.1f%%)", u/1024, t/1024, (t>0?u*100/t:0)}' /proc/meminfo)"
        swap_info="$(awk '/SwapTotal/{t=$2} /SwapFree/{f=$2} END{u=t-f; printf "%.0fM / %.0fM (%.1f%%)", u/1024, t/1024, (t>0?u*100/t:0)}' /proc/meminfo)"
    fi
    disk_info="$(df -h / 2>/dev/null | awk 'NR==2{printf "%s / %s (%s)", $3, $2, $5}')"

    local tcp_cnt udp_cnt rx_tx rx tx
    tcp_cnt="$(count_tcp_connections)"
    udp_cnt="$(count_udp_connections)"
    rx_tx="$(get_net_traffic)"
    rx="${rx_tx%% *}"
    tx="${rx_tx##* }"

    local cc qdisc dns tz now_time runtime
    cc="$(read_sysctl net.ipv4.tcp_congestion_control 2>/dev/null || printf 'N/A')"
    qdisc="$(read_sysctl net.core.default_qdisc 2>/dev/null || printf 'N/A')"
    dns="$(dns_list)"
    tz="$(current_timezone)"
    now_time="$(date "+%Y-%m-%d %H:%M:%S")"
    runtime="$(awk -F. '{d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60); if(d>0)printf"%d天 ",d; if(h>0)printf"%d时 ",h; printf"%d分",m}' /proc/uptime 2>/dev/null || printf 'N/A')"

    safe_clear
    printf '%s========== 系统信息查询 ==========%s\n' "$C_CYAN" "$C_RESET"
    printf '%s主机名:         %s%s\n' "$C_CYAN" "$C_RESET" "$hostname"
    printf '%s系统版本:       %s%s\n' "$C_CYAN" "$C_RESET" "$os_info"
    printf '%s内核版本:       %s%s (%s)\n' "$C_CYAN" "$C_RESET" "$kernel_ver" "$virt_type"
    printf '%s----------------------------------%s\n' "$C_GRAY" "$C_RESET"
    printf '%sCPU架构:        %s%s\n' "$C_CYAN" "$C_RESET" "$cpu_arch"
    printf '%sCPU型号:        %s%s\n' "$C_CYAN" "$C_RESET" "$cpu_model"
    printf '%sCPU核心/频率:   %s%s 核 @ %s\n' "$C_CYAN" "$C_RESET" "$cpu_cores" "$cpu_freq"
    printf '%sCPU占用:        %s%s\n' "$C_CYAN" "$C_RESET" "$cpu_usage"
    printf '%s----------------------------------%s\n' "$C_GRAY" "$C_RESET"
    printf '%s系统负载:       %s%s\n' "$C_CYAN" "$C_RESET" "$load"
    printf '%s物理内存:       %s%s\n' "$C_CYAN" "$C_RESET" "$mem_info"
    printf '%s虚拟内存:       %s%s\n' "$C_CYAN" "$C_RESET" "$swap_info"
    printf '%s根分区占用:     %s%s\n' "$C_CYAN" "$C_RESET" "$disk_info"
    printf '%s----------------------------------%s\n' "$C_GRAY" "$C_RESET"
    printf '%sTCP | UDP连接:  %s%s | %s\n' "$C_CYAN" "$C_RESET" "$tcp_cnt" "$udp_cnt"
    printf '%s总接收 | 发送:  %s%s | %s\n' "$C_CYAN" "$C_RESET" "$rx" "$tx"
    printf '%s拥塞算法:       %s%s (%s)\n' "$C_CYAN" "$C_RESET" "$cc" "$qdisc"
    printf '%s----------------------------------%s\n' "$C_GRAY" "$C_RESET"
    if [ -n "${IP_ISP:-}" ]; then
        printf '%s运营商:         %s%s\n' "$C_CYAN" "$C_RESET" "$IP_ISP"
    fi
    if [ -n "${PUB_IPV4:-}" ]; then
        printf '%sIPv4地址:       %s%s\n' "$C_CYAN" "$C_RESET" "$PUB_IPV4"
    fi
    if [ -n "${PUB_IPV6:-}" ]; then
        printf '%sIPv6地址:       %s%s\n' "$C_CYAN" "$C_RESET" "$PUB_IPV6"
    fi
    if [ -n "${IP_COUNTRY:-}" ]; then
        printf '%s地理位置:       %s%s %s\n' "$C_CYAN" "$C_RESET" "$IP_COUNTRY" "${IP_CITY:-}"
    fi
    printf '%sDNS地址:        %s%s\n' "$C_CYAN" "$C_RESET" "${dns:-无}"
    printf '%s系统时间:       %s%s %s\n' "$C_CYAN" "$C_RESET" "$tz" "$now_time"
    printf '%s运行时长:       %s%s\n' "$C_CYAN" "$C_RESET" "$runtime"
    printf '%s==================================%s\n' "$C_CYAN" "$C_RESET"
}
