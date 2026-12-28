#!/usr/bin/env bash
# Offline tests for the daemon component (fake systemctl) and the placeholders.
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
called() { grep -qxF -- "$1" "$tmp/calls"; }

# A path with a space and a percent sign must survive in the unit.
repo="$tmp/re po%1"
units=$tmp/home/.config/systemd/user
mkdir -p "$tmp/bin" "$tmp/home" "$repo/tools"
cp "$REPO/justfile" "$repo/"
cp -R "$REPO/daemon" "$repo/"
cp "$REPO/tools/planned.sh" "$repo/tools/"
cp "$REPO/tools/palette.sh" "$repo/tools/"
cp "$REPO/tools/host-exclude.sh" "$repo/tools/"
cat >"$tmp/bin/systemctl" <<'EOS'
#!/bin/sh
echo "$*" >>"$CALLS"
case "$*" in
*is-active*) [ -e "$STATE/active" ] ;;
*"enable --now"*) : >"$STATE/active" ;;
*"disable --now"*) rm -f "$STATE/active" ;;
*--property=Result*) cat "$STATE/result" 2>/dev/null || echo success ;;
*--property=ExecMainExitTimestamp*) cat "$STATE/finished" 2>/dev/null || : ;;
esac
EOS
chmod +x "$tmp/bin/systemctl"
run() {
    : >"$tmp/calls"
    out=$(cd "$repo" && env HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" \
        XDG_STATE_HOME="$tmp/home/state" CALLS="$tmp/calls" STATE="$tmp" \
        PATH="$tmp/bin:$PATH" DOTFILES_HEALTH_VERBOSE=1 "$JUST" "$@" 2>&1 </dev/null)
    code=$?
}

run daemon
check 'daemon: status by default, not installed' '[[ $code -eq 0 ]] && has "installed: no" && has "running:   no" && has "none since login"'
run daemon start
check 'start: needs an installed daemon' '[[ $code -ne 0 && ! -e $tmp/active ]] && has "just install daemon"'
run doctor daemon
check 'doctor: fails before install' '[[ $code -ne 0 ]] && has "missing or outdated"'
run install daemon
check 'install: writes both units and does not start them' \
    '[[ $code -eq 0 && -f $units/dotfiles-sync.service && -f $units/dotfiles-sync.timer && ! -e $tmp/active ]] && called "--user daemon-reload"'
check 'install: escapes the repository path' \
    'grep -qxF "ExecStart=/usr/bin/env just --justfile \"$tmp/re po%%1/justfile\" sync" "$units/dotfiles-sync.service"'
if command -v systemd-analyze >/dev/null; then
    out=$(systemd-analyze verify --user "$units/dotfiles-sync.service" "$units/dotfiles-sync.timer" 2>&1 | grep dotfiles-sync)
    check 'systemd accepts the units' '[[ -z $out ]]'
fi
run doctor daemon
check 'doctor: an installed, stopped daemon is fine' '[[ $code -eq 0 ]] && has "sync is off"'
run daemon start
check 'start: enables the timer' '[[ $code -eq 0 ]] && called "--user enable --now dotfiles-sync.timer"'
echo exit-code >"$tmp/result"
echo 'Tue 2026-12-22 10:00:00 UTC' >"$tmp/finished"
run daemon status
check 'status: shows a failed run' '[[ $code -eq 0 ]] && has "running:   yes" && has "exit-code (Tue 2026-12-22 10:00:00 UTC)"'
run doctor daemon
check 'doctor: fails after a failed run' '[[ $code -ne 0 ]] && has "the last sync failed (exit-code)"'
run daemon stop
check 'stop: disables the timer' '[[ $code -eq 0 && ! -e $tmp/active ]]'
run daemon start
run uninstall daemon
check 'uninstall: stops the timer and removes the units' '[[ $code -eq 0 && ! -e $tmp/active && -z $(ls "$units") ]]'
echo mine >"$units/dotfiles-sync.timer"
run install daemon
check 'install: refuses a foreign unit before writing' \
    '[[ $code -ne 0 && $(cat "$units/dotfiles-sync.timer") == mine && ! -e $units/dotfiles-sync.service ]]'
run uninstall daemon
check 'uninstall: leaves a foreign unit alone' '[[ $code -eq 0 && $(cat "$units/dotfiles-sync.timer") == mine ]] && has "skip: $units/dotfiles-sync.timer is not managed here"'

for name in kindle server purge upgrade cli; do
    run "$name"
    check "$name: placeholder explains itself and exits 1" \
        '[[ $code -eq 1 ]] && has "just $name is planned, not built" && grep -qx "## $name" "$REPO/docs/planned.md"'
done

exit $status
