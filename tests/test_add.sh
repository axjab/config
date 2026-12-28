#!/usr/bin/env bash
# Offline tests for `just add`, in a copy of the root files.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
JUST=${JUST:-$(command -v just)} || { echo "FAIL just is not installed"; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
out= code=0

has() { grep -qF -- "$1" <<<"$out"; }
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; sed 's/^/    /' <<<"$out"; status=1; fi
}
run() {
    out=$(cd "$tmp/repo" && env HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" \
        XDG_STATE_HOME="$tmp/home/state" VISUAL=true "$JUST" "$@" 2>&1 </dev/null)
    code=$?
}
entries() { (cd "$tmp/repo" && ls -A | xargs); }

mkdir -p "$tmp/repo/tools" "$tmp/home"
cp "$REPO/justfile" "$tmp/repo/"
cp "$REPO/tools/add.sh" "$tmp/repo/tools/"
cp "$REPO/tools/palette.sh" "$tmp/repo/tools/"
cp "$REPO/tools/host-exclude.sh" "$tmp/repo/tools/"
cp -R "$REPO/_templates" "$tmp/repo/"
before=$(entries)

run add
check 'bare add prints the usage' '[[ $code -eq 1 ]] && has "usage: just add <name> <config-file>"'
run add demo
check 'add without a config file prints the usage' '[[ $code -eq 1 ]] && has "usage:"'
for name in ../evil a/b Upper .hidden -x 'a b' 'a&b'; do
    run -- add "$name" x.conf
    check "add refuses the name '$name'" '[[ $code -ne 0 ]] && has "invalid name"'
done
for file in ../x a/b .. justfile 'a&b'; do
    run add demo "$file"
    check "add refuses the config file '$file'" '[[ $code -ne 0 ]] && has "invalid config file"'
done
run add tools x.conf
check 'add refuses an existing directory' '[[ $code -ne 0 ]] && has "already exists"'
check 'refusals create nothing' '[[ $(entries) == "$before" ]]'

run add demo demo.conf
check 'add creates only a justfile' '[[ $code -eq 0 && $(ls -A "$tmp/repo/demo") == justfile ]] && has "demo/demo.conf"'
check 'add leaves no template text' '! grep -qE "COMPONENT|CONFIG_FILE|TEMPLATE" "$tmp/repo/demo/justfile"'
check 'add keeps the header and settings' \
    '[[ $(head -n1 "$tmp/repo/demo/justfile") == "# Config only: links demo.conf into ~/.config/demo/demo.conf." ]] && grep -q "^set shell" "$tmp/repo/demo/justfile"'
run add demo demo.conf
check 'add again refuses' '[[ $code -ne 0 ]] && has "already exists"'
run install demo
check 'install without a config file creates no link' '[[ $code -ne 0 && ! -L $tmp/home/.config/demo/demo.conf ]]'
echo x=1 >"$tmp/repo/demo/demo.conf"
run install demo
check 'install links the config' '[[ $code -eq 0 && $(readlink "$tmp/home/.config/demo/demo.conf") == "$tmp/repo/demo/demo.conf" ]]'
run doctor demo
check 'doctor passes' '[[ $code -eq 0 ]] && has "no problems found"'
run edit demo
check 'edit opens the config' '[[ $code -eq 0 ]] && has "no format validation is configured for $tmp/repo/demo/demo.conf"'
run uninstall demo
check 'uninstall removes the link' '[[ $code -eq 0 && ! -L $tmp/home/.config/demo/demo.conf ]]'
run new other o.conf
check 'new is an alias of add' '[[ $code -eq 0 && -f $tmp/repo/other/justfile ]]'

exit $status
