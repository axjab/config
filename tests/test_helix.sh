#!/usr/bin/env bash
# Offline tests for helix/justfile, tldr/justfile, bat/justfile and the root
# forwarding recipes.
#
# Every case runs with HOME and XDG_CONFIG_HOME in a fresh temp dir, so the
# real ~/.config/helix is never touched. PATH is built from scratch: the
# system tools minus hx, sudo, apt-get, dpkg-query and pacman, plus fakes
# for those. Which package manager fakes are on PATH decides the simulated
# OS (Debian: apt-get + dpkg-query; Arch: pacman). Every fake logs its
# call to $home/calls.log; nothing is installed, downloaded or built.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=$(command -v just) || { echo "FAIL just is not installed"; exit 1; }
base=${TMPDIR:-/tmp}
tmp=$(mktemp -d "$base/test_helix.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
out= code=0

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/    /'; [[ -f ${home:-}/calls.log ]] && sed 's/^/    log: /' "$home/calls.log"; status=1; }
has() { printf '%s\n' "$out" | grep -qF -- "$1"; }
logged() { grep -qxF -- "$1" "$home/calls.log"; }
logged_re() { grep -qE -- "$1" "$home/calls.log"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }

# --- PATH: system tools without the ones that are faked ----------------------
sys=$tmp/sys
mkdir -p "$sys"
for f in /usr/bin/*; do
    case ${f##*/} in hx | tldr | bat | batcat | sudo | apt-get | dpkg-query | pacman) continue ;; esac
    ln -s "$f" "$sys/${f##*/}"
done
ln -sf "$JUST" "$sys/just"
# just may be a wrapper run by node (npm rust-just); keep that reachable.
if node=$(command -v node); then ln -sf "$node" "$sys/node"; fi

# --- fakes -------------------------------------------------------------------
# hx: runtime directories come from FAKE_RT (';'-separated), wrapped in ANSI
# color codes like real hx output. --grammar calls are logged, together with
# whether config is linked yet (install must link last).
fakes=$tmp/fakes
mkdir -p "$fakes/common" "$fakes/deb" "$fakes/arch"
cat >"$fakes/hx" <<'EOF'
#!/bin/sh
case "$1" in
--version) echo "helix 99.0 (fake)" ;;
--health) printf 'Config file: default\n\033[38;5;11mRuntime directories: %s\033[39m\nok\n' "$FAKE_RT" ;;
--grammar)
    linked=no; [ -L "$XDG_CONFIG_HOME/helix/config.toml" ] && linked=yes
    echo "hx grammar $2 (linked=$linked)" >>"$CALLS"
    stdin=tty; [ -t 0 ] || stdin=notty
    echo "hx env $2 GIT_TERMINAL_PROMPT=${GIT_TERMINAL_PROMPT:-unset} stdin=$stdin" >>"$CALLS"
    g=$XDG_CONFIG_HOME/helix/runtime/grammars
    # FAKE_FETCH / FAKE_BUILD: ok (default), partial (some fail), none (all fail).
    case $2 in
    fetch)
        # Mirror hx: create a git skeleton even when the fetch fails.
        mkdir -p "$g/sources/rust/.git"
        mode=${FAKE_FETCH:-ok}
        [ "$mode" = none ] || { mkdir -p "$g/sources/rust/src"; : >"$g/sources/rust/src/parser.c"; }
        ;;
    build) mode=${FAKE_BUILD:-ok}; [ "$mode" = none ] || { mkdir -p "$g"; : >"$g/rust.so"; } ;;
    esac
    [ "$mode" = ok ] || exit 1 ;;
