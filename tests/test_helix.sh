#!/usr/bin/env bash
# Offline tests for helix/justfile and the root forwarding recipes.
#
# Every case runs with HOME and XDG_CONFIG_HOME in a fresh temp dir, so the
# real ~/.config/helix is never touched. A fake `hx` first on PATH answers
# --version and --health and logs --grammar calls instead of using the
# network. Nothing here fetches or builds grammars.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=$(command -v just) || { echo "FAIL just is not installed"; exit 1; }
base=${TMPDIR:-/tmp}
tmp=$(mktemp -d "$base/test_helix.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
out= code=0

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/    /'; status=1; }
has() { printf '%s\n' "$out" | grep -qF -- "$1"; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }

# Fake hx: runtime directories come from FAKE_RT (';'-separated). The line
# is wrapped in ANSI color codes, like real hx output, to test stripping.
fakebin=$tmp/fakebin
mkdir -p "$fakebin"
cat >"$fakebin/hx" <<'EOF'
#!/bin/sh
case "$1" in
--version) echo "helix 99.0 (fake)" ;;
--health) printf 'Config file: default\n\033[38;5;11mRuntime directories: %s\033[39m\nok\n' "$FAKE_RT" ;;
--grammar) echo "grammar $2" >>"$HX_LOG" ;;
*) exit 2 ;;
esac
EOF
chmod +x "$fakebin/hx"

# A PATH with everything in /usr/bin except hx (/bin is /usr/bin here).
nohx=$tmp/nohx
mkdir -p "$nohx"
for f in /usr/bin/*; do
    [[ ${f##*/} == hx ]] || ln -s "$f" "$nohx/${f##*/}"
done
ln -sf "$JUST" "$nohx/just"
# just may be a wrapper run by node (npm rust-just); keep that reachable.
if node=$(command -v node); then ln -sf "$node" "$nohx/node"; fi

# fresh: new HOME; sets $home, $cfg (helix config dir), $rt (fake runtime).
fresh() {
    home=$(mktemp -d "$tmp/home.XXXXXX")
    cfg=$home/.config/helix
    rt=$home/sysrt
    mkdir -p "$rt/themes" "$rt/grammars"
    : >"$home/hx.log"
}
# run [VAR=val...] -- args: run just with the fake hx and the test HOME.
run() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    out=$(env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" \
        PATH="$fakebin:$PATH" FAKE_RT="$cfg/runtime;$rt" HX_LOG="$home/hx.log" \
        "${vars[@]}" "$JUST" "$@" 2>&1)
    code=$?
}
hj() {
    local -a vars=()
    while [[ $1 != -- ]]; do vars+=("$1"); shift; done
    shift
    run "${vars[@]}" -- --justfile "$REPO/helix/justfile" "$@"
}

# --- doctor on a fresh HOME -------------------------------------------------
fresh
hj -- doctor
check 'doctor: fresh HOME exits 1' '[[ $code -eq 1 ]]'
check 'doctor: reports no compiled grammars' 'has "FAIL: no compiled grammars in any runtime directory"'
check 'doctor: reports missing config.toml link' 'has "FAIL: $cfg/config.toml is missing"'
check 'doctor: reports missing languages.toml link' 'has "FAIL: $cfg/languages.toml is missing"'
check 'doctor: warns missing user runtime dir' 'has "warn: runtime directory $cfg/runtime does not exist"'
check 'doctor: strips ANSI colors from hx --health' \
    'has "ok:   runtime directory $rt (0 grammars)" && ! printf %s "$out" | grep -q $'"'"'\033'"'"''
check 'doctor: reports theme missing from runtime' 'has "FAIL: theme kaolin-valley-dark not found"'

