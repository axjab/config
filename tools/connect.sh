#!/usr/bin/env bash
# Check that the internet and the project's hosts are reachable (read-only).
set -euo pipefail

readonly INTERNET_URL=https://www.debian.org/
readonly PROJECT_URL=https://alj.cx/
readonly -a SSH_HOSTS=(firelink majula)
readonly TIMEOUT=5
# The system resolver retries after 5s, so allow for one lost DNS packet.
readonly DNS_TIMEOUT=12
readonly SPINNER_LABEL='checking connectivity'
readonly SPINNER_DELAY=0.08
readonly -a SPINNER_FRAMES=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')

TOOLS=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly TOOLS
# shellcheck source=tools/palette.sh
source "$TOOLS/palette.sh"

results=
spinner_active=

main() {
    prepare_results_directory
    run_checks
    print_results
    if any_check_failed; then
        print_next_step
        exit 1
    fi
    status ok 'everything is reachable'
}

prepare_results_directory() {
    results=$(mktemp -d)
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
}

cleanup() {
    if [[ -n $spinner_active ]]; then
        stop_spinner
    fi
    rm -rf -- "$results"
}

# Each check waits on the network, so they run together. The numbers keep the
# report in a fixed order.
run_checks() {
    local host number=3
    local -a pids=()
    run_check 1 check_url internet "$INTERNET_URL" >"$results/1" &
    pids+=("$!")
    run_check 2 check_url alj.cx "$PROJECT_URL" >"$results/2" &
    pids+=("$!")
    for host in "${SSH_HOSTS[@]}"; do
        run_check "$number" check_ssh_host "$host" >"$results/$number" &
        pids+=("$!")
        number=$((number + 1))
    done
    if spinner_enabled; then
        wait_with_spinner "${pids[@]}"
    else
        wait "${pids[@]}"
    fi
}

wait_with_spinner() {
    local -a pids=("$@")
    local frame=0 count total=${#pids[@]}
    start_spinner
    while :; do
        count=$(count_done)
        draw_spinner "${SPINNER_FRAMES[frame]}" "$count" "$total"
        if (( count == total )); then
            break
        fi
        sleep "$SPINNER_DELAY"
        frame=$(( (frame + 1) % ${#SPINNER_FRAMES[@]} ))
    done
    wait "${pids[@]}"
    stop_spinner
}

spinner_enabled() {
    [[ -t 1 && ${TERM:-} != dumb ]]
}

start_spinner() {
    spinner_active=1
    printf '\033[?25l'
}

draw_spinner() {
    local frame=$1 done=$2 total=$3
    printf '\r\033[K%s %s (%s/%s)' "$(paint purple "$frame")" "$SPINNER_LABEL" "$done" "$total"
}

count_done() {
    local path count=0
    local -a markers=("$results"/.done.*)
    for path in "${markers[@]}"; do
        if [[ -e $path ]]; then
            count=$((count + 1))
        fi
    done
    printf '%s' "$count"
}

stop_spinner() {
    printf '\r\033[K\033[?25h'
    spinner_active=
}

run_check() {
    local number=$1 status=0
    shift
    "$@" || status=$?
    : >"$results/.done.$number"
    return "$status"
}

# Any HTTP answer proves the server is reachable, whatever its status code.
check_url() {
    local label=$1 url=$2 host address code
    host=${url#https://}
    host=${host%%/*}
    address=$(resolve_name "$host")
    if [[ -z $address ]]; then
        echo "fail: $label: cannot resolve $host (DNS)"
        return
    fi
    if code=$(curl -q -sS -o /dev/null --connect-timeout "$TIMEOUT" \
        --max-time "$((TIMEOUT * 2))" -w '%{http_code}' "$url" 2>"$results/$label.err"); then
        echo "ok: $label: $url answered (HTTP $code)"
    else
        echo "fail: $label: $host is $address, but $url failed: $(head -n 1 "$results/$label.err")"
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
        echo "fail: $host: name does not resolve; is Tailscale connected?"
    elif can_open_port "$address" 22; then
        echo "ok: $host: SSH port open at $address"
    else
        echo "fail: $host: is $address, but SSH port 22 does not answer"
    fi
}

can_open_port() {
    # The inner shell expands its own arguments.
    # shellcheck disable=SC2016
    timeout "$TIMEOUT" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2>/dev/null
}

print_results() {
    local line kind
    while IFS= read -r line; do
        kind=${line%%:*}
        case $kind in
        ok | warn | fail | skip | note | changed)
            printf '%s%s\n' "$(paint "$kind" "$kind:")" "${line#"$kind:"}"
            ;;
        *)
            printf '%s\n' "$line"
            ;;
        esac
    done < <(cat -- "$results"/[0-9]*)
}

any_check_failed() {
    grep -q '^fail:' "$results"/[0-9]*
}

print_next_step() {
    if command -v hostdr >/dev/null; then
        status note "Run 'hostdr' to diagnose this host."
    else
        status note "Install hostdr to diagnose this host: just pull hostdr && just install hostdr"
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
