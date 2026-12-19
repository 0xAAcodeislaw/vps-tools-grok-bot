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

if [ "$fail" -ne 0 ]; then
    printf 'UNIT TESTS FAILED\n'
    exit 1
fi
printf 'ALL UNIT TESTS PASSED!\n'
