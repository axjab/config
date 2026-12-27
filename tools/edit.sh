#!/usr/bin/env bash
# Run a component's edit recipe, then offer to commit what it changed:
# edit.sh DIR [FILE]
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly ROOT
# shellcheck source=tools/palette.sh
source "$ROOT/tools/palette.sh"

main() {
    local dir=${1:-} earlier
    dir=${dir%/}
    cd -- "$ROOT"
    earlier=$(list_uncommitted "$dir")
    run_editor "$dir" "${2:-}"
    if [[ -n $earlier ]]; then
        status note "$dir had uncommitted changes before this edit; not committing"
        return
    fi
    report_untracked_files "$dir"
    if git diff --quiet -- "$dir"; then
        status ok 'No changes to commit.'
        return
    fi
    show_changes "$dir"
    if confirm_commit; then
        commit_changes "$dir"
    else
        status note 'Not committed; the edit is kept.'
    fi
}

list_uncommitted() {
    # The edit recipe reports a missing or invalid name.
    if [[ -n $1 && $1 != . && -d $1 ]]; then
        git status --porcelain --untracked-files=all -- "$1"
    fi
}

# A failed check leaves the file as edited, so it must not be committed.
run_editor() {
    local code=0
    just --justfile "$ROOT/justfile" _forward edit "$1" "$2" || code=$?
    if ((code != 0)); then
        exit "$code"
    fi
}

# Editors can leave backup and swap files, so new files are never included.
report_untracked_files() {
    local files
    files=$(git ls-files --others --exclude-standard -- "$1")
    if [[ -n $files ]]; then
        status note 'new files are not included:'
        printf '%s\n' "$files"
    fi
}

show_changes() {
    git --no-pager diff -- "$1"
}

confirm_commit() {
    local answer
    if ! { exec 4<>/dev/tty; } 2>/dev/null; then
        status note 'no terminal to ask on'
        return 1
    fi
    if ! read -r -u 4 -p 'Commit this? [Y/n] ' answer; then
        answer=n
    fi
    exec 4>&-
    [[ -z $answer || $answer == [yY] ]]
}

commit_changes() {
    local -a files
    mapfile -d '' -t files < <(git diff --name-only --no-renames -z -- "$1")
    # --only leaves anything staged for other files out of this commit.
    git commit --quiet --only -m "Edit $1 configuration" -- "${files[@]}"
    status changed "committed $(git log -1 --format='%h %s'); 'just push' publishes it"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
