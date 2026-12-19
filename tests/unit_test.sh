#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "${ROOT}/vps.sh"

fail=0
assert_true() {
    local msg="$1"
    shift
    if "$@"; then
        printf 'OK  %s\n' "$msg"
    else
        printf 'FAIL %s\n' "$msg"
        fail=1
    fi
}

assert_false() {
    local msg="$1"
    shift
    if "$@"; then
        printf 'FAIL %s\n' "$msg"
        fail=1
    else
        printf 'OK  %s\n' "$msg"
    fi
}

assert_eq() {
    local msg="$1" got="$2" want="$3"
    if [ "$got" = "$want" ]; then
        printf 'OK  %s\n' "$msg"
    else
        printf 'FAIL %s (got=%s want=%s)\n' "$msg" "$got" "$want"
        fail=1
    fi
}

assert_true "port 22" valid_port 22
assert_true "port 65535" valid_port 65535
assert_false "port 0" valid_port 0
assert_false "port 65536" valid_port 65536
assert_false "port abc" valid_port abc

assert_true "pkg nginx" valid_pkg_name nginx
assert_true "pkg mtr-tiny" valid_pkg_name mtr-tiny
assert_false "pkg with space" valid_pkg_name "nginx curl"
assert_false "pkg glob" valid_pkg_name "nginx*"
assert_false "pkg inject" valid_pkg_name 'curl;id'

assert_true "shortcut vt" valid_shortcut vt
assert_false "shortcut path" valid_shortcut '../vt'

assert_true "hostname example.com" valid_hostname example.com
assert_false "hostname bad" valid_hostname 'bad_host'
assert_false "hostname inject" valid_hostname 'a;reboot'

assert_true "github user" valid_github_user octocat
assert_false "github user slash" valid_github_user 'octo/cat'

assert_true "https url" valid_https_url "https://example.com/a.sh"
assert_false "http url" valid_https_url "http://example.com/a.sh"
assert_false "file url" valid_https_url "file:///etc/passwd"

assert_true "ipv4" valid_ipv4 1.1.1.1
assert_false "ipv4 overflow" valid_ipv4 1.1.1.256
assert_true "cidr v4" valid_cidr 10.0.0.0/8
assert_false "cidr bad prefix" valid_cidr 10.0.0.0/99
assert_true "ipv6 loop" valid_ipv6 ::1

assert_true "ssh ed25519" valid_ssh_pubkey "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyMaterialForUnitTestOnly user@host"
assert_false "ssh junk" valid_ssh_pubkey "not-a-key"

assert_true "docker name" valid_docker_name web_1
assert_false "docker name meta" valid_docker_name 'web;rm'

assert_true "image ref" valid_image_ref "ghcr.io/org/app:1.2.3"
assert_false "image inject" valid_image_ref 'nginx;id'

assert_true "swap 1024" valid_swap_mb 1024
assert_false "swap 32" valid_swap_mb 32

assert_true "cron 5 fields" valid_cron_expr "0 3 * * *"
assert_false "cron inject" valid_cron_expr "0 3 * * * ; reboot"
assert_false "cron short" valid_cron_expr "0 3 *"

assert_true "shell meta detect" contains_shell_meta 'docker run -d nginx; reboot'
assert_false "shell meta clean" contains_shell_meta 'docker run -d nginx'

pm="$(detect_pm)"
assert_true "detect_pm known" test "$pm" != ""

mapped="$(pkg_name_for mtr apt)"
assert_eq "apt mtr maps to mtr-tiny" "$mapped" "mtr-tiny"
mapped="$(pkg_name_for curl apt)"
assert_eq "curl stays curl" "$mapped" "curl"

names=()
split_words "nginx  curl	git" names
assert_eq "split_words count" "${#names[@]}" "3"
assert_eq "split_words first" "${names[0]}" "nginx"

# docker run parser rejects shell metacharacters without executing
if docker_run_custom 'docker run -d nginx; id' >/dev/null 2>&1; then
    printf 'FAIL docker_run_custom should reject metacharacters\n'
    fail=1
else
    printf 'OK  docker_run_custom rejects metacharacters\n'
fi

if docker_run_custom 'echo hi' >/dev/null 2>&1; then
    printf 'FAIL docker_run_custom should require docker run prefix\n'
    fail=1
else
    printf 'OK  docker_run_custom requires docker run prefix\n'
fi

# non-interactive confirm without --yes must refuse
VPS_NONINTERACTIVE=1
VPS_ASSUME_YES=0
if confirm_action "should refuse"; then
    printf 'FAIL confirm_action should refuse in noninteractive mode\n'
    fail=1
else
    printf 'OK  confirm_action refuses in noninteractive mode\n'
fi

VPS_ASSUME_YES=1
if confirm_action "should accept with --yes"; then
    printf 'OK  confirm_action accepts --yes\n'