*) exit 2 ;;
esac
EOF
# sudo runs its arguments, as the test user.
cat >"$fakes/common/sudo" <<'EOF'
#!/bin/sh
echo "sudo $*" >>"$CALLS"
[ "$1" != -v ] || exit 0
exec "$@"
EOF
# Installing a package records it in $FAKE_DB; installing hx/helix puts the
# fake hx on PATH (in $home/bin). FAKE_PKG_FAIL=1 makes installs fail.
cat >"$fakes/deb/dpkg-query" <<'EOF'
#!/bin/sh
pkg=$(eval echo "\${$#}")
grep -qx -- "$pkg" "$FAKE_DB" 2>/dev/null || exit 1
printf 'install ok installed'
EOF
cat >"$fakes/deb/apt-get" <<'EOF'
#!/bin/sh
echo "apt-get $*" >>"$CALLS"
if [ "$1" = remove ]; then
    # FAKE_REMOVE_FAIL=1 stands for a failed or declined removal.
    [ -z "${FAKE_REMOVE_FAIL:-}" ] || exit 1
    shift
    for p in "$@"; do
        case $p in -*) continue ;; esac
        grep -vx -- "$p" "$FAKE_DB" >"$FAKE_DB.new" || :
        mv "$FAKE_DB.new" "$FAKE_DB"
        [ "$p" != hx ] || rm -f "$HOME/bin/hx"
        [ "$p" != bat ] || rm -f "$HOME/bin/batcat"
    done
    exit 0
fi
[ "$1" = install ] || exit 100
shift
case " $* " in *" --download-only "*) exit 0 ;; esac
[ -z "${FAKE_PKG_FAIL:-}" ] || exit 100
for p in "$@"; do
    case $p in -*) continue ;; esac
    echo "$p" >>"$FAKE_DB"
    [ "$p" != hx ] || cp "$FAKE_HX" "$HOME/bin/hx"
    [ "$p" != bat ] || cp "$FAKE_BAT" "$HOME/bin/batcat"
done
EOF
cat >"$fakes/arch/pacman" <<'EOF'
#!/bin/sh
echo "pacman $*" >>"$CALLS"
case $1 in
-Q) shift; for p in "$@"; do grep -qx -- "$p" "$FAKE_DB" 2>/dev/null || exit 1; done ;;
-Sw) exit 0 ;;
-R)
    [ -z "${FAKE_REMOVE_FAIL:-}" ] || exit 1
    shift
    for p in "$@"; do
        grep -vx -- "$p" "$FAKE_DB" >"$FAKE_DB.new" || :
        mv "$FAKE_DB.new" "$FAKE_DB"
        [ "$p" != helix ] || rm -f "$HOME/bin/hx"
        [ "$p" != bat ] || rm -f "$HOME/bin/bat"
    done ;;
-S)
    [ -z "${FAKE_PKG_FAIL:-}" ] || exit 1
    shift
    for p in "$@"; do
        case $p in -*) continue ;; esac
        echo "$p" >>"$FAKE_DB"
        [ "$p" != helix ] || cp "$FAKE_HX" "$HOME/bin/hx"
        [ "$p" != bat ] || cp "$FAKE_BAT" "$HOME/bin/bat"
    done ;;
