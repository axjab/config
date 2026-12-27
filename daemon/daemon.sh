#!/usr/bin/env bash
# Manage the systemd user timer that runs `just sync`.
set -euo pipefail

SOURCE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly SOURCE
readonly TARGET=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
readonly NAME=dotfiles-sync
readonly -a UNITS=("$NAME.service" "$NAME.timer")
readonly MARKER='# Managed by the daemon component'

main() {
    if ! command -v systemctl >/dev/null; then
        echo 'skipped: the daemon needs systemd, which is not available'
        return
    fi
    case ${1:-} in
        install) install_units ;;
        uninstall) uninstall_units ;;
        start) start_timer ;;
        stop) stop_timer ;;
        status) print_status ;;
        health) diagnose ;;
        *)
            echo 'usage: daemon.sh install|uninstall|start|stop|status|health' >&2
            exit 2
            ;;
    esac
}

install_units() {
    local unit
    for unit in "${UNITS[@]}"; do
        require_own_unit "$unit"
    done
    mkdir -p -- "$TARGET"
    for unit in "${UNITS[@]}"; do
        if is_current "$unit"; then
            echo "ok: $TARGET/$unit is up to date"
        else
            render_unit "$unit" >"$TARGET/$unit"
            echo "changed: wrote $TARGET/$unit"
        fi
    done
    reload_units
    if ! is_running; then
        echo "note: the timer is not running; 'just daemon start' starts it"
    fi
}

require_own_unit() {
    if [[ -e $TARGET/$1 || -L $TARGET/$1 ]] && ! is_own_unit "$1"; then
        echo "refusing to replace existing $TARGET/$1 (move it aside first)" >&2
        exit 1
    fi
}

is_own_unit() {
    [[ -f $TARGET/$1 && ! -L $TARGET/$1 ]] && grep -qF -- "$MARKER" "$TARGET/$1"
}

is_current() {
    [[ -f $TARGET/$1 ]] && render_unit "$1" | cmp -s -- - "$TARGET/$1"
}

# Units need absolute paths, and % is special in them.
render_unit() {
    local text root=${SOURCE%/*}
    text=$(<"$SOURCE/$1")
    root=${root//%/%%}
    printf '%s\n' "${text//@ROOT@/"$root"}"
}

reload_units() {
    if ! systemctl --user daemon-reload; then
        echo 'warn: cannot reach your systemd user session; the units load at the next login'
    fi
}

is_running() {
    systemctl --user is-active --quiet "$NAME.timer" 2>/dev/null
}

uninstall_units() {
    local unit
    if is_running; then
        stop_timer
    fi
    for unit in "${UNITS[@]}"; do
        if is_own_unit "$unit"; then
            rm -- "$TARGET/$unit"
            echo "changed: removed $TARGET/$unit"
        elif [[ -e $TARGET/$unit || -L $TARGET/$unit ]]; then
            echo "skip: $TARGET/$unit is not managed here"
        fi
    done
    reload_units
}

start_timer() {
    if ! is_own_unit "$NAME.timer" || ! is_own_unit "$NAME.service"; then
        echo "the daemon is not installed; run 'just install daemon' first" >&2
        exit 1
    fi
    systemctl --user enable --now "$NAME.timer"
    echo "changed: started 'just sync' runs every hour, and publishes your commits"
}

stop_timer() {
    systemctl --user disable --now "$NAME.timer"
    echo 'changed: stopped the hourly sync is off'
}

print_status() {
    if is_own_unit "$NAME.timer" && is_own_unit "$NAME.service"; then
        echo 'installed: yes'
    else
        echo 'installed: no'
    fi
    if is_running; then
        echo 'running:   yes'
    else
        echo 'running:   no'
    fi
    echo "last run:  $(describe_last_run)"
}

describe_last_run() {
    local finished result
    finished=$(read_property ExecMainExitTimestamp)
    result=$(read_property Result)
    if [[ -z $finished ]]; then
        echo 'none since login'
    else
        echo "$result ($finished)"
    fi
}

read_property() {
    systemctl --user show "$NAME.service" --property="$1" --value 2>/dev/null || true
}

diagnose() {
    local unit result problems=0
    for unit in "${UNITS[@]}"; do
        if is_current "$unit"; then
            if [[ -n ${DOTFILES_HEALTH_VERBOSE:-} ]]; then
                echo "ok:   $TARGET/$unit is up to date"
            fi
        else
            echo "fail: $TARGET/$unit is missing or outdated; run 'just install daemon'"
            problems=$((problems + 1))
        fi
    done
    if [[ -n ${DOTFILES_HEALTH_VERBOSE:-} ]]; then
        if is_running; then
            echo 'ok:   the hourly sync is running'
        else
            echo "ok:   the hourly sync is off ('just daemon start' starts it)"
        fi
    fi
    result=$(read_property Result)
    if [[ -n $result && $result != success ]]; then
        echo "fail: the last sync failed ($result); see 'journalctl --user -u $NAME'"
        problems=$((problems + 1))
    fi
    if ((problems > 0)); then
        echo "$problems problem(s) found"
        exit 1
    fi
    echo 'no problems found'
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