else
    printf 'FAIL confirm_action should accept --yes\n'
    fail=1
fi
VPS_ASSUME_YES=0

# /proc/sys reads must work even when sbin is absent from PATH
proc_cc="$(tr -d '\n' </proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || true)"
proc_qd="$(tr -d '\n' </proc/sys/net/core/default_qdisc 2>/dev/null || true)"
proc_avail="$(tr -d '\n' </proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null || true)"
got_cc="$(read_sysctl net.ipv4.tcp_congestion_control || true)"
got_qd="$(read_sysctl net.core.default_qdisc || true)"
got_avail="$(read_sysctl net.ipv4.tcp_available_congestion_control || true)"
assert_eq "read_sysctl congestion control" "$got_cc" "$proc_cc"
assert_eq "read_sysctl default qdisc" "$got_qd" "$proc_qd"
assert_eq "read_sysctl available congestion" "$got_avail" "$proc_avail"

nonsbin_cc="$(PATH="/usr/bin:/bin" read_sysctl net.ipv4.tcp_congestion_control || true)"
nonsbin_qd="$(PATH="/usr/bin:/bin" read_sysctl net.core.default_qdisc || true)"
assert_eq "non-sbin PATH congestion control" "$nonsbin_cc" "$proc_cc"
assert_eq "non-sbin PATH default qdisc" "$nonsbin_qd" "$proc_qd"
assert_true "non-sbin PATH congestion is not N/A" test "$nonsbin_cc" != "N/A"
assert_true "non-sbin PATH qdisc is not empty" test -n "$nonsbin_qd"

# Write actions must ask for confirmation and honor --yes, without mutating the host.
require_root() { return 0; }
pkg_update_system() { printf 'UPDATED\n'; }

VPS_NONINTERACTIVE=1
VPS_ASSUME_YES=0
update_out="$(sys_update 2>&1 || true)"
if printf '%s\n' "$update_out" | grep -q 'UPDATED'; then
    printf 'FAIL sys_update should not run without confirmation\n'
    fail=1
else
    printf 'OK  sys_update waits for confirmation\n'
fi

clean_out="$(sys_clean 2>&1 || true)"
if printf '%s\n' "$clean_out" | grep -q '正在执行系统垃圾清理'; then
    printf 'FAIL sys_clean should not run without confirmation\n'
    fail=1
else
    printf 'OK  sys_clean waits for confirmation\n'
fi

VPS_ASSUME_YES=1
update_yes="$(sys_update 2>/dev/null || true)"
if printf '%s\n' "$update_yes" | grep -q 'UPDATED'; then
    printf 'OK  sys_update proceeds with --yes\n'
else
    printf 'FAIL sys_update should proceed with --yes\n'
    fail=1
fi
VPS_ASSUME_YES=0

pkg_install() { printf 'INSTALLED %s\n' "$*"; return 0; }
VPS_NO_CLEAR=1
VPS_NO_COLOR=1
tools_no="$(printf '21\n22\n\n' | basic_tools 2>&1 || true)"
if printf '%s\n' "$tools_no" | grep -q 'INSTALLED'; then
    printf 'FAIL bulk tool install should wait for confirmation\n'
    fail=1
else
    printf 'OK  bulk tool install waits for confirmation\n'
fi

tools_yes="$(printf '21\n\n' | VPS_ASSUME_YES=1 basic_tools 2>&1 || true)"
if printf '%s\n' "$tools_yes" | grep -q 'INSTALLED'; then
    printf 'OK  bulk tool install proceeds with --yes\n'
else
    printf 'FAIL bulk tool install should proceed with --yes\n'
    fail=1
fi

have_cmd() {
    if [ "$1" = "iptables" ]; then
        return 1
    fi
    command -v "$1" >/dev/null 2>&1
}
fw_out="$(printf '\n' | tool_firewall_menu 2>&1 || true)"
if printf '%s\n' "$fw_out" | grep -q 'INSTALLED'; then
    printf 'FAIL opening firewall menu should not install iptables\n'
    fail=1
else
    printf 'OK  opening firewall menu does not install iptables\n'
fi
if printf '%s\n' "$fw_out" | grep -q 'iptables 未安装'; then
    printf 'OK  firewall menu shows missing iptables status\n'
else
    printf 'FAIL firewall menu should show missing iptables status\n'
    fail=1
fi

if declare -F docker_status_banner >/dev/null; then
    printf 'OK  docker_status_banner is defined\n'
else
    printf 'FAIL docker_status_banner missing\n'
    fail=1
fi

if [ "$fail" -ne 0 ]; then
    printf 'UNIT TESTS FAILED\n'
    exit 1
fi
printf 'ALL UNIT TESTS PASSED!\n'
