#!/usr/bin/env bash
# Offline tests for the root justfile's forwarding, parallel `.`, the single
# package question and per-directory logs.
# Only the root justfile is copied into a temp tree of fake directories,
# so no real directory (helix, tldr) ever runs. JUST=<path> picks the
# binary. XDG_STATE_HOME points into the temp tree (pull stamps).
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
# The sleepers' and install-order trees are separate: each has its own root justfile.
par=$(mktemp -d) || exit 1
ord=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp" "$par" "$ord"' EXIT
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
mkdir -p "$tmp/tools"
cp "$REPO/tools/palette.sh" "$tmp/tools/"
cp "$REPO/tools/host-exclude.sh" "$tmp/tools/"
# a: every op passes. b: every op fails. d: every op passes.
# c: only install. p: pull fails, install would pass.
# plain has no justfile; a/nested is a grandchild that must be ignored.
mkdir -p "$tmp/a/nested" "$tmp/b" "$tmp/c" "$tmp/d" "$tmp/p" "$tmp/plain"
for op in pull install uninstall health; do
    printf '%s:\n    @echo "a %s"; echo "a %s" >>%q\n\n' "$op" "$op" "$op" "$log" >>"$tmp/a/justfile"
    printf '%s:\n    @echo "b %s"; echo "b %s" >>%q; exit 3\n\n' "$op" "$op" "$op" "$log" >>"$tmp/b/justfile"
    printf '%s:\n    @echo "d %s"; echo "d %s" >>%q\n\n' "$op" "$op" "$op" "$log" >>"$tmp/d/justfile"
done
printf 'edit:\n    @echo "a edit"; echo "a edit" >>%q\n\n' "$log" >>"$tmp/a/justfile"
printf 'install:\n    @echo "c install"; echo "c install" >>%q\n' "$log" >"$tmp/c/justfile"
printf 'pull:\n    @echo "p pull"; echo "p pull" >>%q; exit 4\n\ninstall:\n    @echo "p install"; echo "p install" >>%q\n' \
    "$log" "$log" >"$tmp/p/justfile"
printf 'health:\n    @echo NESTED\n' >"$tmp/a/nested/justfile"

# Each pull/install job's output goes to its own log; the terminal shows
# one line per directory.
logs=$state/dotfiles/logs
inlog() { grep -qF -- "$2" "$logs/$1.log" 2>/dev/null; }

# --- pull and install with `.`: logs and one line per directory -------------
for op in pull install; do
    : >"$log"; rm -rf "$state"
    run "$op" .
    # install runs b's and p's pull first, which fail, so neither installs.
    if [[ $op == install ]]; then bop=pull; else bop=$op; fi
    check "$op .: runs every directory that has it" 'logged "a $op" && logged "b $bop" && logged "d $op"'
    check "$op .: says what it runs and where the logs are" 'has "Running $op in: a b " && has "(logs: $logs)"'
    check "$op .: one ✓ line per directory that worked" 'has "✓ a " && has "✓ d "'
    check "$op .: a ✗ line for each failure" 'has "✗ b " && has "✗ p " && has "failed after"'
    check "$op .: summary counts and names failures" '[[ $code -eq 1 ]] && has "/" && has "failed: b p"'
    check "$op .: job output stays out of the terminal" '! grep -qx "a $op" <<<"$out" && ! grep -qx "d $op" <<<"$out"'
    check "$op .: job output is in the logs" 'inlog "$op-a" "a $op" && inlog "$op-d" "d $op"'
    check "$op .: skips a directory without a justfile" '! has "plain"'
    check "$op .: ignores nested justfiles" '! has NESTED && ! inlog "$op-a" NESTED'
    check "$op .: no _forward failure line" '! has "_forward"'
done

