#!/usr/bin/env bash
# Create a config-only component from the template: add.sh NAME CONFIG_FILE
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly ROOT
readonly TEMPLATE=$ROOT/_templates/config-component/justfile
# shellcheck source=tools/palette.sh
source "$ROOT/tools/palette.sh"

main() {
    require_arguments "$@"
    validate_name "$1"
    validate_config_file "$2"
    require_unused_name "$1"
    create_component "$1" "$2"
    print_next_steps "$1" "$2"
}

require_arguments() {
    if [[ $# != 2 || -z $1 || -z $2 ]]; then
        echo 'usage: just add <name> <config-file>  (example: just add foot foot.ini)' >&2
        exit 1
    fi
}

validate_name() {
    if [[ ! $1 =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
        status_err fail "invalid name '$1': use lowercase letters, digits, - and _"
        exit 1
    fi
}

validate_config_file() {
    if [[ ! $1 =~ ^[A-Za-z0-9._-]+$ || $1 == . || $1 == .. || $1 == justfile ]]; then
        status_err fail "invalid config file '$1': give a plain file name other than justfile"
        exit 1
    fi
}

require_unused_name() {
    if [[ -e $ROOT/$1 || -L $ROOT/$1 ]]; then
        status_err fail "'$1' already exists; nothing was changed"
        exit 1
    fi
}

create_component() {
    local name=$1 config_file=$2 content
    # The template's own instructions end at its first blank comment line.
    content=$(sed -e '1,/^#$/d' -e "s/COMPONENT/$name/g" -e "s/CONFIG_FILE/$config_file/g" "$TEMPLATE")
    mkdir -- "$ROOT/$name"
    printf '%s\n' "$content" >"$ROOT/$name/justfile"
    status changed "created $name/justfile"
}

print_next_steps() {
    local name=$1 config_file=$2
    cat <<STEPS
Next steps:
  1. Put your config, without secrets, in $name/$config_file
  2. Review $name/justfile: it links to ~/.config/$name/$config_file
  3. just install $name && just doctor $name
Nothing was committed.
STEPS
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
