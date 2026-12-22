#!/usr/bin/env bash
# Offline tests for the root justfile's forwarding and parallel `.`.
# Only the root justfile is copied into a temp tree of fake directories,
# so no real directory (helix, tldr) ever runs. JUST=<path> picks the
# binary. XDG_STATE_HOME points into the temp tree (pull stamps).
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
# The sleepers' tree is separate: it has its own root justfile.
par=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp" "$par"' EXIT
status=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/    /'; status=1; }
has() { printf '%s\n' "$out" | grep -qF -- "$1"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }
state=$tmp/state
stamp() { [[ -e $state/dotfiles/$1/pulled ]]; }
run() { out=$(cd "$tmp" && env XDG_STATE_HOME="$state" "$JUST" "$@" 2>&1 </dev/null); code=$?; }
# Like run, with extra environment: runv VAR=x -- args
runv() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    out=$(cd "$tmp" && env XDG_STATE_HOME="$state" "${vars[@]}" "$JUST" "$@" 2>&1 </dev/null); code=$?
}
log=$tmp/calls.log
logged() { grep -qx -- "$1" "$log"; }
count() { grep -cx -- "$1" "$log"; }

cp "$REPO/justfile" "$tmp/"
# a: every op passes. b: every op fails. d: every op passes.
# c: only install. p: pull fails, install would pass.
# plain has no justfile; a/nested is a grandchild that must be ignored.
mkdir -p "$tmp/a/nested" "$tmp/b" "$tmp/c" "$tmp/d" "$tmp/p" "$tmp/plain"
for op in pull install uninstall doctor; do
    printf '%s:\n    @echo "a %s"; echo "a %s" >>%q\n\n' "$op" "$op" "$op" "$log" >>"$tmp/a/justfile"
    printf '%s:\n    @echo "b %s"; echo "b %s" >>%q; exit 3\n\n' "$op" "$op" "$op" "$log" >>"$tmp/b/justfile"
    printf '%s:\n    @echo "d %s"; echo "d %s" >>%q\n\n' "$op" "$op" "$op" "$log" >>"$tmp/d/justfile"
done
printf 'install:\n    @echo "c install"; echo "c install" >>%q\n' "$log" >"$tmp/c/justfile"
printf 'pull:\n    @echo "p pull"; echo "p pull" >>%q; exit 4\n\ninstall:\n    @echo "p install"; echo "p install" >>%q\n' \
    "$log" "$log" >"$tmp/p/justfile"
printf 'doctor:\n    @echo NESTED\n' >"$tmp/a/nested/justfile"

# --- every op with `.` ----------------------------------------------------
for op in pull install uninstall doctor; do
    : >"$log"; rm -rf "$state"
    run "$op" .
    # install runs b's pull first, which fails, so b never reaches install;
    # p's pull fails too.
    if [[ $op == install ]]; then bop=pull failed="b p"; else bop=$op failed=b; fi
    [[ $op == pull ]] && failed="b p"
    check "$op .: runs every directory that has it" 'logged "a $op" && logged "b $bop" && logged "d $op"'
    check "$op .: prints start and done lines" 'has "== a: $op" && has "== a: $op done" && has "== d: $op done"'
    check "$op .: names the failure" 'has "== b: $bop FAILED" && [[ $code -eq 1 ]] && has "just $op . failed in: $failed"'
    check "$op .: skips a directory without a justfile" '! has "== plain"'
    check "$op .: ignores nested justfiles" '! has NESTED'
    check "$op .: no _forward failure line" '! has "_forward"'
done
: >"$log"; rm -rf "$state"
run doctor .
check 'doctor .: skips a directory without the recipe' '! has "== c" && ! has "== p"'

# --- pull: stamps, re-runs ------------------------------------------------
: >"$log"; rm -rf "$state"
run pull .
check 'pull .: stamps directories whose pull succeeded' 'stamp a && stamp d'
check 'pull .: no stamp when pull failed' '! stamp b && ! stamp p'
check 'pull .: a failing pull is listed with the others' 'has "failed in: b p"'
: >"$log"
run pull .
check 'pull .: re-runs even when stamped' '[[ $(count "a pull") -eq 1 && $(count "d pull") -eq 1 ]]'
: >"$log"; rm -rf "$state"
run pull a
check 'named pull stamps too' '[[ $code -eq 0 ]] && stamp a && logged "a pull"'

# --- install: pull first, once --------------------------------------------
: >"$log"; rm -rf "$state"
run install .
check 'install .: pulls each unpulled directory first' \
    'has "== a: pull (not pulled yet)" && logged "a pull" && logged "d pull"'
check 'install .: pull comes before install in the same directory' \
    '[[ $(grep -n "^a " "$log" | head -1) == *"a pull" ]]'
check 'install .: no pull for a directory without one' '! has "== c: pull" && logged "c install"'
check 'install .: a failing pull skips that install' \
    'has "== p: pull FAILED" && ! logged "p install" && has "failed in: b p"'