# --- health and uninstall with `.` stream their output ----------------------
for op in uninstall health; do
    : >"$log"; rm -rf "$state"
    if [[ $op == health ]]; then
        run doctor
    else
        run "$op" .
    fi
    check "$op: runs every directory that has it" 'logged "a $op" && logged "b $op" && logged "d $op"'
    check "$op: output reaches the terminal" 'has "a $op" && has "d $op"'
    if [[ $op == health ]]; then
        check "$op: names the failure" '[[ $code -eq 1 ]] && has "just doctor failed in: b"'
    else
        check "$op .: names the failure" '[[ $code -eq 1 ]] && has "just $op . failed in: b"'
    fi
    check "$op: no log files" '[[ ! -e $logs/$op-a.log ]]'
    check "$op: ignores nested justfiles" '! has NESTED'
    check "$op: no _forward failure line" '! has "_forward"'
done
: >"$log"; rm -rf "$state"
run doctor
check 'doctor: skips a directory without the recipe' '! logged "c health" && ! has "p pull"'

# --- pull: stamps, re-runs ------------------------------------------------
: >"$log"; rm -rf "$state"
run pull .
check 'pull .: stamps directories whose pull succeeded' 'stamp a && stamp d'
check 'pull .: no stamp when pull failed' '! stamp b && ! stamp p'
: >"$log"
run pull .
check 'pull .: re-runs even when stamped' '[[ $(count "a pull") -eq 1 && $(count "d pull") -eq 1 ]]'
: >"$log"; rm -rf "$state"
run pull a
check 'named pull stamps too' '[[ $code -eq 0 ]] && stamp a && logged "a pull" && has "1/1 done"'

# --- install: pull first, once --------------------------------------------
: >"$log"; rm -rf "$state"
run install .
check 'install .: pulls each unpulled directory first' \
    'inlog install-a "a: pull (not pulled yet)" && logged "a pull" && logged "d pull"'
check 'install .: pull comes before install in the same directory' \
    '[[ $(grep -n "^a " "$log" | head -1) == *"a pull" ]]'
check 'install .: no pull for a directory without one' '! inlog install-c "pull" && logged "c install"'
check 'install .: runs health only after a successful install' \
    'logged "a health" && logged "d health" && ! logged "b health"'
check 'install .: a failing pull skips that install' \
    'inlog install-p "p: pull failed" && ! logged "p install"'
check 'install .: other directories still install' 'logged "a install" && logged "c install" && logged "d install"'
check 'install .: stamps the pulls that succeeded' 'stamp a && stamp d && ! stamp p'
: >"$log"
run install .
check 'install .: no re-pull once stamped' '! logged "a pull" && ! logged "d pull" && logged "a install"'
check 'install .: an unstamped pull is retried' 'logged "p pull"'
: >"$log"; rm -rf "$state"
run install a
check 'named install pulls first too' \
    '[[ $code -eq 0 ]] && inlog install-a "a: pull (not pulled yet)" && logged "a pull" && logged "a install" && stamp a'
: >"$log"
run install a
check 'named install does not re-pull once stamped' '[[ $code -eq 0 ]] && ! logged "a pull" && logged "a install"'

# --- bare pull / install without a terminal mean `.` ----------------------
# (On a terminal they let you choose; see the picker tests below.)
: >"$log"; rm -rf "$state"
out=$(cd "$tmp" && env XDG_STATE_HOME="$state" setsid -w "$JUST" pull 2>&1 </dev/null); code=$?
check 'bare pull without a terminal runs every directory' 'logged "a pull" && logged "d pull" && has "failed: b p"'
: >"$log"; rm -rf "$state"
out=$(cd "$tmp" && env XDG_STATE_HOME="$state" setsid -w "$JUST" install 2>&1 </dev/null); code=$?
check 'bare install without a terminal runs every directory' 'logged "a install" && logged "c install" && has "failed: b p"'
run uninstall
check 'bare uninstall prints only the one-line usage' \
    '[[ $code -eq 1 && $out == "usage: just uninstall <dir|.>  (dirs: a b c d p)" ]]'
run doctor .
check 'doctor .: refused; bare doctor already checks all' \
    '[[ $code -eq 1 ]] && has "doctor takes one directory or no argument"'
