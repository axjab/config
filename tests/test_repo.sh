#!/usr/bin/env bash
# Offline tests for `just pull`, `push` and `sync` on the repository itself,
# with a bare repository as upstream and two clones, one and two.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
git config --global user.name t
git config --global user.email t@example.org
git config --global init.defaultBranch master
status=0
out= code=0

has() { grep -qF -- "$1" <<<"$out"; }
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; sed 's/^/    /' <<<"$out"; status=1; fi
}
run() { # clone, then just arguments
    local clone=$1; shift
    : >"$tmp/calls"
    out=$(cd "$tmp/$clone" && env XDG_STATE_HOME="$tmp/state" CALLS="$tmp/calls" \
        setsid -w "$JUST" "$@" 2>&1 </dev/null)
    code=$?
}
commit() { # clone file text
    mkdir -p "$(dirname "$tmp/$1/$2")"
    echo "$3" >>"$tmp/$1/$2"
    git -C "$tmp/$1" add -A
    git -C "$tmp/$1" commit -qm "$2 $3"
}
head_of() { git -C "$tmp/$1" rev-parse master; }
called() { grep -qx -- "$1" "$tmp/calls"; }

git init -q --bare "$tmp/up"
git clone -q "$tmp/up" "$tmp/one" 2>/dev/null
mkdir -p "$tmp/one/tools" "$tmp/one/a"
cp "$REPO/justfile" "$tmp/one/"
cp "$REPO/tools/repo.sh" "$tmp/one/tools/"
cp "$REPO/tools/palette.sh" "$tmp/one/tools/"
cp "$REPO/tools/host-exclude.sh" "$tmp/one/tools/"
printf 'pull:\n    @echo "a pull" >>"$CALLS"\n' >"$tmp/one/a/justfile"
commit one a/config 1
git -C "$tmp/one" push -q origin master
git clone -q "$tmp/up" "$tmp/two"

run one push
check 'push: nothing to publish' '[[ $code -eq 0 ]] && has "nothing to publish"'
run one pull a
check 'pull: up to date, then the component' '[[ $code -eq 0 ]] && has "up to date" && called "a pull"'

commit one a/config 2
run one pull a
check 'pull: mentions unpublished commits' '[[ $code -eq 0 ]] && has "1 local commit(s) not published"'
echo draft >"$tmp/one/draft"
run one push
check 'push: publishes commits and mentions uncommitted files' \
    '[[ $code -eq 0 && $(head_of up) == "$(head_of one)" ]] && has "published 1 commit(s)" && has "uncommitted changes are not published"'
check 'push: commits nothing itself' '[[ $(git -C "$tmp/one" status --porcelain) == "?? draft" ]]'
rm "$tmp/one/draft"

run two pull a
check 'pull: fast-forwards and names changed components' \
    '[[ $code -eq 0 && $(head_of two) == "$(head_of up)" ]] && has "1 new commit(s)" && has "changed components: a " && called "a pull"'

printf 'pull:\n    @echo "b pull" >>"$CALLS"\n' >"$tmp/one/b.new"
mkdir "$tmp/one/b" && mv "$tmp/one/b.new" "$tmp/one/b/justfile"
commit one b/config 1
run one push
run two pull .
check 'pull .: runs a component that just arrived' '[[ $code -eq 0 ]] && called "a pull" && called "b pull"'

commit one a/config 3
run one push
echo mine >>"$tmp/two/a/config"
before=$(head_of two)
run two pull a
check 'pull: keeps local changes, still pulls the component, exits 1' \
    '[[ $code -eq 1 && $(head_of two) == "$before" && $(tail -n1 "$tmp/two/a/config") == mine ]] && has "could not fast-forward" && called "a pull"'
git -C "$tmp/two" checkout -q -- a/config
echo unrelated >"$tmp/two/notes"
run two pull a
check 'pull: unrelated local files do not block the update' \
    '[[ $code -eq 0 && $(head_of two) == "$(head_of up)" && -f $tmp/two/notes ]]'
rm "$tmp/two/notes"

commit two b/config 2
run two sync
check 'sync: pulls every component and publishes' \
    '[[ $code -eq 0 && $(head_of up) == "$(head_of two)" ]] && called "a pull" && called "b pull" && has "published 1 commit(s)"'

printf 'sync:\n    @echo "c sync" >>"$CALLS"; exit ${CFAIL:-0}\n' >"$tmp/two/c.new"
mkdir "$tmp/two/c" && mv "$tmp/two/c.new" "$tmp/two/c/justfile"
commit two c/config 1
run two sync
check 'sync: runs component sync recipes between pull and push' \
    '[[ $code -eq 0 && $(tail -n1 "$tmp/calls") == "c sync" ]] && called "a pull" && has "c: sync" && has "published 1 commit(s)"'
commit two c/config 2
CFAIL=3 run two sync
check 'sync: a failing component is named, the push still runs, exits 1' \
    '[[ $code -eq 1 && $(head_of up) == "$(head_of two)" ]] && has "c: sync failed"'
run two sync c
check 'sync <dir>: only that component' '[[ $code -eq 0 && $(cat "$tmp/calls") == "c sync" ]] && ! has "repository"'
run two sync a
check 'sync <dir>: a component without sync is an error' '[[ $code -eq 1 ]] && has "a has no '"'"'sync'"'"' recipe"'

git -C "$tmp/one" pull -q --ff-only
commit two b/config 3
run two push
commit one a/config 4
mine=$(head_of one) upstream=$(head_of up)
run one push
check 'push: refused when upstream has other commits' \
    '[[ $code -eq 1 && $(head_of up) == "$upstream" ]] && has "not published"'
run one sync
check 'sync: a diverged branch changes neither side' \
    '[[ $code -eq 1 && $(head_of up) == "$upstream" && $(head_of one) == "$mine" ]] && has "diverged (1 local, 1 upstream commits)"'

git -C "$tmp/two" remote set-url origin "$tmp/gone"
run two pull a
check 'pull: an unreachable upstream still pulls the component, exits 1' \
    '[[ $code -eq 1 ]] && has "could not fetch" && called "a pull"'
git -C "$tmp/two" checkout -q --detach
run two push
check 'push: refuses a detached HEAD' '[[ $code -eq 1 ]] && has "no upstream branch"'
rm -rf "$tmp/two/.git"
run two pull a
check 'pull: a copy without git only pulls the component' '[[ $code -eq 0 ]] && ! has "repository" && called "a pull"'

exit $status
