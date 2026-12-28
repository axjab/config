#!/usr/bin/env bash
# Upgrade installed OS packages with apt-get or pacman (asks first).
set -euo pipefail

readonly PACKAGE_LOCK="${XDG_RUNTIME_DIR:-/tmp}/dotfiles-packages.lock"

TOOLS=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly TOOLS
# shellcheck source=tools/palette.sh
source "$TOOLS/palette.sh"

manager=

main() {
    select_package_manager
    confirm_upgrade
    authorize_sudo
    run_upgrade
    status ok "system packages upgraded with $manager"
    report_reboot_needed
}

select_package_manager() {
    if command -v apt-get >/dev/null 2>&1; then
        manager=apt-get
    elif command -v pacman >/dev/null 2>&1; then
        manager=pacman
    else
        status_err fail 'no supported package manager (apt-get or pacman)'
        exit 1
    fi
}

confirm_upgrade() {
    local answer
    if [[ ${DOTFILES_YES:-} == 1 ]]; then
        return
    fi
    if ! { exec 4<>/dev/tty; } 2>/dev/null; then
        status_err fail 'upgrade asks before changing packages and needs a terminal'
        status_err note "No terminal to ask on; rerun with DOTFILES_YES=1 to agree in advance."
        exit 1
    fi
    printf 'Upgrade system packages with %s? [y/N] ' "$manager" >&4
    if ! IFS= read -r -u 4 answer; then
        answer=
    fi
    exec 4>&-
    case $answer in
        y | Y | yes | YES) ;;
        *)
            status_err note 'Nothing changed.'
            exit 1
            ;;
    esac
}

authorize_sudo() {
    sudo -v
}

run_upgrade() {
    case $manager in
        apt-get) upgrade_apt ;;
        pacman) upgrade_pacman ;;
    esac
}

upgrade_apt() {
    local -a upgrade=(sudo apt-get upgrade)
    if [[ ${DOTFILES_YES:-} == 1 ]]; then
        upgrade+=(-y)
    fi
    exec 9>"$PACKAGE_LOCK"
    flock 9
    sudo apt-get update
    "${upgrade[@]}"
}

upgrade_pacman() {
    local -a upgrade=(sudo pacman -Syu)
    if [[ ${DOTFILES_YES:-} == 1 ]]; then
        upgrade+=(--noconfirm)
    fi
    exec 9>"$PACKAGE_LOCK"
    flock 9
    "${upgrade[@]}"
}

report_reboot_needed() {
    if [[ -e /run/reboot-required ]]; then
        status note 'a reboot is required'
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
