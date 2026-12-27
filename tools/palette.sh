# Shared result vocabulary and palette for the root's shell tools.
# Vocabulary: ok, warn, fail, skip, note, changed.
# Colours match tools/run/styles.go in ANSI-256: mint 36 for ok, amber 215 for
# warn, red 203 for fail, gray 243 for skip/note, and pink 204 for changed.
# Sourced by root tools and the root justfile; component justfiles stay
# independent and never source this file.

_palette_mint=
_palette_amber=
_palette_red=
_palette_gray=
_palette_pink=
_palette_purple=
if [[ -t 1 && -z ${NO_COLOR:-} && ${CLICOLOR:-1} != 0 ]]; then
    _palette_mint=$'\033[38;5;36m'
    _palette_amber=$'\033[38;5;215m'
    _palette_red=$'\033[38;5;203m'
    _palette_gray=$'\033[38;5;243m'
    _palette_pink=$'\033[38;5;204m'
    _palette_purple=$'\033[38;5;99m'
fi

paint() { # paint KIND TEXT...
    local kind=$1 color=
    shift
    case $kind in
        ok | mint) color=$_palette_mint ;;
        warn | amber) color=$_palette_amber ;;
        fail | red) color=$_palette_red ;;
        skip | note | gray) color=$_palette_gray ;;
        changed | pink | accent) color=$_palette_pink ;;
        purple) color=$_palette_purple ;;
    esac
    if [[ -n $color ]]; then
        printf '%s%s\033[0m' "$color" "$*"
    else
        printf '%s' "$*"
    fi
}

status() { # status KIND MESSAGE...
    local kind=$1
    shift
    printf '%s %s\n' "$(paint "$kind" "$kind:")" "$*"
}

status_err() { # status_err KIND MESSAGE...
    local kind=$1
    shift
    printf '%s %s\n' "$(paint "$kind" "$kind:")" "$*" >&2
}
