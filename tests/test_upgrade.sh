#!/usr/bin/env bash
# Offline tests for tools/upgrade.sh with fake sudo, apt-get and pacman.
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

sys=$tmp/sys
common=$tmp/bin-common
mkdir -p "$sys" "$common" "$tmp/bin-deb" "$tmp/bin-arch" "$tmp/bin-none" "$tmp/home" "$tmp/run"
for f in /usr/bin/*; do
    case ${f##*/} in apt-get | pacman | sudo) continue ;; esac
    ln -s "$f" "$sys/${f##*/}"
done

cat >"$common/sudo" <<'EOS'
#!/bin/sh
echo "sudo $*" >>"$CALLS"
[ "$1" != -v ] || exit 0
exec "$@"
EOS
cat >"$tmp/bin-deb/apt-get" <<'EOS'
#!/bin/sh
echo "apt-get $*" >>"$CALLS"
if [ -n "${LOCK_PROBE:-}" ]; then
    if flock -n "$LOCK_PROBE" true; then
        echo "lock-free $1" >>"$CALLS"
    else
        echo "locked $1" >>"$CALLS"
    fi
fi
if [ "${FAIL_UPDATE:-}" = 1 ] && [ "$1" = update ]; then
    echo "apt-get update failed" >&2
    exit 100
fi
exit 0
EOS
cat >"$tmp/bin-arch/pacman" <<'EOS'
#!/bin/sh
echo "pacman $*" >>"$CALLS"
if [ -n "${LOCK_PROBE:-}" ]; then
    if flock -n "$LOCK_PROBE" true; then
        echo "lock-free $1" >>"$CALLS"
    else
        echo "locked $1" >>"$CALLS"
    fi
fi
exit 0
EOS
chmod +x "$common/sudo" "$tmp/bin-deb/apt-get" "$tmp/bin-arch/pacman"

run_env() { # BIN [VAR=VALUE...]
    local bin=$1
    shift
    : >"$tmp/calls"
    out=$(cd "$tmp" && env PATH="$tmp/$bin:$common:$sys" XDG_RUNTIME_DIR="$tmp/run" \
        CALLS="$tmp/calls" HOME="$tmp/home" "$@" \
        setsid -w bash "$REPO/tools/upgrade.sh" 2>&1 </dev/null)
    code=$?
}

run_tty() { # BIN ANSWER
    local bin=$1 answer=$2
    : >"$tmp/calls"
    out=$( (sleep 0.4; printf '%s\n' "$answer"; sleep 0.4) |
        (cd "$tmp" && env PATH="$tmp/$bin:$common:$sys" XDG_RUNTIME_DIR="$tmp/run" \
            CALLS="$tmp/calls" HOME="$tmp/home" \
            timeout 10 script -qec "$(printf '%q ' bash "$REPO/tools/upgrade.sh")" /dev/null) 2>&1 | tr -d '\r'
        exit "${PIPESTATUS[1]}")
    code=$?
}

run_env bin-none
check 'no manager: fails clearly' \
    '[[ $code -eq 1 ]] && has "no supported package manager (apt-get or pacman)"'

run_env bin-deb
check 'no terminal without DOTFILES_YES: refuses before sudo' \
    '[[ $code -ne 0 ]] && has "needs a terminal" && has "DOTFILES_YES=1" && [[ ! -s $tmp/calls ]]'

run_env bin-deb DOTFILES_YES=1 LOCK_PROBE="$tmp/run/dotfiles-packages.lock"
check 'apt: refreshes sudo, updates, then upgrades with -y' \
    '[[ $code -eq 0 ]] && called "sudo -v" && called "sudo apt-get update" && called "sudo apt-get upgrade -y" && ! called "sudo apt-get upgrade" && has "ok: system packages upgraded with apt-get"'
check 'apt: holds the package lock for both commands' \
    'called "locked update" && called "locked upgrade"'
update_line=$(grep -nxF -- 'sudo apt-get update' "$tmp/calls" | cut -d: -f1)
upgrade_line=$(grep -nxF -- 'sudo apt-get upgrade -y' "$tmp/calls" | cut -d: -f1)
check 'apt: update runs before upgrade' '[[ -n $update_line && -n $upgrade_line && $update_line -lt $upgrade_line ]]'
check 'apt: does not run dist-upgrade, autoremove or force' \
    '! grep -qE "autoremove|full-upgrade|dist-upgrade|--force" "$tmp/calls"'

run_env bin-deb DOTFILES_YES=1 FAIL_UPDATE=1
check 'apt: failed update stops before upgrade' \
    '[[ $code -ne 0 ]] && ! grep -q "^sudo apt-get upgrade" "$tmp/calls"'

run_env bin-arch DOTFILES_YES=1 LOCK_PROBE="$tmp/run/dotfiles-packages.lock"
check 'pacman: runs -Syu --noconfirm under the package lock' \
    '[[ $code -eq 0 ]] && called "sudo -v" && called "sudo pacman -Syu --noconfirm" && called "locked -Syu" && ! called "sudo pacman -Syu"'

run_tty bin-deb y
check 'apt interactive: asks, then upgrades without -y' \
    '[[ $code -eq 0 ]] && has "Upgrade system packages with apt-get? [y/N]" && called "sudo apt-get update" && called "sudo apt-get upgrade" && ! called "sudo apt-get upgrade -y"'

run_tty bin-deb n
check 'interactive decline: changes nothing' \
    '[[ $code -ne 0 ]] && has "Nothing changed." && [[ ! -s $tmp/calls ]]'

run_tty bin-arch y
check 'pacman interactive: asks, then runs -Syu without --noconfirm' \
    '[[ $code -eq 0 ]] && has "Upgrade system packages with pacman? [y/N]" && called "sudo pacman -Syu" && ! called "sudo pacman -Syu --noconfirm"'

: >"$tmp/calls"
out=$(cd "$REPO" && env PATH="$tmp/bin-deb:$common:$sys" XDG_RUNTIME_DIR="$tmp/run" \
    CALLS="$tmp/calls" HOME="$tmp/home" DOTFILES_YES=1 "$JUST" upgrade 2>&1)
code=$?
check 'just upgrade: root recipe runs the upgrade tool' \
    '[[ $code -eq 0 ]] && called "sudo apt-get update" && called "sudo apt-get upgrade -y" && has "ok: system packages upgraded with apt-get"'

exit $status
