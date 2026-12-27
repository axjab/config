#!/usr/bin/env bash
# Edit one of a component's files, then check it. Used by components that
# manage several: edit-files.sh DIR REQUESTED_FILE FORMAT:FILE...
# FORMAT is shell, toml, yaml, niri, ghostty or none; FILE is relative to DIR.
set -euo pipefail

TOOLS=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly TOOLS
# shellcheck source=tools/palette.sh
source "$TOOLS/palette.sh"

base=
files=()
declare -A format_of=()

main() {
    local requested=$2 chosen
    base=$1
    load_files "${@:3}"
    if [[ -z $requested ]] && ! has_terminal; then
        list_files
        echo 'Name one to edit it: just edit <dir> <file>'
        return
    fi
    if [[ -n $requested ]]; then
        chosen=$requested
    else
        list_files
        chosen=$(ask_for_file)
    fi
    require_listed_file "$chosen"
    open_editor "$base/$chosen"
    validate_file "$chosen"
}

load_files() {
    local spec file
    for spec in "$@"; do
        file=${spec#*:}
        # An unmatched glob or an absent optional file is not offered.
        if [[ -f $base/$file ]]; then
            files+=("$file")
            format_of[$file]=${spec%%:*}
        fi
    done
}

has_terminal() {
    { : </dev/tty; } 2>/dev/null
}

list_files() {
    local file number=0
    for file in "${files[@]}"; do
        number=$((number + 1))
        printf '  %d) %s\n' "$number" "$file"
    done
}

# Print the chosen name. The prompt goes to the terminal, not to stdout.
ask_for_file() {
    local answer
    if ! read -r -p 'File to edit, by number or name (empty cancels): ' answer </dev/tty 2>/dev/tty; then
        answer=
    fi
    if [[ $answer =~ ^[1-9][0-9]{0,3}$ ]] && ((answer <= ${#files[@]})); then
        answer=${files[answer - 1]}
    fi
    printf '%s\n' "$answer"
}

require_listed_file() {
    if [[ -z $1 ]]; then
        status_err note 'Nothing changed.'
        exit 1
    fi
    if [[ -z ${format_of[$1]:-} ]]; then
        status_err fail "'$1' is not one of: ${files[*]}"
        exit 1
    fi
}

open_editor() {
    local -a editor
    read -r -a editor <<<"${VISUAL:-${EDITOR:-vi}}"
    "${editor[@]}" "$1"
}

validate_file() {
    local path=$base/$1
    case ${format_of[$1]} in
        shell) check_with "$path" 'shell syntax' bash bash -n -- "$path" ;;
        toml) validate_toml "$path" ;;
        yaml) validate_yaml "$path" ;;
        # The main file includes the others, so it is what niri checks.
        niri) check_with "$path" 'niri config' niri niri validate -c "$base/config.kdl" ;;
        ghostty) check_with "$path" 'ghostty config' ghostty ghostty +validate-config "--config-file=$path" ;;
        *) status note "no format validation is configured for $path" ;;
    esac
}

validate_toml() {
    if ! python3 -c 'import tomllib' 2>/dev/null; then
        status note 'python3 tomllib unavailable; skipped TOML validation'
        return
    fi
    check_with "$1" 'TOML syntax' python3 \
        python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$1"
}

validate_yaml() {
    if ! python3 -c 'import yaml' 2>/dev/null; then
        status note 'python3 yaml unavailable; skipped YAML validation'
        return
    fi
    check_with "$1" 'YAML syntax' python3 \
        python3 -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1]))' "$1"
}

# check_with PATH LABEL TOOL COMMAND...
check_with() {
    local path=$1 label=$2 tool=$3 output
    shift 3
    if ! command -v "$tool" >/dev/null; then
        status note "$tool unavailable; skipped validation"
        return
    fi
    if ! output=$("$@" 2>&1); then
        tail -n 5 <<<"$output" >&2
        status_err fail "$label error in $path (file left as edited)"
        exit 1
    fi
    status ok "$path has valid $label"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