: >"$log"; rm -rf "$state"
run health
check 'bare health alias runs doctor on every directory' \
    'logged "a health" && logged "b health" && logged "d health" && has "just doctor failed in: b"'

# --- JOBS ------------------------------------------------------------------
for bad in 0 -1 x 1.5 ""; do
    runv JOBS="$bad" -- pull .
    check "JOBS='$bad' is refused" \
        '[[ $code -eq 1 && $out == "JOBS must be a positive number, not '"'"'$bad'"'"'" ]]'
done

# --- parallelism and stdin, in a separate tree of sleepers ------------------
cp "$REPO/justfile" "$par/"
mkdir -p "$par/tools"
cp "$REPO/tools/palette.sh" "$par/tools/"
cp "$REPO/tools/host-exclude.sh" "$par/tools/"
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
    '[[ $code -eq 0 && $parallel -lt 9 && $parallel -le $((serial - 4)) ]] && grep -q "s1 slept" "$logs/install-s1.log" && grep -q "s3 slept" "$logs/install-s3.log"'
timed JOBS=2
check "JOBS=2 needs two rounds (${secs}s)" '[[ $code -eq 0 && $secs -ge 6 && $secs -lt $serial ]]'

mkdir "$par/in"
printf 'install:\n    #!/usr/bin/env bash\n    if read -r -t 5 x; then echo "got stdin: $x"; else echo "no stdin"; fi\n' >"$par/in/justfile"
printf 'health:\n    #!/usr/bin/env bash\n    if read -r -t 5 x; then echo "got stdin: $x"; else echo "no stdin"; fi\n' >>"$par/in/justfile"
for d in s1 s2 s3; do mv "$par/$d" "$par/.$d"; done
out=$(cd "$par" && echo typed | env XDG_STATE_HOME="$state" "$JUST" install . 2>&1); code=$?
check 'install .: jobs do not read the caller stdin (questions come first)' \
    '[[ $code -eq 0 ]] && grep -qx "no stdin" "$logs/install-in.log"'
out=$(cd "$par" && echo typed | env XDG_STATE_HOME="$state" "$JUST" doctor 2>&1); code=$?
check 'doctor: a job gets the caller stdin' '[[ $code -eq 0 ]] && has "got stdin: typed"'
out=$(cd "$par" && echo typed | env XDG_STATE_HOME="$state" "$JUST" doctor in 2>&1); code=$?
check 'named doctor: the job gets the caller stdin' '[[ $code -eq 0 ]] && has "got stdin: typed"'

# --- one question for all packages, in a tree of its own ---------------------
# x and y need packages, z has no packages recipe, w warns, f fails loudly.
# A fake sudo logs its calls; jobs log the DOTFILES_YES they see.
pk=$(mktemp -d) || exit 1
cp "$REPO/justfile" "$pk/"
mkdir -p "$pk/tools"
cp "$REPO/tools/palette.sh" "$pk/tools/"
cp "$REPO/tools/host-exclude.sh" "$pk/tools/"
more=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp" "$par" "$pk" "$more"' EXIT
mkdir -p "$pk/x" "$pk/y" "$pk/z" "$pk/bin" "$more/w" "$more/f"
cp "$REPO/justfile" "$more/"
mkdir -p "$more/tools"
cp "$REPO/tools/palette.sh" "$more/tools/"
cp "$REPO/tools/host-exclude.sh" "$more/tools/"
plog=$pk/calls.log
for d in x y; do
    if [[ $d == x ]]; then pkgs="px1 px2"; else pkgs=py; fi
    printf 'packages:\n    @echo %s\n\npull:\n    @echo "%s pull yes=${DOTFILES_YES:-unset}" >>%q\n\ninstall:\n    @echo "%s install yes=${DOTFILES_YES:-unset}" >>%q\n' \
        "$pkgs" "$d" "$plog" "$d" "$plog" >"$pk/$d/justfile"
