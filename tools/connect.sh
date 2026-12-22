#!/usr/bin/env bash
# Check that the internet and the project's hosts are reachable (read-only).
set -euo pipefail

readonly INTERNET_URL=https://www.debian.org/
readonly PROJECT_URL=https://alj.cx/
readonly -a SSH_HOSTS=(firelink majula)
readonly TIMEOUT=5
# The system resolver retries after 5s, so allow for one lost DNS packet.
readonly DNS_TIMEOUT=12

results=

main() {
    prepare_results_directory
    run_checks
    print_results
    if any_check_failed; then
        print_next_step
        exit 1
    fi
    echo 'everything is reachable'
}

prepare_results_directory() {
    results=$(mktemp -d)
    trap 'rm -rf -- "$results"' EXIT
}

# Each check waits on the network, so they run together. The numbers keep the
# report in a fixed order.
run_checks() {
    local host number=3
    check_url internet "$INTERNET_URL" >"$results/1" &
    check_url alj.cx "$PROJECT_URL" >"$results/2" &
    for host in "${SSH_HOSTS[@]}"; do
        check_ssh_host "$host" >"$results/$number" &
        number=$((number + 1))
    done
    wait
}

# Any HTTP answer proves the server is reachable, whatever its status code.
check_url() {
    local label=$1 url=$2 host address code
    host=${url#https://}
    host=${host%%/*}
    address=$(resolve_name "$host")
    if [[ -z $address ]]; then
        echo "FAIL: $label: cannot resolve $host (DNS)"
        return
    fi
    if code=$(curl -q -sS -o /dev/null --connect-timeout "$TIMEOUT" \
        --max-time "$((TIMEOUT * 2))" -w '%{http_code}' "$url" 2>"$results/$label.err"); then
        echo "ok:   $label: $url answered (HTTP $code)"
    else
        echo "FAIL: $label: $host is $address, but $url failed: $(head -n 1 "$results/$label.err")"
    fi
}

# Print the first address of a name, or nothing.
resolve_name() {
    local answer
    if answer=$(timeout "$DNS_TIMEOUT" getent ahosts "$1"); then
        awk '{ print $1; exit }' <<<"$answer"
    fi
}

check_ssh_host() {
    local host=$1 address
    address=$(resolve_name "$host")
    if [[ -z $address ]]; then
        echo "FAIL: $host: name does not resolve; is Tailscale connected?"
    elif can_open_port "$address" 22; then
        echo "ok:   $host: SSH port open at $address"
    else
        echo "FAIL: $host: is $address, but SSH port 22 does not answer"
    fi
}

can_open_port() {
    # The inner shell expands its own arguments.
    # shellcheck disable=SC2016
    timeout "$TIMEOUT" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2>/dev/null
}

print_results() {
    cat -- "$results"/[0-9]*
}

any_check_failed() {
    grep -q '^FAIL:' "$results"/[0-9]*
}

print_next_step() {
    if command -v hostdr >/dev/null; then
        echo "Run 'hostdr' to diagnose this host."
    else
        echo "Install hostdr to diagnose this host: just pull hostdr && just install hostdr"
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
