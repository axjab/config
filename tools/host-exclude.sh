#!/usr/bin/env bash
# List or check component exclusions for the current host.
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
file=${DOTFILES_EXCLUSIONS:-$root/exclusions}

main() {
    local command=${1:-list}
    case $command in
        host)
            print_host
            ;;
        list)
            list_excluded
            ;;
        check)
            require_component "${2:-}"
            if is_excluded "$2"; then
                return 0
            fi
            return 1
            ;;
        *)
            echo 'usage: host-exclude.sh host|list|check COMPONENT' >&2
            exit 2
            ;;
    esac
}

print_host() {
    printf '%s\n' "$(current_host)"
}

current_host() {
    if [[ -n ${DOTFILES_HOST:-} ]]; then
        printf '%s\n' "$DOTFILES_HOST"
        return
    fi
    hostname -s 2>/dev/null || hostname
}

list_excluded() {
    if [[ ${DOTFILES_INCLUDE_EXCLUDED:-} == 1 ]]; then
        return 0
    fi
    if [[ ! -r $file ]]; then
        return 0
    fi
    awk -v host="$(current_host)" '
        {
            sub(/#.*/, "")
            if (NF < 2 || $1 != host) next
            for (i = 2; i <= NF; i++) print $i
        }
    ' "$file"
}

require_component() {
    if [[ -z ${1:-} ]]; then
        echo 'host-exclude.sh check requires a component name' >&2
        exit 2
    fi
}

is_excluded() {
    local component=$1 item
    while IFS= read -r item; do
        if [[ $item == "$component" ]]; then
            return 0
        fi
    done < <(list_excluded)
    return 1
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
