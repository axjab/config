#!/usr/bin/env bash
# Placeholder for commands that are planned but not built: planned.sh COMMAND
set -euo pipefail

main() {
    local summary
    summary=$(describe_command "${1:-}")
    echo "just $1 is planned, not built: $summary" >&2
    echo "Nothing was changed. See docs/planned.md." >&2
    exit 1
}

describe_command() {
    case $1 in
        kindle) echo 'enroll and bootstrap this host' ;;
        server) echo 'provision a server' ;;
        purge) echo 'remove what uninstall keeps, such as downloaded data' ;;
        upgrade) echo 'upgrade system packages' ;;
        cli) echo 'a standalone command that works without this checkout' ;;
        *)
            echo "planned.sh: unknown command '$1'" >&2
            exit 2
            ;;
    esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
