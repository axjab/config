#!/usr/bin/env bash
# Uninstall a component, archive it as zzz/NAME.tar, and delete its directory.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly ROOT
readonly STATE=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles
# shellcheck source=tools/palette.sh
source "$ROOT/tools/palette.sh"

work=

main() {
    require_name "$@"
    require_component "$1"
    require_unused_archive "$1"
    require_no_ignored_files "$1"
    show_uncommitted_files "$1"
    confirm_removal "$1"
    uninstall_component "$1"
    prepare_work_directory
    create_archive "$1"
    validate_archive "$1"
    delete_component "$1"
    print_next_steps "$1"
}

require_name() {
    if [[ $# != 1 || -z $1 ]]; then
        echo 'usage: just rm <name>' >&2
        exit 1
    fi
}

require_component() {
    # A plain name keeps the deletion inside the repository root.
    if [[ ! $1 =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ || -L $ROOT/$1 || ! -f $ROOT/$1/justfile ]]; then
        status_err fail "'$1' is not a component (a directory here with a justfile)"
        exit 1
    fi
}

require_unused_archive() {
    if [[ -e $ROOT/zzz/$1.tar || -L $ROOT/zzz/$1.tar ]]; then
        status_err fail "zzz/$1.tar already exists; move it aside first"
        exit 1
    fi
}

# The archive gets committed, and a tar hides what is in it: never let it carry
# files that git was told to keep out.
require_no_ignored_files() {
    local ignored
    ignored=$(git -C "$ROOT" status --porcelain --ignored --untracked-files=all -- "$1" | sed -n '/^!!/p')
    if [[ -n $ignored ]]; then
        printf '%s\n' "$ignored" >&2
        status_err fail "$1 has ignored files, which may be private; move them out first"
        exit 1
    fi
}

show_uncommitted_files() {
    local changes
    changes=$(git -C "$ROOT" status --porcelain --untracked-files=all -- "$1")
    if [[ -n $changes ]]; then
        printf '%s\n' "$changes"
        status note "$1 has uncommitted changes; the archive will include its files as they are now"
    fi
}

confirm_removal() {
    local answer
    if ! { exec 4<>/dev/tty; } 2>/dev/null; then
        status_err fail 'rm asks for confirmation and needs a terminal'
        exit 1
    fi
    read -r -u 4 -p "Uninstall $1, archive it as zzz/$1.tar and delete $1/? [y/N] " answer
    exec 4>&-
    if [[ $answer != [yY] ]]; then
        status_err note 'Nothing changed.'
        exit 1
    fi
}

uninstall_component() {
    local recipes
    recipes=$(just --justfile "$ROOT/$1/justfile" --summary)
    if [[ " $recipes " != *' uninstall '* ]]; then
        status note "$1 has no uninstall recipe"
        return
    fi
    if ! just --justfile "$ROOT/$1/justfile" uninstall; then
        status_err fail "uninstall failed; $1/ was not archived or deleted"
        exit 1
    fi
}

prepare_work_directory() {
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
}

create_archive() {
    # Leave the local user name out of the archive.
    tar --owner=i:0 --group=i:0 -C "$ROOT" -cf "$work/archive.tar" -- "$1"
}

validate_archive() {
    mkdir -- "$work/extracted"
    tar -C "$work/extracted" -xf "$work/archive.tar"
    if ! diff -r --no-dereference -- "$ROOT/$1" "$work/extracted/$1"; then
        status_err fail "the archive does not match $1/; nothing was deleted"
        exit 1
    fi
}

delete_component() {
    mkdir -p -- "$ROOT/zzz"
    cp --no-clobber -- "$work/archive.tar" "$ROOT/zzz/$1.tar"
    # Never delete the directory unless the archive really is in place.
    cmp -- "$work/archive.tar" "$ROOT/zzz/$1.tar"
    rm -r -- "${ROOT:?}/$1"
    # A component added again under this name must pull again.
    rm -f -- "$STATE/$1/pulled"
    status changed "archived zzz/$1.tar"
    status changed "deleted $1/"
}

print_next_steps() {
    local paths="zzz/$1.tar"
    # git add fails on a deleted directory it never tracked.
    if [[ -n $(git -C "$ROOT" ls-files -- "$1") ]]; then
        paths="$1 $paths"
    fi
    cat <<STEPS
Nothing was committed. Next steps:
  1. Update docs and tests that mention $1
  2. git add -A -- $paths && git commit
To restore it: tar -xf zzz/$1.tar && rm zzz/$1.tar
STEPS
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