# --- doctor with the real hx (read-only) ------------------------------------
if [[ -x /usr/bin/hx ]]; then
    fresh
    out=$(env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" \
        PATH="/usr/bin:$PATH" "$JUST" --justfile "$REPO/helix/justfile" doctor 2>&1)
    code=$?
    check 'doctor (real hx): reads its runtime directories' \
        'has "runtime directory /usr/lib/hx/runtime" && [[ $code -eq 1 ]]'
fi

# --- doctor passing ----------------------------------------------------------
fresh
mkdir -p "$cfg"
ln -s "$REPO/helix/config.toml" "$cfg/config.toml"
ln -s "$REPO/helix/lang.toml" "$cfg/languages.toml"
: >"$rt/grammars/rust.so"
: >"$rt/themes/kaolin-valley-dark.toml"
hj -- doctor
check 'doctor: links + grammar + theme exits 0' '[[ $code -eq 0 ]] && has "no problems found"'
check 'doctor: counts grammars' 'has "ok:   runtime directory $rt (1 grammars)"'
check 'doctor: finds theme' 'has "ok:   theme kaolin-valley-dark found at $rt/themes/kaolin-valley-dark.toml"'

hj HELIX_RUNTIME="$home/nope" -- doctor
check 'doctor: warns about missing HELIX_RUNTIME' 'has "warn: HELIX_RUNTIME=$home/nope does not exist"'

# Wrong link target is a failure.
rm "$cfg/languages.toml"
ln -s /etc/hostname "$cfg/languages.toml"
hj -- doctor
check 'doctor: foreign link fails' '[[ $code -eq 1 ]] && has "FAIL: $cfg/languages.toml exists but is not a link"'

# --- install ---------------------------------------------------------------
fresh
hj -- install
check 'install: without sources fails with run just pull first' \
    '[[ $code -ne 0 ]] && has "run '"'"'just pull'"'"' first"'
check 'install: no links without sources' '[[ ! -e $cfg/config.toml && ! -e $cfg/languages.toml ]]'
check 'install: no build without sources' '! grep -q "grammar build" "$home/hx.log"'

mkdir -p "$cfg/runtime/grammars/sources/rust"
hj -- install
check 'install: links config.toml' '[[ $(readlink "$cfg/config.toml") == "$REPO/helix/config.toml" ]]'
check 'install: links languages.toml to lang.toml' '[[ $(readlink "$cfg/languages.toml") == "$REPO/helix/lang.toml" ]]'
hj -- install
check 'install: idempotent and builds when sources exist' \
    '[[ $code -eq 0 ]] && has "ok: $cfg/config.toml already links" && grep -qx "grammar build" "$home/hx.log"'

fresh
mkdir -p "$cfg"
echo mine >"$cfg/config.toml"
mkdir -p "$cfg/runtime/grammars/sources/x"
hj -- install
check 'install: refuses to replace a regular file' \
    '[[ $code -ne 0 ]] && has "refusing to replace existing $cfg/config.toml" && [[ ! -L $cfg/config.toml && $(cat "$cfg/config.toml") == mine ]]'

fresh
mkdir -p "$cfg"
ln -s /etc/hostname "$cfg/languages.toml"
mkdir -p "$cfg/runtime/grammars/sources/x"
hj -- install
check 'install: refuses to replace a foreign symlink' \
    '[[ $code -ne 0 ]] && has "refusing to replace existing $cfg/languages.toml" && [[ $(readlink "$cfg/languages.toml") == /etc/hostname ]]'
check 'install: no build after refusing' '! grep -q "grammar build" "$home/hx.log"'

# --- pull ------------------------------------------------------------------
fresh
hj -- pull
check 'pull: calls hx --grammar fetch only' '[[ $code -eq 0 ]] && [[ $(cat "$home/hx.log") == "grammar fetch" ]]'

# --- uninstall -------------------------------------------------------------
fresh
mkdir -p "$cfg/runtime/grammars"
ln -s "$REPO/helix/config.toml" "$cfg/config.toml"
echo mine >"$cfg/languages.toml"
hj -- uninstall
check 'uninstall: removes our link' '[[ $code -eq 0 && ! -e $cfg/config.toml && ! -L $cfg/config.toml ]]'
check 'uninstall: leaves other files alone' '[[ $(cat "$cfg/languages.toml") == mine ]] && has "left alone: $cfg/languages.toml"'
check 'uninstall: keeps runtime grammars' '[[ -d $cfg/runtime/grammars ]]'

# --- hx not on PATH ------------------------------------------------------------
fresh
for r in pull install doctor; do
    out=$(env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" PATH="$nohx" \
        "$JUST" --justfile "$REPO/helix/justfile" "$r" 2>&1)
    code=$?
    check "$r: fails clearly without hx" '[[ $code -ne 0 ]] && has "hx is not on PATH"'
done
check 'install: no links made without hx' '[[ ! -e $cfg/config.toml ]]'

# --- root forwarding -----------------------------------------------------------
fresh
run -- --justfile "$REPO/justfile" doctor helix
root_out=$out root_code=$code
check 'root: doctor helix forwards' '[[ $code -eq 1 ]] && has "FAIL: no compiled grammars"'
out=$(cd "$REPO/helix" && env -u HELIX_RUNTIME HOME="$home" XDG_CONFIG_HOME="$home/.config" \
    PATH="$fakebin:$PATH" FAKE_RT="$cfg/runtime;$rt" "$JUST" doctor 2>&1)
code=$?
comp_out=$(printf '%s\n' "$out" | grep -v '^error:')
check 'root: doctor matches running inside helix/' \
    '[[ $code -eq $root_code && "$comp_out" == "$(printf "%s\n" "$root_out" | grep -v "^error:")" ]]'

fresh
mkdir -p "$cfg/runtime/grammars/sources/x"
run -- --justfile "$REPO/justfile" install helix
check 'root: install helix forwards' '[[ $code -eq 0 && -L $cfg/config.toml ]] && grep -qx "grammar build" "$home/hx.log"'

run -- --justfile "$REPO/justfile" doctor .
check 'root: doctor . is refused' '[[ $code -ne 0 ]] && has "just doctor . (every component) is not implemented yet"'
run -- --justfile "$REPO/justfile" doctor nope
check 'root: doctor nope is refused' '[[ $code -ne 0 ]] && has "no component named '"'"'nope'"'"'. Components: helix" && ! has "_forward"'
run -- --justfile "$REPO/justfile" doctor
check 'root: bare doctor prints only a usage line' '[[ $code -ne 0 && $out == "usage: just doctor <component>  (components: helix)" ]]'
run -- --justfile "$REPO/justfile" doctor bash
check 'root: a folder without justfile is not a component yet' '[[ $code -ne 0 ]] && has "'"'"'bash'"'"' is not a component yet"'

exit $status