done
printf 'install:\n    @echo "z install yes=${DOTFILES_YES:-unset}" >>%q\n' "$plog" >"$pk/z/justfile"
printf 'install:\n    @echo "w working"; echo "warn: first warning"; echo "warn: second warning"\n' >"$more/w/justfile"
printf 'install:\n    @for i in $(seq 1 15); do echo "f line $i"; done; exit 3\n' >"$more/f/justfile"
printf '#!/bin/sh\necho "sudo $*" >>%q\n' "$plog" >"$pk/bin/sudo"
chmod +x "$pk/bin/sudo"
pstate=$pk/state plogs=$pk/state/dotfiles/logs
plogged() { grep -qx -- "$1" "$plog"; }
# pk_run [VAR=x...] -- args: no controlling terminal (setsid), stdin /dev/null.
pk_run() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    : >"$plog"; rm -rf "$pstate"
    out=$(cd "${tree:-$pk}" && env XDG_STATE_HOME="$pstate" PATH="$pk/bin:$PATH" "${vars[@]}" setsid -w "$JUST" "$@" 2>&1 </dev/null); code=$?
}
# pk_tty [VAR=x...] -- answer args: a pseudo-terminal (script) that types
# answer (lines separated by \n) after the root has had time to start.
# The exit status of just is printed as the last line, since script's own
# status is not reliable.
pk_tty() {
    local -a vars=()
    if [[ $1 == *=* || $1 == -- ]]; then
        while [[ $1 != -- ]]; do vars+=("$1"); shift; done
        shift
    fi
    local answer=$1; shift
    : >"$plog"; rm -rf "$pstate"
    out=$( (sleep 6; printf '%s\n' "$answer"; sleep 2) | (cd "$pk" && env XDG_STATE_HOME="$pstate" PATH="$pk/bin:$PATH" "${vars[@]}" \
        timeout 90 script -qec "$(printf '%q ' "$JUST" "$@"); echo \"exit=\$?\"" /dev/null) 2>&1 | tr -d '\r')
    code=$(printf '%s\n' "$out" | sed -n 's/^exit=//p' | tail -n1)
    code=${code:-99}
}

pk_run -- install .
check 'plan: no terminal and no DOTFILES_YES: refuses' \
    '[[ $code -eq 1 ]] && has "No terminal to ask on; rerun with DOTFILES_YES=1" && [[ ! -s $plog ]]'
check 'plan: lists each directory that needs packages' 'has "x        needs: px1 px2" && has "y        needs: py"'
check 'plan: a directory without packages is not listed' '! has "z        needs"'

pk_run DOTFILES_YES=1 -- install .
check 'plan: DOTFILES_YES=1 agrees in advance, no question' '[[ $code -eq 0 ]] && ! has "[Y/n]"'
check 'plan: sudo -v once, before any job' '[[ $(grep -c "^sudo -v$" "$plog") -eq 1 && $(head -1 "$plog") == "sudo -v" ]]'
check 'plan: jobs see DOTFILES_YES=1' 'plogged "x install yes=1" && plogged "y install yes=1" && plogged "z install yes=1"'
check 'plan: install pulls first with DOTFILES_YES=1 too' 'plogged "x pull yes=1"'

pk_tty n install .
check 'question: install counts every package' 'has "Install these 3 packages? [Y/n]"'
check 'question: n changes nothing' '[[ $code -ne 0 ]] && has "Nothing changed." && [[ ! -s $plog ]]'

pk_tty y install .
check 'question: y runs sudo -v, then the jobs with DOTFILES_YES=1' \
    '[[ $(head -1 "$plog") == "sudo -v" ]] && plogged "x install yes=1" && plogged "z install yes=1" && has "3/3 done"'

pk_run -- pull .
check 'pull .: lists the packages it downloads, asks nothing' \
    '[[ $code -eq 0 ]] && has "x        needs: px1 px2" && ! has "[Y/n]" && ! has "No terminal"'
check 'pull .: sudo -v once, then jobs with DOTFILES_YES=1' \
    '[[ $(head -1 "$plog") == "sudo -v" ]] && plogged "x pull yes=1" && plogged "y pull yes=1"'
pk_run -- pull x
check 'named pull asks nothing either' '[[ $code -eq 0 ]] && ! has "[Y/n]" && plogged "x pull yes=1"'