check 'install .: other directories still install' 'logged "a install" && logged "c install" && logged "d install"'
check 'install .: stamps the pulls that succeeded' 'stamp a && stamp d && ! stamp p'
: >"$log"
run install .
check 'install .: no re-pull once stamped' '! logged "a pull" && ! logged "d pull" && logged "a install"'
check 'install .: an unstamped pull is retried' 'logged "p pull"'
: >"$log"; rm -rf "$state"
run install a
check 'named install pulls first too' \
    '[[ $code -eq 0 ]] && has "== a: pull (not pulled yet)" && logged "a pull" && logged "a install" && stamp a'
: >"$log"
run install a
check 'named install does not re-pull once stamped' '[[ $code -eq 0 ]] && ! logged "a pull" && logged "a install"'

# --- bare pull / install mean `.` ------------------------------------------
: >"$log"; rm -rf "$state"
run pull
check 'bare pull runs every directory' 'logged "a pull" && logged "d pull" && has "just pull . failed in: b p"'
: >"$log"; rm -rf "$state"
run install
check 'bare install runs every directory' 'logged "a install" && logged "c install" && has "just install . failed in: b p"'
for op in uninstall doctor; do
    run "$op"
    check "bare $op prints only the one-line usage" \
        '[[ $code -eq 1 && $out == "usage: just $op <dir|.>  (dirs: a b c d p)" ]]'
done

# --- JOBS ------------------------------------------------------------------
for bad in 0 -1 x 1.5 ""; do
    runv JOBS="$bad" -- pull .
    check "JOBS='$bad' is refused" \
        '[[ $code -eq 1 && $out == "JOBS must be a positive number, not '"'"'$bad'"'"'" ]]'
done

# --- parallelism and stdin, in a separate tree of sleepers ------------------
cp "$REPO/justfile" "$par/"
for d in s1 s2 s3; do
    mkdir "$par/$d"
    printf 'install:\n    @sleep 3; echo %s slept\n' "$d" >"$par/$d/justfile"
done
timed() {
    local s=$SECONDS
    out=$(cd "$par" && env XDG_STATE_HOME="$state" "$@" "$JUST" install . 2>&1 </dev/null); code=$?
    secs=$((SECONDS - s))
}
timed JOBS=1
serial=$secs
timed JOBS=5
parallel=$secs
check "JOBS=1 runs one at a time (${serial}s for three 3s sleeps)" '[[ $code -eq 0 && $serial -ge 9 ]]'
check "JOBS=5 runs them at once (${parallel}s vs ${serial}s)" \
    '[[ $code -eq 0 && $parallel -lt 9 && $parallel -le $((serial - 4)) ]] && has "s1 slept" && has "s3 slept"'
timed JOBS=2
check "JOBS=2 needs two rounds (${secs}s)" '[[ $code -eq 0 && $secs -ge 6 && $secs -lt $serial ]]'

mkdir "$par/in"
printf 'install:\n    #!/usr/bin/env bash\n    if read -r -t 5 x; then echo "got stdin: $x"; else echo "no stdin"; fi\n' >"$par/in/justfile"
for d in s1 s2 s3; do mv "$par/$d" "$par/.$d"; done
out=$(cd "$par" && echo typed | env XDG_STATE_HOME="$state" "$JUST" install . 2>&1); code=$?
check 'install .: a job gets the caller stdin' '[[ $code -eq 0 ]] && has "got stdin: typed"'
out=$(cd "$par" && echo typed | env XDG_STATE_HOME="$state" "$JUST" install in 2>&1); code=$?
check 'named install: the job gets the caller stdin' '[[ $code -eq 0 ]] && has "got stdin: typed"'

# --- errors and help ---------------------------------------------------------
mkdir -p "$tmp/.off"
for d in a b c d p; do mv "$tmp/$d" "$tmp/.off/$d"; done
mkdir "$tmp/only"; printf 'install:\n    @true\n' >"$tmp/only/justfile"
run doctor .
check 'no recipe anywhere: says so and exits 1' \
    '[[ $code -eq 1 ]] && has "no directory has a '"'"'doctor'"'"' recipe" && ! has "_forward"'
rm -rf "$tmp/only"
for d in a b c d p; do mv "$tmp/.off/$d" "$tmp/$d"; done

: >"$log"
run doctor a/
check 'a trailing slash dir forwards' '[[ $code -eq 0 ]] && logged "a doctor"'
run doctor nope
check 'unknown dir: one-line error listing dirs' \
    '[[ $code -eq 1 && $out == "no directory '"'"'nope'"'"'. Directories with a justfile: a b c d p" ]]'
run doctor plain
check 'dir without justfile: one-line error' \
    '[[ $code -eq 1 && $out == "'"'"'plain'"'"' has no justfile yet. Directories with a justfile: a b c d p" ]]'
run doctor c
check 'dir without the recipe: one-line error' \
    '[[ $code -eq 1 && $out == "c has no '"'"'doctor'"'"' recipe. It has: install" ]]'
run doctor b
check 'named failure: no _forward failure line' '[[ $code -ne 0 ]] && has "== b: doctor FAILED" && ! has "_forward"'
run
check 'help shows the usage line' 'has "Usage: just <recipe> <dir|.>" && has "Available recipes:"'

exit $status