*) exit 1 ;;
esac
EOF
# bat: the package's command (batcat on Debian, bat on Arch).
printf '#!/bin/sh\necho "bat 99.0 (fake)"\n' >"$fakes/bat"
chmod +x "$fakes/hx" "$fakes/bat" "$fakes"/*/*

# fresh OS [installed...]: new HOME; sets $home, $cfg (helix config dir),
# $rt (fake package runtime) and $os. Packages listed are already installed;
# hx/helix among them puts hx on PATH.
fresh() {
    os=$1; shift
    home=$(mktemp -d "$tmp/home.XXXXXX")
    cfg=$home/.config/helix
    rt=$home/sysrt
    mkdir -p "$rt/themes" "$rt/grammars" "$home/bin"
    : >"$home/calls.log"
    : >"$home/installed"
    for p in "$@"; do
        echo "$p" >>"$home/installed"
        [[ $p != hx && $p != helix ]] || cp "$fakes/hx" "$home/bin/hx"
    done
}
debian_all() { fresh debian hx git g++ ca-certificates; }
path_for() {
    case $os in
    debian) echo "$home/bin:$fakes/common:$fakes/deb:$sys" ;;
    arch) echo "$home/bin:$fakes/common:$fakes/arch:$sys" ;;
    none) echo "$home/bin:$fakes/common:$sys" ;;
    esac
}
# run [VAR=val...] -- args: run just in the test HOME with the fakes.
run() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    out=$(env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" \
        XDG_STATE_HOME="$home/.local/state" PATH="$(path_for)" FAKE_RT="$cfg/runtime;$rt" CALLS="$home/calls.log" \
        FAKE_DB="$home/installed" FAKE_HX="$fakes/hx" FAKE_BAT="$fakes/bat" \
        DOTFILES_HEALTH_VERBOSE=1 \
        "${vars[@]}" "$JUST" "$@" 2>&1)
    code=$?
}
hj() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    run "${vars[@]}" -- --justfile "$REPO/helix/justfile" "$@"
}
no_pkg_calls() { ! logged_re '^(sudo|apt-get|pacman) '; }
no_grammar_calls() { ! logged_re '^hx grammar'; }

# --- health on a fresh HOME -------------------------------------------------
debian_all
hj -- health
check 'doctor: fresh HOME exits 1' '[[ $code -eq 1 ]]'
check 'doctor: reports no compiled grammars' 'has "fail: no compiled grammars in any runtime directory"'
check 'doctor: reports missing config.toml link' 'has "fail: $cfg/config.toml is missing"'
check 'doctor: reports missing languages.toml link' 'has "fail: $cfg/languages.toml is missing"'
check 'doctor: warns missing user runtime dir' 'has "warn: runtime directory $cfg/runtime does not exist"'
check 'doctor: strips ANSI colors from hx --health' \
    'has "ok:   runtime directory $rt (0 grammars)" && ! printf %s "$out" | grep -q $'"'"'\033'"'"''
check 'doctor: reports theme missing from runtime' 'has "fail: theme kaolin-valley-dark not found"'
check 'doctor: makes no package or grammar calls' 'no_pkg_calls && no_grammar_calls'

# --- health with the real hx (read-only) ------------------------------------
if [[ -x /usr/bin/hx ]]; then
    fresh none
    out=$(env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" \
        PATH="/usr/bin:$PATH" DOTFILES_HEALTH_VERBOSE=1 \
        "$JUST" --justfile "$REPO/helix/justfile" health 2>&1)
    code=$?
    check 'doctor (real hx): reads its runtime directories' \
        'has "runtime directory /usr/lib/hx/runtime" && [[ $code -eq 1 ]]'
fi

# --- health passing ----------------------------------------------------------
debian_all
mkdir -p "$cfg"
ln -s "$REPO/helix/config.toml" "$cfg/config.toml"
ln -s "$REPO/helix/lang.toml" "$cfg/languages.toml"
: >"$rt/grammars/rust.so"
: >"$rt/themes/kaolin-valley-dark.toml"
hj -- health
check 'doctor: links + grammar + theme exits 0' '[[ $code -eq 0 ]] && has "no problems found"'
check 'doctor: counts grammars' 'has "ok:   runtime directory $rt (1 grammars)"'
check 'doctor: finds theme' 'has "ok:   theme kaolin-valley-dark found at $rt/themes/kaolin-valley-dark.toml"'

hj HELIX_RUNTIME="$home/nope" -- health
check 'doctor: warns about missing HELIX_RUNTIME' 'has "warn: HELIX_RUNTIME=$home/nope does not exist"'

# Wrong link target is a failure.
rm "$cfg/languages.toml"
ln -s /etc/hostname "$cfg/languages.toml"
hj -- health
check 'doctor: foreign link fails' '[[ $code -eq 1 ]] && has "fail: $cfg/languages.toml exists but is not a link"'

# doctor without hx says how to get it.
fresh debian
hj -- health
check 'doctor: without hx says to run just install' \
    '[[ $code -ne 0 ]] && has "hx is not installed; run '"'"'just install'"'"'" && no_pkg_calls'

# --- Debian, hx missing ------------------------------------------------------
fresh debian
hj -- pull
check 'debian pull (no hx): downloads hx git g++ ca-certificates only' \
    '[[ $code -eq 0 ]] && logged "apt-get install --download-only hx git g++ ca-certificates" && logged "sudo apt-get install --download-only hx git g++ ca-certificates"'
check 'debian pull (no hx): installs nothing, fetches nothing' \
    '[[ ! -s $home/installed && ! -e $home/bin/hx ]] && no_grammar_calls && has "just install"'

hj -- install
check 'debian install (no hx): installs the packages through sudo, without -y' \
    '[[ $code -eq 0 ]] && logged "sudo apt-get install hx git g++ ca-certificates" && ! logged_re "^apt-get .* -y"'
check 'debian install (no hx): then fetches and builds before linking' \
    '[[ $(grep "^hx grammar" "$home/calls.log") == $'"'"'hx grammar fetch (linked=no)\nhx grammar build (linked=no)'"'"' ]]'
check 'debian install (no hx): links config.toml' '[[ $(readlink "$cfg/config.toml") == "$REPO/helix/config.toml" ]]'
check 'debian install (no hx): links languages.toml to lang.toml' '[[ $(readlink "$cfg/languages.toml") == "$REPO/helix/lang.toml" ]]'

# A failed package install leaves nothing behind.
fresh debian
hj FAKE_PKG_FAIL=1 -- install
check 'debian install: failed package install fails' '[[ $code -ne 0 ]]'
check 'debian install: failed package install leaves no links, no grammar calls' \
    '[[ ! -e $cfg/config.toml && ! -L $cfg/config.toml && ! -e $cfg/languages.toml ]] && no_grammar_calls'

# --- fetch/build never prompt, and handle partial or total failure ---------
debian_all
hj -- pull
check 'fetch: hx sees GIT_TERMINAL_PROMPT=0 and stdin not a terminal' \
    'logged "hx env fetch GIT_TERMINAL_PROMPT=0 stdin=notty"'

debian_all
hj FAKE_FETCH=partial -- pull
check 'fetch: partial failure warns and succeeds' \
    '[[ $code -eq 0 ]] && has "warn: some grammars could not be fetched"'

debian_all
hj FAKE_FETCH=none -- pull
check 'fetch: total failure fails' '[[ $code -ne 0 ]] && has "no grammar sources were fetched (offline?)"'
hj FAKE_FETCH=none -- install
check 'install: total fetch failure fails, builds nothing, makes no links' \
    '[[ $code -ne 0 ]] && has "no grammar sources were fetched" && ! logged_re "^hx grammar build" && [[ ! -e $cfg/config.toml && ! -L $cfg/config.toml && ! -e $cfg/languages.toml ]]'

debian_all
hj FAKE_BUILD=partial -- install
check 'build: partial failure warns, install still links' \
    '[[ $code -eq 0 ]] && has "warn: some grammars could not be built" && [[ -L $cfg/config.toml ]]'

debian_all
hj FAKE_BUILD=none -- install
check 'build: zero grammars built fails and makes no links' \
    '[[ $code -ne 0 ]] && has "no grammars were built" && [[ ! -e $cfg/config.toml && ! -L $cfg/config.toml ]]'

# --- Debian, everything installed -------------------------------------------
debian_all
hj -- pull
check 'debian pull (all installed): no package calls, fetches sources' \
    '[[ $code -eq 0 ]] && no_pkg_calls && logged "hx grammar fetch (linked=no)"'

debian_all
mkdir -p "$cfg/runtime/grammars/sources/rust/src"
: >"$cfg/runtime/grammars/sources/rust/src/parser.c"
hj -- install
check 'debian install (sources present): builds without fetching, no package calls' \
    '[[ $code -eq 0 ]] && no_pkg_calls && logged "hx grammar build (linked=no)" && ! logged_re "^hx grammar fetch"'
check 'debian install (sources present): links both files' '[[ -L $cfg/config.toml && -L $cfg/languages.toml ]]'
: >"$home/calls.log"
hj -- install
check 'install: idempotent' \
    '[[ $code -eq 0 ]] && no_pkg_calls && ! has "changed:"'

# Empty git skeletons are not fetched sources: fetch again before building.
debian_all
mkdir -p "$cfg/runtime/grammars/sources/rust/.git"
hj -- install
check 'debian install (git skeletons only): fetches before building' \
    '[[ $code -eq 0 ]] && [[ $(grep "^hx grammar" "$home/calls.log") == $'"'"'hx grammar fetch (linked=no)\nhx grammar build (linked=no)'"'"' ]]'

# --- Arch --------------------------------------------------------------------
fresh arch
: >"$rt/grammars/rust.so" # the Arch package ships grammars
hj -- pull
check 'arch pull (no helix): downloads helix with pacman -Sw, no fetch' \
    '[[ $code -eq 0 ]] && logged "sudo pacman -Sw --needed helix" && no_grammar_calls && ! logged_re "^apt-get"'
hj -- install
check 'arch install: installs helix with pacman -S --needed' '[[ $code -eq 0 ]] && logged "sudo pacman -S --needed helix"'
check 'arch install: package grammars mean no fetch or build' 'no_grammar_calls'
check 'arch install: links config' '[[ -L $cfg/config.toml && -L $cfg/languages.toml ]]'
: >"$home/calls.log"
hj -- pull
check 'arch pull (helix installed): no download, nothing to fetch' \
    '[[ $code -eq 0 && -z $out ]] && ! logged_re "^(sudo|pacman -S)" && no_grammar_calls'

# --- no supported package manager -------------------------------------------
fresh none
hj -- install
check 'install: no apt-get or pacman fails clearly and links nothing' \
    '[[ $code -ne 0 ]] && has "no supported package manager" && [[ ! -e $cfg/config.toml ]] && no_grammar_calls'

# --- install refuses taken targets before doing anything -------------------
fresh debian
mkdir -p "$cfg"
echo mine >"$cfg/config.toml"
hj -- install
check 'install: refuses to replace a regular file' \
    '[[ $code -ne 0 ]] && has "refusing to replace existing $cfg/config.toml" && [[ ! -L $cfg/config.toml && $(cat "$cfg/config.toml") == mine ]]'
check 'install: refusing makes no package or grammar call' '[[ ! -s $home/calls.log ]] && [[ ! -e $cfg/languages.toml ]]'

fresh debian
mkdir -p "$cfg"
ln -s /etc/hostname "$cfg/languages.toml"
hj -- install
check 'install: refuses to replace a foreign symlink' \
    '[[ $code -ne 0 ]] && has "refusing to replace existing $cfg/languages.toml" && [[ $(readlink "$cfg/languages.toml") == /etc/hostname ]]'
check 'install: refusing a symlink makes no package or grammar call' '[[ ! -s $home/calls.log ]] && [[ ! -e $cfg/config.toml ]]'

# --- uninstall -------------------------------------------------------------
debian_all
mkdir -p "$cfg/runtime/grammars"
ln -s "$REPO/helix/config.toml" "$cfg/config.toml"
echo mine >"$cfg/languages.toml"
hj -- uninstall
check 'uninstall: removes our link' '[[ $code -eq 0 && ! -e $cfg/config.toml && ! -L $cfg/config.toml ]]'
check 'uninstall: leaves other files alone' '[[ $(cat "$cfg/languages.toml") == mine ]] && has "skip: $cfg/languages.toml"'
check 'uninstall: keeps runtime grammars' '[[ -d $cfg/runtime/grammars ]]'
check 'uninstall: says grammars are kept' 'has "skip: grammars in $cfg/runtime/grammars"'
check 'uninstall: no state file still removes the editor only' \
    'logged "sudo apt-get remove hx" && [[ $(grep -c "^apt-get remove" "$home/calls.log") -eq 1 ]]'
check 'uninstall: preinstalled build tools are never removed' \
    'grep -qx git "$home/installed" && grep -qx g++ "$home/installed" && grep -qx ca-certificates "$home/installed"'
check 'uninstall: hx is gone, no warning' '[[ ! -e $home/bin/hx ]] && ! has "warn: hx is still on PATH"'

# Nothing installed: no package calls.
fresh debian
hj -- uninstall
check 'uninstall: nothing installed prints ok and makes no package call' \
    '[[ $code -eq 0 ]] && has "ok: hx is not installed" && ! logged_re "^(sudo|apt-get|pacman) "'

# hx on PATH but not from the package: warn, do not touch it.
fresh debian
cp "$fakes/hx" "$home/bin/hx"
hj -- uninstall
check 'uninstall: warns about an hx not from the package' \
    '[[ $code -eq 0 && -x $home/bin/hx ]] && has "warn: hx is still on PATH at $home/bin/hx (not from hx); remove it yourself" && ! logged_re "^sudo "'

# --- package state: install records, uninstall removes only those ----------
state() { echo "$home/.local/state/dotfiles/helix/packages"; }
# Debian with git preinstalled: install adds hx, g++, ca-certificates.
fresh debian git
hj -- install
check 'state: install records only packages it installed' \
    '[[ $code -eq 0 && $(cat "$(state)") == $(printf "%s\n" ca-certificates g++ hx) ]]'
hj -- install
check 'state: repeated install does not duplicate' \
    '[[ $code -eq 0 && $(cat "$(state)") == $(printf "%s\n" ca-certificates g++ hx) ]]'
mkdir -p "$cfg/runtime/grammars/sources/rust" && : >"$cfg/runtime/grammars/rust.so"
: >"$home/calls.log"
hj -- uninstall
rm_line=$(grep '^apt-get remove' "$home/calls.log")
check 'uninstall: removes exactly the recorded packages' \
    '[[ $code -eq 0 && $(tr " " "\n" <<<"${rm_line#apt-get remove }" | sort | tr "\n" " ") == "ca-certificates g++ hx " ]]'
check 'uninstall: removal goes through sudo without -y' 'logged_re "^sudo apt-get remove " && ! grep -q -- "-y" <<<"$rm_line"'
check 'uninstall: never removes a preinstalled build tool' '! grep -qw git <<<"$rm_line" && grep -qx git "$home/installed"'
check 'uninstall: lists the editor once' '[[ $(grep -o -w hx <<<"$rm_line" | wc -l) -eq 1 ]]'
check 'uninstall: deletes the state file' '[[ ! -e $(state) ]]'
check 'uninstall: grammars and sources survive' '[[ -f $cfg/runtime/grammars/rust.so && -d $cfg/runtime/grammars/sources/rust ]]'
check 'uninstall: removes the config links' '[[ ! -L $cfg/config.toml && ! -L $cfg/languages.toml ]]'

# A recorded package that is no longer installed is skipped.
fresh debian git
hj -- install
grep -vx g++ "$home/installed" >"$home/installed.new"; mv "$home/installed.new" "$home/installed"
: >"$home/calls.log"
hj -- uninstall
rm_line=$(grep '^apt-get remove' "$home/calls.log")
check 'uninstall: skips a recorded package no longer installed' \
    '[[ $code -eq 0 ]] && ! grep -qw "g++" <<<"$rm_line" && grep -qw hx <<<"$rm_line" && [[ ! -e $(state) ]]'

# A failed or declined removal keeps the state file and fails.
fresh debian git
hj -- install
before=$(cat "$(state)")
hj FAKE_REMOVE_FAIL=1 -- uninstall
check 'uninstall: failed removal fails and keeps the state file' \
    '[[ $code -ne 0 && -f $(state) && $(cat "$(state)") == "$before" ]]'

# Arch: pacman -R removes what install added.
fresh arch
: >"$rt/grammars/rust.so"
hj -- install
check 'state: arch install records helix' '[[ $code -eq 0 && $(cat "$(state)") == helix ]]'
: >"$home/calls.log"
hj -- uninstall
check 'uninstall: arch uses pacman -R' '[[ $code -eq 0 ]] && logged "sudo pacman -R helix" && ! logged_re "^apt-get" && [[ ! -e $(state) ]]'

# --- root forwarding -----------------------------------------------------------
debian_all
run -- --justfile "$REPO/justfile" doctor helix
root_out=$out root_code=$code
check 'root: doctor helix forwards' '[[ $code -eq 1 ]] && has "fail: no compiled grammars"'
out=$(cd "$REPO/helix" && env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" \
    PATH="$(path_for)" FAKE_RT="$cfg/runtime;$rt" CALLS="$home/calls.log" \
    FAKE_DB="$home/installed" FAKE_HX="$fakes/hx" DOTFILES_HEALTH_VERBOSE=1 "$JUST" health 2>&1)
code=$?
comp_out=$(printf '%s\n' "$out" | grep -v '^error:')
check 'root: doctor matches running inside helix/' \
    '[[ $code -eq $root_code && "$comp_out" == "$(printf "%s\n" "$root_out" | grep -v "^error:")" ]]'

debian_all
mkdir -p "$cfg/runtime/grammars/sources/x" "$cfg/themes"
: >"$cfg/themes/kaolin-valley-dark.toml"
run -- --justfile "$REPO/justfile" install helix
check 'root: install helix forwards' '[[ $code -eq 0 && -L $cfg/config.toml ]] && logged "hx grammar build (linked=no)"'
check 'root: install helix shows one line, output in the log' \
    'has "✓ helix " && ! has "changed:" && grep -q "changed: $cfg/config.toml" "$home/.local/state/dotfiles/logs/install-helix.log"'
check 'root: nothing to install means no question and no sudo' '! has "needs:" && ! logged "sudo -v"'

run -- --justfile "$REPO/justfile" doctor
check 'root: doctor runs helix doctor' 'has "ok:   helix" && ! has "not implemented"'
run -- --justfile "$REPO/justfile" doctor nope
check 'root: doctor nope is refused' '[[ $code -ne 0 ]] && has "no directory '"'"'nope'"'"'. Directories with a justfile: " && has " helix " && ! has "_forward"'
run -- --justfile "$REPO/justfile" doctor .
check 'root: doctor . is refused' '[[ $code -ne 0 ]] && has "doctor takes one directory or no argument"'
run -- --justfile "$REPO/justfile" doctor docs
check 'root: a directory without justfile is refused' '[[ $code -ne 0 ]] && has "'"'"'docs'"'"' has no justfile yet"'

# --- packages recipes and DOTFILES_YES ------------------------------------------
tj() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    run "${vars[@]}" -- --justfile "$REPO/tldr/justfile" "$@"
}
fresh debian
hj -- packages
check 'packages: debian lists every missing package' '[[ $code -eq 0 && $out == "hx git g++ ca-certificates" ]]'
debian_all
hj -- packages
check 'packages: nothing missing prints nothing' '[[ $code -eq 0 && -z $out ]]'
check 'packages: read-only' 'no_pkg_calls && no_grammar_calls'
fresh arch
hj -- packages
check 'packages: arch lists helix' '[[ $code -eq 0 && $out == helix ]]'

fresh debian
hj DOTFILES_YES=1 -- pull
check 'DOTFILES_YES=1: pull downloads with -y' 'logged "sudo apt-get install -y --download-only hx git g++ ca-certificates"'
fresh debian
hj DOTFILES_YES=1 -- install
check 'DOTFILES_YES=1: install runs apt-get -y' '[[ $code -eq 0 ]] && logged "sudo apt-get install -y hx git g++ ca-certificates"'
fresh debian
hj -- install
check 'without DOTFILES_YES: no -y' 'logged "sudo apt-get install hx git g++ ca-certificates" && ! logged_re "^apt-get .*-y"'
fresh arch
hj DOTFILES_YES=1 -- pull
check 'DOTFILES_YES=1: arch pull uses --noconfirm' 'logged "sudo pacman -Sw --needed --noconfirm helix"'
fresh arch
hj DOTFILES_YES=1 -- install
check 'DOTFILES_YES=1: arch install uses --noconfirm' 'logged "sudo pacman -S --needed --noconfirm helix"'
fresh arch
hj -- install
check 'without DOTFILES_YES: arch has no --noconfirm' 'logged "sudo pacman -S --needed helix" && ! logged_re "noconfirm"'

fresh debian
tj -- packages
check 'tldr packages: tealdeer when no tldr on PATH' '[[ $code -eq 0 && $out == tealdeer ]]'
printf '#!/bin/sh\necho "tldr $*" >>"$CALLS"\n' >"$home/bin/tldr"; chmod +x "$home/bin/tldr"
tj -- packages
check 'tldr packages: nothing when tldr is on PATH' '[[ $code -eq 0 && -z $out ]]'
fresh debian
tj DOTFILES_YES=1 -- install
check 'tldr: DOTFILES_YES=1 installs with -y' 'logged "sudo apt-get install -y tealdeer"'
fresh debian
tj DOTFILES_YES=1 -- pull
check 'tldr: DOTFILES_YES=1 pull downloads with -y' 'logged "sudo apt-get install -y --download-only tealdeer"'
fresh debian
tj -- install
check 'tldr: without DOTFILES_YES no -y' 'logged "sudo apt-get install tealdeer"'
fresh arch
tj DOTFILES_YES=1 -- install
check 'tldr: arch DOTFILES_YES=1 uses --noconfirm' 'logged "sudo pacman -S --needed --noconfirm tealdeer"'

# --- bat ---------------------------------------------------------------------
bj() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    run "${vars[@]}" -- --justfile "$REPO/bat/justfile" "$@"
}
bcfg() { echo "$home/.config/bat/config"; }
fresh debian
bj -- packages
check 'bat packages: bat when neither bat nor batcat is on PATH' '[[ $code -eq 0 && $out == bat ]] && no_pkg_calls'
cp "$fakes/bat" "$home/bin/batcat"
bj -- packages
check 'bat packages: nothing when batcat is on PATH' '[[ $code -eq 0 && -z $out ]]'
bj -- pull
check 'bat pull: nothing to download when installed' '[[ $code -eq 0 ]] && no_pkg_calls'
fresh debian
bj DOTFILES_YES=1 -- pull
check 'bat pull: downloads only, with -y' '[[ $code -eq 0 ]] && logged "sudo apt-get install -y --download-only bat" && [[ ! -e $home/bin/batcat && ! -e $(bcfg) ]]'
fresh debian
bj DOTFILES_YES=1 -- install
check 'bat install: apt-get -y bat, links config' \
    '[[ $code -eq 0 && $(readlink "$(bcfg)") == "$REPO/bat/config" ]] && logged "sudo apt-get install -y bat"'
bj -- install
check 'bat install again: no package call, link kept' '[[ $code -eq 0 && -z $out ]] && [[ $(grep -c "^apt-get install" "$home/calls.log") -eq 1 ]]'
bj -- health
check 'bat doctor after install: no problems' '[[ $code -eq 0 ]] && has "ok:   bat 99.0 (fake) at $home/bin/batcat" && has "no problems found"'
bj BAT_CONFIG_PATH=/elsewhere -- health
check 'bat doctor: BAT_CONFIG_PATH elsewhere is a problem' '[[ $code -ne 0 ]] && has "BAT_CONFIG_PATH=/elsewhere"'
bj -- uninstall
check 'bat uninstall: removes the link and the package' \
    '[[ $code -eq 0 && ! -e $(bcfg) && ! -L $(bcfg) && ! -e $home/bin/batcat ]] && logged "sudo apt-get remove bat"'
bj -- health
check 'bat doctor after uninstall: reports both problems' '[[ $code -ne 0 ]] && has "2 problem(s) found"'
fresh debian
mkdir -p "$home/.config/bat" && echo mine >"$(bcfg)"
bj -- install
check 'bat install: refuses a config it does not own, before any package call' \
    '[[ $code -ne 0 && $(cat "$(bcfg)") == mine ]] && has "refusing to replace" && no_pkg_calls'
bj -- uninstall
check 'bat uninstall: leaves a config it does not own' '[[ $code -eq 0 && $(cat "$(bcfg)") == mine ]] && has "skip:"'
fresh arch
bj DOTFILES_YES=1 -- install
check 'bat arch install: pacman --noconfirm, bat on PATH' \
    '[[ $code -eq 0 && -x $home/bin/bat ]] && logged "sudo pacman -S --needed --noconfirm bat"'

# Root: naming helix explicitly skips the [Y/n] prompt, prints the plan, runs sudo -v first, then -y.
fresh debian
mkdir -p "$cfg/themes"
: >"$cfg/themes/kaolin-valley-dark.toml"
out=$(env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" \
    PATH="$(path_for)" FAKE_RT="$cfg/runtime;$rt" CALLS="$home/calls.log" FAKE_DB="$home/installed" FAKE_HX="$fakes/hx" \
    setsid -w "$JUST" --justfile "$REPO/justfile" install helix 2>&1 </dev/null); code=$?
check 'root: named helix install prints plan and proceeds without prompt' \
    '[[ $code -eq 0 ]] && has "helix    needs: hx git g++ ca-certificates" && ! has "[Y/n]" && [[ $(head -1 "$home/calls.log") == "sudo -v" ]] && logged "sudo apt-get install -y hx git g++ ca-certificates" && has "✓ helix "'

exit $status