pk_run -- install x
check 'named install lists packages and asks nothing' \
    '[[ $code -eq 0 ]] && has "x        needs: px1 px2" && ! has "[Y/n]" && ! has "No terminal"'
check 'named install: sudo -v once, then jobs with DOTFILES_YES=1' \
    '[[ $(head -1 "$plog") == "sudo -v" ]] && plogged "x pull yes=1" && plogged "x install yes=1"'

# --- bare install / pull on a terminal: the numbered prompt ------------------
# No .cache/bin/run in this tree, so the root asks with numbers.
pk_tty -- $'1\ny' install
check 'numbered: lists directories with their packages' \
    'has "Which directories should install run in?" && has "1) x        needs px1 px2" && has "3) z" && has "a) all"'
check 'numbered: 1 installs only x, after the package question' \
    '[[ $code -eq 0 ]] && has "Install these 2 packages? [Y/n]" && plogged "x install yes=1" && ! plogged "y install yes=1" && ! grep -q "^z install" "$plog"'
pk_tty -- $'a\ny' install
check 'numbered: a installs every directory' \
    '[[ $code -eq 0 ]] && has "Install these 3 packages? [Y/n]" && plogged "x install yes=1" && plogged "y install yes=1" && plogged "z install yes=1"'
pk_tty -- $'2 3\ny' install
check 'numbered: several numbers' '[[ $code -eq 0 ]] && has "Install these 1 packages? [Y/n]" && plogged "y install yes=1" && plogged "z install yes=1" && ! grep -q "^x " "$plog"'
pk_tty -- '' install
check 'numbered: empty cancels' '[[ $code -eq 1 ]] && has "Nothing changed." && [[ ! -s $plog ]]'
pk_tty -- '9' install
check 'numbered: a number out of range is refused' '[[ $code -eq 1 ]] && has "'"'"'9'"'"' is not one of 1-3 or a" && [[ ! -s $plog ]]'
pk_tty -- 'x' install
check 'numbered: a word is refused' '[[ $code -eq 1 ]] && has "'"'"'x'"'"' is not one of 1-3 or a" && [[ ! -s $plog ]]'
pk_tty -- '3' install
check 'numbered: no packages needed: no question, no sudo' \
    '[[ $code -eq 0 ]] && ! has "[Y/n]" && ! plogged "sudo -v" && plogged "z install yes=unset"'
pk_tty -- '2' pull
check 'numbered: bare pull chooses too, and asks no package question' \
    '[[ $code -eq 0 ]] && has "Which directories should pull run in?" && ! has "[Y/n]" && plogged "y pull yes=1" && ! grep -q "^x " "$plog"'

# --- bare install / pull on a terminal: the picker (a fake .cache/bin/run) ---
# The fake picker logs its arguments and prints $FAKE_PICK (or exits 1 for
# "cancel"); its run mode runs each job in turn and logs how it was called.
mkdir -p "$pk/.cache/bin"
cat >"$pk/.cache/bin/run" <<EOF
#!/usr/bin/env bash
if [[ \$1 == pick ]]; then
    shift; printf 'pick %s\n' "\$*" >>$(printf %q "$plog")
    [[ \$FAKE_PICK != cancel ]] || exit 1
    printf '%s\n' \$FAKE_PICK
    exit 0
fi
printf 'view %s\n' "\$*" >>$(printf %q "$plog")
cmd=
while (( \$# )); do
    case \$1 in -cmd) cmd=\$2; shift 2 ;; -op|-logs|-j) shift 2 ;; *) break ;; esac
done
for n in "\$@"; do bash -c "\$cmd \"\\\$1\"" run "\$n" >/dev/null 2>&1; done
EOF
chmod +x "$pk/.cache/bin/run"
pk_tty FAKE_PICK=x -- '' install
check 'picker: gets every directory with its packages' 'plogged "pick -op install x=px1 px2 y=py z="'
check 'picker: its choice counts as the package confirmation' \
    '[[ $code -eq 0 ]] && ! has "[Y/n]" && [[ $(grep -v "^pick" "$plog" | head -1) == "sudo -v" ]]'
