#!/usr/bin/env bash
# Offline tests for the commit step of `just edit`, in a temporary repository.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
git config --global user.name t
git config --global user.email t@example.org
git config --global color.ui false
repo=$tmp/repo
status=0
out= code=0

has() { grep -qF -- "$1" <<<"$out"; }
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; sed 's/^/    /' <<<"$out"; status=1; fi
}
# answer TEXT ARGS...: run `just edit ARGS` on a terminal and type TEXT.
answer() {
    local text=$1; shift
    out=$( (sleep 1; printf '%s\n' "$text"; sleep 1) | (cd "$repo" && timeout 30 script -qec \
        "$(printf '%q ' "$JUST" edit "$@")" /dev/null) 2>&1 | tr -d '\r'; exit "${PIPESTATUS[1]}")
    code=$?
}
no_tty() { out=$(cd "$repo" && setsid -w "$JUST" edit "$@" 2>&1 </dev/null); code=$?; }
commits() { git -C "$repo" rev-list --count HEAD; }
last_files() { git -C "$repo" show --format= --name-only HEAD | xargs; }

mkdir -p "$repo/tools" "$repo/a" "$repo/b"
cp "$REPO/justfile" "$repo/"
cp "$REPO/tools/edit.sh" "$repo/tools/"
cp "$REPO/tools/palette.sh" "$repo/tools/"
cp "$REPO/tools/host-exclude.sh" "$repo/tools/"
# EDIT is what the fake editor does.
printf 'edit:\n    @eval "$EDIT"\n' | tee "$repo/a/justfile" >"$repo/b/justfile"
echo one >"$repo/a/config"
echo one >"$repo/b/config"
git -C "$repo" init -q
git -C "$repo" add -A
git -C "$repo" commit -qm init

export EDIT=true
no_tty a
check 'no change: nothing to commit' '[[ $code -eq 0 && $(commits) -eq 1 ]] && has "No changes to commit"'
no_tty
check 'bare edit still prints the usage' '[[ $code -eq 1 ]] && has "usage: just edit <dir>"'
no_tty nope
check 'an unknown directory is still an error' '[[ $code -eq 1 ]] && has "no directory '"'"'nope'"'"'"'

export EDIT='echo two >>config'
no_tty a
check 'no terminal: keeps the edit uncommitted' \
    '[[ $code -eq 0 && $(commits) -eq 1 && $(tail -n1 "$repo/a/config") == two ]] && has "no terminal"'
export EDIT='echo three >>config'
answer y a
check 'earlier changes: does not commit' '[[ $code -eq 0 && $(commits) -eq 1 ]] && has "had uncommitted changes before"'
git -C "$repo" checkout -q -- a

echo mine >>"$repo/b/config"
echo staged >"$repo/other"
git -C "$repo" add other
export EDIT='echo two >>config; echo swap >config~'
answer '' a/
check 'Enter commits only the edited file' '[[ $code -eq 0 && $(commits) -eq 2 && $(last_files) == a/config ]] && has "+two"'
check 'work elsewhere stays as it was' \
    '[[ $(git -C "$repo" status --porcelain -- b other) == $'"'"' M b/config\nA  other'"'"' ]]'
check 'new files are reported, not committed' 'has "new files are not included" && has "a/config~"'
rm "$repo/a/config~"

export EDIT='echo no >>config'
answer n a
check 'n keeps the edit uncommitted' '[[ $code -eq 0 && $(commits) -eq 2 && $(tail -n1 "$repo/a/config") == no ]] && has "Not committed"'
git -C "$repo" checkout -q -- a
export EDIT='echo bad >>config; exit 7'
answer y a
check 'a failed check is never committed' '[[ $code -ne 0 && $(commits) -eq 2 ]] && ! has "Commit this?"'

printf 'edit file="":\n    @echo "file=[{{ file }}]"; echo x >>"{{ file }}"\n' >"$repo/b/justfile"
git -C "$repo" add -A
git -C "$repo" commit -qm b
answer y b config
check 'edit <dir> <file>: passes the file on and commits it' '[[ $code -eq 0 && $(last_files) == b/config ]] && has "file=[config]"'

exit $status
