#!/usr/bin/env bash
# Link configuration sources to targets; accept identical existing content and
# confirm before replacing different content.
set -euo pipefail

main() {
    case ${1:-} in
    --needs-confirmation)
        shift
        validate_arguments "$@"
        classify_pairs "$@"
        if needs_confirmation; then
            exit 1
        fi
        exit 0
        ;;
    --check)
        shift
        validate_arguments "$@"
        classify_pairs "$@"
        if [[ ${DOTFILES_LINKS_CONFIRMED:-} != 1 ]]; then
            confirm_different_targets
        fi
        exit 0
        ;;
    esac
    validate_arguments "$@"
    classify_pairs "$@"
    if [[ ${DOTFILES_LINKS_CONFIRMED:-} != 1 ]]; then
        confirm_different_targets
    fi
    apply_changes
}

validate_arguments() {
    if (( $# == 0 )); then
        echo 'usage: install-links.sh SOURCE:TARGET...' >&2
        exit 2
    fi
}

classify_pairs() {
    actions=()
    sources=()
    targets=()
    for pair in "$@"; do
        local source=${pair%%:*} target=${pair#*:}
        local action
        if [[ -L $target ]] && [[ $(readlink -- "$target") == "$source" ]]; then
            action='keep'
        elif [[ -e $target || -L $target ]]; then
            if same_content "$source" "$target"; then
                action='relink'
            else
                action='replace'
            fi
        else
            action='link'
        fi
        sources+=("$source")
        targets+=("$target")
        actions+=("$action")
    done
}

same_content() {
    local source=$1 target=$2
    if [[ -d $source ]]; then
        if [[ -d $target ]]; then
            diff -qr -- "$source" "$target" >/dev/null 2>&1
        else
            return 1
        fi
    elif [[ -f $target ]]; then
        cmp -s -- "$source" "$target"
    else
        return 1
    fi
}

needs_confirmation() {
    if [[ ${DOTFILES_YES:-} == 1 ]]; then
        return 1
    fi
    local action
    for action in "${actions[@]}"; do
        if [[ $action == replace ]]; then
            return 0
        fi
    done
    return 1
}

confirm_different_targets() {
    for i in "${!actions[@]}"; do
        if [[ ${actions[i]} != replace ]]; then
            continue
        fi
        if ! confirm_replace "${targets[i]}" "${sources[i]}"; then
            echo "refusing to replace existing ${targets[i]} (content differs)" >&2
            exit 1
        fi
    done
}

confirm_replace() {
    local target=$1 source=$2 answer
    if [[ ${DOTFILES_YES:-} == 1 ]]; then
        return 0
    fi
    if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
        return 1
    fi
    printf 'replace %s (different content) with link to %s? [y/N] ' "$target" "$source" >/dev/tty
    if ! IFS= read -r answer </dev/tty; then
        return 1
    fi
    case $answer in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

apply_changes() {
    for i in "${!actions[@]}"; do
        local source=${sources[i]} target=${targets[i]}
        case ${actions[i]} in
            keep)
                ;;
            relink)
                remove_path "$target"
                create_link "$source" "$target"
                echo "relinked: $target -> $source"
                ;;
            replace)
                backup_target "$target"
                create_link "$source" "$target"
                echo "changed: $target -> $source"
                ;;
            link)
                create_link "$source" "$target"
                echo "changed: $target -> $source"
                ;;
        esac
    done
}

remove_path() {
    local target=$1
    if [[ -L $target || -f $target ]]; then
        rm -- "$target"
    elif [[ -d $target ]]; then
        rm -rf -- "$target"
    fi
}

backup_target() {
    local target=$1 backup suffix=1
    backup="$target.$(date +%Y%m%d-%H%M%S).bak"
    while [[ -e $backup || -L $backup ]]; do
        backup="$target.$(date +%Y%m%d-%H%M%S).bak.$suffix"
        suffix=$((suffix + 1))
    done
    mv -- "$target" "$backup"
    echo "changed: backup $backup"
}

create_link() {
    local source=$1 target=$2
    mkdir -p -- "$(dirname -- "$target")"
    ln -s -- "$source" "$target"
    if [[ ! -L $target ]]; then
        echo "failed to create $target" >&2
        exit 1
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