check 'picker: only the chosen directories run, through the status view' \
    'grep -q "^view -op install .* x$" "$plog" && plogged "x install yes=1" && ! grep -q "^y install" "$plog"'
pk_tty FAKE_PICK=cancel -- '' install
check 'picker: cancel changes nothing' '[[ $code -eq 1 ]] && has "Nothing changed." && [[ $(grep -vc "^pick" "$plog") -eq 0 ]]'
pk_tty FAKE_PICK=z -- '' install
check 'picker: no packages chosen: no sudo' '[[ $code -eq 0 ]] && ! plogged "sudo -v" && plogged "z install yes=unset"'
pk_tty FAKE_PICK=$'x y' -- '' pull
check 'picker: bare pull uses it too' 'plogged "pick -op pull x=px1 px2 y=py" && plogged "x pull yes=1" && plogged "y pull yes=1"'
pk_tty FAKE_PICK=x -- 'n' install .
check 'picker: install . does not pick, and still asks' '! grep -q "^pick" "$plog" && has "Install these 3 packages? [Y/n]" && has "Nothing changed."'
rm -rf "$pk/.cache"

pk_run -- install z
check 'no packages needed: no question, no sudo' \
    '[[ $code -eq 0 ]] && ! has "needs:" && ! plogged "sudo -v" && plogged "z install yes=unset"'

tree=$more
pk_run -- install w
check '! line shows the first warn: line only' \
    '[[ $code -eq 0 ]] && has "! w " && has "warn: first warning" && ! has "second warning" && ! has "w working"'
check 'warnings stay in the log too' 'grep -q "warn: second warning" "$plogs/install-w.log"'

pk_run -- install f
check '✗ line shows the last 10 log lines' \
    '[[ $code -eq 1 ]] && has "✗ f " && has "    f line 15" && has "    f line 7" && ! has "f line 6"'
check '✗ line gives the log path' 'has "  log: $plogs/install-f.log"'
check 'summary after a failure' 'has "0/1 done in" && has "failed: f"'
tree=

# --- install order: `first` directories finish before the others ------------
mkdir -p "$ord/a" "$ord/z"
cp "$REPO/justfile" "$ord/"
mkdir -p "$ord/tools"
cp "$REPO/tools/palette.sh" "$ord/tools/"
cp "$REPO/tools/host-exclude.sh" "$ord/tools/"
printf 'install:\n    @echo a >>%q\n' "$ord/log" >"$ord/a/justfile"
printf 'first:\n    @echo marker >>%q\n\ninstall:\n    @sleep 1; echo z >>%q; exit ${ZFAIL:-0}\n' \
    "$ord/log" "$ord/log" >"$ord/z/justfile"
run_ord() { : >"$ord/log"; out=$(cd "$ord" && env XDG_STATE_HOME="$ord/state" "$@" 2>&1 </dev/null); code=$?; }
run_ord "$JUST" install .
check 'install .: a first directory finishes before the others, marker not run' \
    '[[ $code -eq 0 && $(cat "$ord/log") == $'"'"'z\na'"'"' ]]'
run_ord ZFAIL=1 "$JUST" install .
check 'install .: a failed first directory is reported, the others still run' \
    '[[ $code -eq 1 && $(cat "$ord/log") == $'"'"'z\na'"'"' ]] && has "1/1 done" && has "failed before the others: z"'
mkdir -p "$ord/.cache/bin"
# The view's last argument is the directory: z is the first one, a the rest.
printf '#!/bin/sh\nfor d; do :; done\necho "runner $d"\n[ "$d" = z ] && exit "$ZFAIL"\nexit "$RUNNER_EXIT"\n' >"$ord/.cache/bin/run"
chmod +x "$ord/.cache/bin/run"
for codes in '0 0 0' '1 0 1' '0 3 3'; do
    read -r zfail runner_exit want <<<"$codes"
    run_ord ZFAIL=$zfail RUNNER_EXIT=$runner_exit script -qec "$(printf %q "$JUST") install ." /dev/null
    check "install . in the status view: first exits $zfail, view exits $runner_exit, result $want" \
        '[[ $code -eq $want ]] && has "runner z" && has "runner a"'
