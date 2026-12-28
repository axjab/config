#!/usr/bin/env bash
# Offline tests for `just rm`, in a temporary git repository.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
out= code=0
repo=$tmp/repo

has() { grep -qF -- "$1" <<<"$out"; }
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; sed 's/^/    /' <<<"$out"; status=1; fi
}
g() { git -C "$repo" -c user.name=t -c user.email=t@example.org "$@" >/dev/null 2>&1; }
# answer TEXT NAME: run `just rm NAME` on a terminal and type TEXT.
answer() {
    out=$( (sleep 1; printf '%s\n' "$1"; sleep 1) | (cd "$repo" && env HOME="$tmp/home" XDG_STATE_HOME="$tmp/state" \
        timeout 30 script -qec "$(printf '%q ' "$JUST" rm "$2")" /dev/null) 2>&1 | tr -d '\r'
        exit "${PIPESTATUS[1]}")
    code=$?
}
no_tty() {
    out=$(cd "$repo" && env HOME="$tmp/home" XDG_STATE_HOME="$tmp/state" setsid -w "$JUST" rm "$@" 2>&1 </dev/null)
    code=$?
}
untouched() { [[ -f $repo/$1/justfile && ! -e $repo/zzz/$1.tar && ! -e $tmp/$1-uninstalled ]]; }

mkdir -p "$repo/tools" "$repo/docs" "$repo/zzz" "$tmp/home"
cp "$REPO/justfile" "$repo/"
cp "$REPO/tools/rm.sh" "$repo/tools/"
cp "$REPO/tools/palette.sh" "$repo/tools/"
cp "$REPO/tools/host-exclude.sh" "$repo/tools/"
echo '*.secret' >"$repo/.gitignore"
echo doc >"$repo/docs/a.md"
for d in good bad taken plain; do
    mkdir "$repo/$d"
    printf 'uninstall:\n    @touch %q\n' "$tmp/$d-uninstalled" >"$repo/$d/justfile"
    echo "$d" >"$repo/$d/config"
done
ln -s config "$repo/good/link"
printf 'uninstall:\n    @exit 3\n' >"$repo/bad/justfile"
printf 'install:\n    @true\n' >"$repo/plain/justfile"
echo old >"$repo/zzz/taken.tar"
mkdir -p "$tmp/state/dotfiles/good"
touch "$tmp/state/dotfiles/good/pulled"
g init; g add -A; g commit -m init

no_tty
check 'bare rm prints the usage' '[[ $code -eq 1 ]] && has "usage: just rm <name>"'
for name in docs nope . .. ../repo good/ zzz; do
    no_tty "$name"
    check "rm refuses '$name', which is not a component" '[[ $code -ne 0 ]] && has "is not a component"'
done
no_tty taken
check 'rm refuses an existing archive' '[[ $code -ne 0 && $(cat "$repo/zzz/taken.tar") == old && -d $repo/taken ]] && has "already exists"'
no_tty good
check 'rm refuses without a terminal' '[[ $code -ne 0 ]] && has "needs a terminal" && untouched good'
echo x >"$repo/good/key.secret"
no_tty good
check 'rm refuses ignored files' '[[ $code -ne 0 ]] && has "good/key.secret" && untouched good'
rm "$repo/good/key.secret"

cp -R "$repo/good" "$tmp/good.orig"
answer '' good
check 'an empty answer changes nothing' '[[ $code -ne 0 ]] && has "Nothing changed." && untouched good'
answer y bad
check 'a failed uninstall keeps the component' '[[ $code -ne 0 && -d $repo/bad && ! -e $repo/zzz/bad.tar ]] && has "uninstall failed"'
answer y good
check 'yes uninstalls, archives and deletes' '[[ $code -eq 0 && -e $tmp/good-uninstalled && ! -e $repo/good && -f $repo/zzz/good.tar ]]'
mkdir "$tmp/x"
tar -C "$tmp/x" -xf "$repo/zzz/good.tar"
check 'the archive restores the component' 'diff -r --no-dereference "$tmp/good.orig" "$tmp/x/good"'
check 'the archive does not name the local user' '! tar -tvf "$repo/zzz/good.tar" | grep -q "$(id -un)/"'
check 'the pull record is cleared' '[[ ! -e $tmp/state/dotfiles/good/pulled ]]'
check 'nothing is staged or committed' 'git -C "$repo" diff --cached --quiet && [[ $(git -C "$repo" rev-list --count HEAD) -eq 1 ]]'
answer y plain
check 'a component without uninstall is archived with a note' '[[ $code -eq 0 && ! -e $repo/plain && -f $repo/zzz/plain.tar ]] && has "no uninstall recipe"'

mkdir "$repo/fresh"
printf 'install:\n    @true\n' >"$repo/fresh/justfile"
echo x >"$repo/fresh/key.secret"
answer y fresh
check 'rm refuses ignored files in an uncommitted component' '[[ $code -ne 0 ]] && has "fresh/key.secret" && untouched fresh'
rm "$repo/fresh/key.secret"
answer n fresh
check 'rm lists untracked files before asking' '[[ $code -ne 0 ]] && has "?? fresh/justfile" && has "uncommitted changes" && untouched fresh'
answer y fresh
check 'an uncommitted component is archived and deleted' '[[ $code -eq 0 && ! -e $repo/fresh ]] && tar -tf "$repo/zzz/fresh.tar" | grep -qx fresh/justfile'
check 'the next steps skip a directory git never tracked' 'has "git add -A -- zzz/fresh.tar &&"'

mkdir "$repo/edited"
printf 'install:\n    @true\n' >"$repo/edited/justfile"
echo old >"$repo/edited/config"
g add edited; g commit -m edited
echo new >"$repo/edited/config"
answer y edited
check 'a modified component is archived as it is now' '[[ $code -eq 0 && ! -e $repo/edited && $(tar -xOf "$repo/zzz/edited.tar" edited/config) == new ]] && has "M edited/config"'
check 'the next steps include a tracked directory' 'has "git add -A -- edited zzz/edited.tar &&"'

exit $status
