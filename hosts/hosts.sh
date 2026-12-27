#!/usr/bin/env bash
# Keep the service names declared in `services` present in /etc/hosts.
set -euo pipefail

SERVICES_FILE=$(dirname -- "${BASH_SOURCE[0]}")/services
readonly SERVICES_FILE
# Overridden only by the tests.
readonly HOSTS_FILE=${DOTFILES_HOSTS_FILE:-/etc/hosts}
readonly BACKUP=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/hosts/hosts.bak
readonly TAG='# env:service'

services=()
declare -A target_of=() address_of=() resolved=()
work=

main() {
    load_services
    case ${1:-} in
        check) ;;
        install) install_entries ;;
        uninstall) uninstall_entries ;;
        pending) print_pending ;;
        health) diagnose_entries ;;
        *)
            echo 'Usage: hosts.sh check|install|uninstall|pending|health' >&2
            exit 2
            ;;
    esac
}

load_services() {
    local line service target extra number=0
    local name='^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$'
    while IFS= read -r line || [[ -n $line ]]; do
        number=$((number + 1))
        read -r service target extra <<<"${line%%#*}"
        if [[ -z $service ]]; then
            continue
        fi
        if [[ -n $extra || ! $service =~ $name || ! $target =~ $name ]]; then
            echo "$SERVICES_FILE:$number: expected SERVICE TARGET" >&2
            exit 1
        fi
        # Host names are case-insensitive.
        service=${service,,}
        if [[ -n ${target_of[$service]:-} ]]; then
            echo "$SERVICES_FILE:$number: $service is declared twice" >&2
            exit 1
        fi
        services+=("$service")
        target_of[$service]=$target
    done <"$SERVICES_FILE"
}

install_entries() {
    resolve_services
    report_unresolved
    require_no_conflicts
    prepare_work_file
    render_hosts >"$work"
    replace_hosts_file
}

resolve_services() {
    local service target
    for service in "${services[@]}"; do
        target=${target_of[$service]}
        # Services share targets, and an unknown name can take seconds.
        if [[ -z ${resolved[$target]+set} ]]; then
            resolved[$target]=$(resolve_target "$target")
        fi
        address_of[$service]=${resolved[$target]}
    done
}

# Print the first IPv4 address, or nothing.
resolve_target() {
    local answer
    if answer=$(timeout 5 getent ahostsv4 "$1"); then
        awk '{ print $1; exit }' <<<"$answer"
    fi
}

report_unresolved() {
    local service
    for service in "${services[@]}"; do
        if [[ -z ${address_of[$service]} ]]; then
            echo "warn: $service: cannot resolve ${target_of[$service]}; its entry is not changed"
        fi
    done
}

require_no_conflicts() {
    local conflicts
    conflicts=$(list_conflicts)
    if [[ -n $conflicts ]]; then
        printf '%s\n' "$conflicts" >&2
        echo "Remove those names from $HOSTS_FILE, then run again." >&2
        exit 1
    fi
}

list_conflicts() {
    local service address other
    for service in "${services[@]}"; do
        address=${address_of[$service]}
        if [[ -z $address ]]; then
            continue
        fi
        while read -r other; do
            if [[ -n $other && $other != "$address" ]]; then
                echo "$service should be $address, but an unmanaged line in $HOSTS_FILE says $other"
            fi
        done <<<"$(entries_for "$service" unmanaged)"
    done
}

# Print the addresses that managed or unmanaged lines give a service.
entries_for() {
    awk -v name="$1" -v kind="$2" -v tag="$TAG" '
        {
            managed = index($0, tag) > 0
            if (managed != (kind == "managed")) next
            sub(/#.*/, "")
            for (i = 2; i <= NF; i++)
                if (tolower($i) == name) { print $1; next }
        }
    ' "$HOSTS_FILE"
}

prepare_work_file() {
    work=$(mktemp)
    trap 'rm -f -- "$work"' EXIT
}

# Print the hosts file with the managed lines brought up to date.
render_hosts() {
    local service address unmanaged
    print_unmanaged_lines
    for service in "${services[@]}"; do
        unmanaged=$(entries_for "$service" unmanaged)
        if [[ -n $unmanaged ]]; then
            continue
        fi
        address=${address_of[$service]}
        if [[ -z $address ]]; then
            address=$(entries_for "$service" managed)
            address=${address%%$'\n'*}
        fi
        if [[ -n $address ]]; then
            printf '%s\t%s\t%s\n' "$address" "$service" "$TAG"
        fi
    done
}

print_unmanaged_lines() {
    awk -v tag="$TAG" 'index($0, tag) == 0' "$HOSTS_FILE"
}

replace_hosts_file() {
    if cmp -s -- "$work" "$HOSTS_FILE"; then
        echo "ok: $HOSTS_FILE is up to date"
        return
    fi
    mkdir -p -- "$(dirname -- "$BACKUP")"
    cp -- "$HOSTS_FILE" "$BACKUP"
    diff -- "$HOSTS_FILE" "$work" | grep '^[<>]' || true
    # Write in place: containers bind-mount this file, so it cannot be renamed.
    sudo cp -- "$work" "$HOSTS_FILE"
    echo "changed: $HOSTS_FILE (previous version: $BACKUP)"
}

uninstall_entries() {
    prepare_work_file
    print_unmanaged_lines >"$work"
    replace_hosts_file
}

print_pending() {
    resolve_services
    prepare_work_file
    render_hosts >"$work"
    if ! cmp -s -- "$work" "$HOSTS_FILE"; then
        echo hosts-entries
    fi
}

diagnose_entries() {
    local service target address current problems=0
    resolve_services
    for service in "${services[@]}"; do
        target=${target_of[$service]}
        address=${address_of[$service]}
        current=$(entries_for "$service" unmanaged)
        if [[ -z $current ]]; then
            current=$(entries_for "$service" managed)
        fi
        if [[ -z $current ]]; then
            echo "fail: $service ($target) is not in $HOSTS_FILE; run 'just install hosts'"
            problems=$((problems + 1))
        elif [[ -z $address ]]; then
            echo "warn: $service is $current, but $target does not resolve, so it cannot be checked"
        elif [[ $current != "$address" ]]; then
            echo "fail: $service is ${current//$'\n'/, }, but $target is $address"
            problems=$((problems + 1))
        elif [[ -n ${DOTFILES_HEALTH_VERBOSE:-} ]]; then
            echo "ok:   $service is $current ($target)"
        fi
    done
    if ((problems > 0)); then
        echo "$problems problem(s) found"
        exit 1
    fi
    echo 'no problems found'
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