done
rm -r "$ord/.cache"
run_ord "$JUST" install a
check 'named install ignores other first directories' '[[ $code -eq 0 && $(cat "$ord/log") == a ]]'

# --- edit: one named directory, streamed -----------------------------------
: >"$log"; rm -rf "$state"
run edit a
check 'edit a: streams the recipe output' '[[ $code -eq 0 ]] && has "a edit" && logged "a edit"'
run edit .
check 'edit .: refused because editing is interactive' \
    '[[ $code -eq 1 && $out == "edit takes one directory, not '"'"'.'"'"'" ]]'
run edit
check 'bare edit prints only the one-line usage' \
    '[[ $code -eq 1 && $out == "usage: just edit <dir>  (dirs: a b c d p)" ]]'
run edit c
check 'dir without edit recipe: one-line error' \
    '[[ $code -eq 1 && $out == "c has no '"'"'edit'"'"' recipe. It has: install" ]]'

# --- host exclusions -------------------------------------------------------
printf 'testhost b\n' >"$tmp/exclusions"
: >"$log"; rm -rf "$state"
runv DOTFILES_HOST=testhost -- doctor
check 'exclusions: aggregate skips excluded directory' \
    '[[ $code -eq 0 ]] && ! logged "b health" && logged "a health" && logged "d health"'
: >"$log"; rm -rf "$state"
runv DOTFILES_HOST=testhost -- install .
check 'exclusions: install aggregate skips excluded directory' \
    '[[ $code -eq 1 ]] && ! logged "b install" && logged "a install" && logged "c install" && logged "d install"'
runv DOTFILES_HOST=testhost -- doctor b
check 'exclusions: named excluded component refused' \
    '[[ $code -eq 1 ]] && ! logged "b health" && has "b is excluded on host testhost"'
runv DOTFILES_HOST=otherhost -- doctor b
check 'exclusions: other host still includes component' \
    '[[ $code -ne 0 ]] && logged "b health"'
runv DOTFILES_HOST=testhost DOTFILES_INCLUDE_EXCLUDED=1 -- doctor b
check 'exclusions: override includes excluded component' \
    '[[ $code -ne 0 ]] && logged "b health"'
runv DOTFILES_HOST=testhost -- doctor .
check 'doctor .: refused even when exclusions exist' \
    '[[ $code -eq 1 ]] && has "doctor takes one directory or no argument"'

# --- errors and help ---------------------------------------------------------
mkdir -p "$tmp/.off"
for d in a b c d p; do mv "$tmp/$d" "$tmp/.off/$d"; done
mkdir "$tmp/only"; printf 'install:\n    @true\n' >"$tmp/only/justfile"
run doctor
check 'no recipe anywhere: says so and exits 1' \
    '[[ $code -eq 1 ]] && has "no directory has a '"'"'health'"'"' recipe" && ! has "_forward"'
rm -rf "$tmp/only"
for d in a b c d p; do mv "$tmp/.off/$d" "$tmp/$d"; done

: >"$log"
run doctor a/
check 'a trailing slash dir forwards' '[[ $code -eq 0 ]] && logged "a health"'
run doctor nope
check 'unknown dir: one-line error listing dirs' \
    '[[ $code -eq 1 && $out == "no directory '"'"'nope'"'"'. Directories with a justfile: a b c d p" ]]'
run doctor plain
check 'dir without justfile: one-line error' \
    '[[ $code -eq 1 && $out == "'"'"'plain'"'"' has no justfile yet. Directories with a justfile: a b c d p" ]]'
run doctor c
check 'dir without the recipe: one-line error' \
    '[[ $code -eq 1 && $out == "c has no '"'"'health'"'"' recipe. It has: install" ]]'
