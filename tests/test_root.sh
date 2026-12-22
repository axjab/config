#!/usr/bin/env bash
# Offline tests for the root justfile's forwarding and `.` aggregation.
# Only the root justfile is copied into a temp tree of fake directories,
# so no real component (helix) ever runs. JUST=<path> picks the binary.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/    /'; status=1; }
has() { printf '%s\n' "$out" | grep -qF -- "$1"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }
run() { out=$(cd "$tmp" && "$JUST" "$@" 2>&1); code=$?; }

cp "$REPO/justfile" "$tmp/"
log=$tmp/order.log
# a passes, b fails, c has no recipes we call except install, d passes,
# plain has no justfile, a/nested is a grandchild that must be ignored.
for op in pull install uninstall doctor; do
    printf '%s:\n    @echo "a %s"; echo a >>%q\n\n' "$op" "$op" "$log" >>"$tmp/a.jf"
    printf '%s:\n    @echo "b %s"; echo b >>%q; exit 3\n\n' "$op" "$op" "$log" >>"$tmp/b.jf"
    printf '%s:\n    @echo "d %s"; echo d >>%q\n\n' "$op" "$op" "$log" >>"$tmp/d.jf"
done
mkdir -p "$tmp/a/nested" "$tmp/b" "$tmp/c" "$tmp/d" "$tmp/plain"
mv "$tmp/a.jf" "$tmp/a/justfile"; mv "$tmp/b.jf" "$tmp/b/justfile"; mv "$tmp/d.jf" "$tmp/d/justfile"
printf 'install:\n    @echo c install\n' >"$tmp/c/justfile"
printf 'doctor:\n    @echo NESTED\n' >"$tmp/a/nested/justfile"

for op in pull install uninstall doctor; do
    : >"$log"
    run "$op" .
    check "$op .: runs a, b, d in sorted order, one at a time" \
        '[[ $(tr "\n" " " <"$log") == "a b d " ]] && has "== a" && has "== b" && has "== d"'
    check "$op .: skips a directory without the recipe" '! has "== c" || [[ $op == install ]]'
    check "$op .: skips a directory without a justfile" '! has "== plain"'
    check "$op .: ignores nested justfiles" '! has NESTED'
    check "$op .: a failure does not stop later dirs and is named" \
        '[[ $code -eq 1 ]] && has "d $op" && has "just $op . failed in: b"'
    check "$op .: no _forward failure line" '! has "_forward"'
done
run install .
check 'install .: includes the directory that has only install' 'has "== c" && has "c install"'

# Without the failing directory, `.` succeeds.
mv "$tmp/b" "$tmp/.b-off"
: >"$log"
run doctor .
check 'doctor .: exit 0 when every directory passes' '[[ $code -eq 0 ]] && ! has "failed in"'
mv "$tmp/.b-off" "$tmp/b"

# No directory defines the recipe.
mv "$tmp/a" "$tmp/.a"; mv "$tmp/b" "$tmp/.b"; mv "$tmp/d" "$tmp/.d"
run doctor .
check "no recipe anywhere: says so and exits 1" \
    '[[ $code -eq 1 ]] && has "no directory has a '"'"'doctor'"'"' recipe" && ! has "_forward"'
mv "$tmp/.a" "$tmp/a"; mv "$tmp/.b" "$tmp/b"; mv "$tmp/.d" "$tmp/d"

run doctor a/
check 'a trailing slash dir forwards' '[[ $code -eq 0 ]] && has "a doctor"'
run doctor nope
check 'unknown dir: one-line error listing dirs' \
    '[[ $code -eq 1 && $out == "no directory '"'"'nope'"'"'. Directories with a justfile: a b c d" ]]'
run doctor plain
check 'dir without justfile: one-line error' \
    '[[ $code -eq 1 && $out == "'"'"'plain'"'"' has no justfile yet. Directories with a justfile: a b c d" ]]'
run doctor c
check 'dir without the recipe: one-line error' \
    '[[ $code -eq 1 && $out == "c has no '"'"'doctor'"'"' recipe. It has: install" ]]'
for op in pull install uninstall doctor; do
    run "$op"
    check "bare $op prints only the one-line usage" \
        '[[ $code -eq 1 && $out == "usage: just $op <dir|.>  (dirs: a b c d)" ]]'
done
run
check 'help shows the usage line' 'has "Usage: just <recipe> <dir|.>, e.g. just doctor helix" && has "Available recipes:"'

exit $status