run doctor b
check 'named failure: no _forward failure line' '[[ $code -ne 0 ]] && has "b health" && ! has "_forward"'
run
check 'help shows the usage line' 'has "Usage: just <recipe> [dir|.]" && has "Available recipes:"'

# --- install link preflight runs before jobs, outside logs -------------------
pre=$(mktemp -d)
trap 'rm -rf "$tmp" "$par" "$ord" "$pre"' EXIT
cp "$REPO/justfile" "$pre/"
mkdir -p "$pre/tools" "$pre/q" "$pre/r"
cp "$REPO/tools/palette.sh" "$REPO/tools/host-exclude.sh" "$pre/tools/"
prelog=$pre/calls.log
plogged() { grep -qx -- "$1" "$prelog"; }
prerun() { out=$(cd "$pre" && env XDG_STATE_HOME="$pre/state" "$JUST" "$@" 2>&1 </dev/null); code=$?; }
printf 'preflight:\n    @echo "q preflight" >>%q; echo "PROMPT Q"\n\ninstall:\n    @echo "q install links=${DOTFILES_LINKS_CONFIRMED:-unset} yes=${DOTFILES_YES:-unset}" >>%q\n' \
    "$prelog" "$prelog" >"$pre/q/justfile"
printf 'preflight:\n    @echo "PROMPT R"; exit 7\n\ninstall:\n    @echo "r install" >>%q\n' "$prelog" >"$pre/r/justfile"
prerun install q
check 'install preflight: prompt reaches the terminal before logs' \
    '[[ $code -eq 0 ]] && has "PROMPT Q" && plogged "q preflight" && plogged "q install links=1 yes=unset"'
check 'install preflight: runs before the install job' \
    '[[ $(grep -n "" "$prelog" | head -1) == *"q preflight" ]]'
: >"$prelog"
prerun install r
check 'install preflight: a refusal stops before install jobs' \
    '[[ $code -ne 0 ]] && has "PROMPT R" && ! plogged "r install"'
: >"$prelog"
prerun install .
check 'install preflight: aggregate runs all preflights before any install' \
    '[[ $code -ne 0 ]] && ! plogged "q install" && ! plogged "r install"'

# --- build preflight (no Go, old Go, old patch) -----------------------------
mkdir -p "$tmp/bin-nogo" "$tmp/bin-oldgo" "$tmp/bin-patchgo"
for b in bash awk sh; do
    ln -s "/usr/bin/$b" "$tmp/bin-nogo/$b"
    ln -s "/usr/bin/$b" "$tmp/bin-oldgo/$b"
    ln -s "/usr/bin/$b" "$tmp/bin-patchgo/$b"
done
printf '#!/bin/sh\necho "go version go1.23.0 linux/amd64"\n' >"$tmp/bin-oldgo/go"
printf '#!/bin/sh\necho "go version go1.24.1 linux/amd64"\n' >"$tmp/bin-patchgo/go"
chmod +x "$tmp/bin-oldgo/go" "$tmp/bin-patchgo/go"
nodedir=$(dirname -- "$(command -v node 2>/dev/null || printf /usr/local/bin/node)")
out=$(cd "$tmp" && env PATH="$tmp/bin-nogo:$nodedir" "$JUST" build 2>&1 </dev/null); code=$?
check 'build: missing Go explains the optional tooling and plain fallback' \
    '[[ $code -eq 1 ]] && has "Go 1.24.2+ is not on PATH" && has "plain output"'
out=$(cd "$tmp" && env PATH="$tmp/bin-oldgo:$nodedir" "$JUST" build 2>&1 </dev/null); code=$?
check 'build: old Go explains the minimum version' \
    '[[ $code -eq 1 ]] && has "Go 1.24.2+ is required (found go1.23.0)"'
out=$(cd "$tmp" && env PATH="$tmp/bin-patchgo:$nodedir" "$JUST" build 2>&1 </dev/null); code=$?
check 'build: old patch release explains the minimum version' \
    '[[ $code -eq 1 ]] && has "Go 1.24.2+ is required (found go1.24.1)"'

exit $status
