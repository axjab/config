#!/usr/bin/env bash
# Offline tests for tools/connect.sh with fake curl, getent and SSH ports.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
out= code=0

has() { grep -qF -- "$1" <<<"$out"; }
check() {
    if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; sed 's/^/    /' <<<"$out"; status=1; fi
}

mkdir "$tmp/bin"
# NO_DNS, NO_HTTP and NO_SSH list the names that should fail.
cat >"$tmp/bin/getent" <<'EOS'
#!/bin/sh
case " ${NO_DNS:-} " in *" $2 "*) exit 2 ;; esac
if [ -n "${BARRIER:-}" ]; then
    : >"$BARRIER/$2"
    n=0
    while [ "$(ls -1 "$BARRIER" | wc -l)" -lt 4 ]; do
        n=$((n + 1))
        [ "$n" -gt 200 ] && exit 2
        sleep 0.01
    done
fi
echo "192.0.2.1 STREAM $2"
EOS
cat >"$tmp/bin/curl" <<'EOS'
#!/bin/sh
for url; do :; done
host=${url#https://}; host=${host%%/*}
case " ${NO_HTTP:-} " in *" $host "*) echo "curl: (28) timed out" >&2; exit 28 ;; esac
printf 404
EOS
chmod +x "$tmp/bin/"*
run() {
    out=$(env PATH="$tmp/bin:/usr/bin:/bin" "$@" bash -c '
        source "$0/tools/connect.sh"
        can_open_port() { [[ -z ${NO_SSH:-} ]]; }
        main' "$REPO" 2>&1)
    code=$?
}

run
check 'all reachable: exits 0, any HTTP status counts' \
    '[[ $code -eq 0 && $(grep -c "^ok:" <<<"$out") -eq 5 ]] && has "everything is reachable"'
check 'results keep a fixed order' \
    '[[ $(sed -n "s/^ok: \([^:]*\):.*/\1/p" <<<"$out" | xargs) == "internet alj.cx firelink majula" ]]'
check 'non-terminal output has no spinner' '[[ $code -eq 0 ]] && ! has "checking connectivity"'
mkdir -p "$tmp/barrier"
run BARRIER="$tmp/barrier"
check 'checks start together in parallel' '[[ $code -eq 0 ]] && has "everything is reachable"'
run NO_DNS=www.debian.org
check 'internet: a DNS failure is named' '[[ $code -eq 1 ]] && has "fail: internet: cannot resolve www.debian.org (DNS)"'
run NO_HTTP=alj.cx
check 'alj.cx: a connection failure gives the reason' '[[ $code -eq 1 ]] && has "fail: alj.cx:" && has "timed out"'
run NO_DNS='firelink majula'
check 'hosts: unresolved names point to Tailscale' '[[ $code -eq 1 && $(grep -c "Tailscale" <<<"$out") -eq 2 ]]'
run NO_SSH=1
check 'hosts: a closed SSH port fails' '[[ $code -eq 1 && $(grep -c "port 22 does not answer" <<<"$out") -eq 2 ]]'
check 'failure without hostdr says how to install it' 'has "just pull hostdr"'
printf '#!/bin/sh\n' >"$tmp/bin/hostdr"
chmod +x "$tmp/bin/hostdr"
run NO_SSH=1
check 'failure with hostdr says to run it' 'has "Run '"'"'hostdr'"'"'"'

mkdir -p "$tmp/barrier_tty"
cat >"$tmp/runner_tty" <<'EOS'
#!/usr/bin/env bash
source "$1/tools/connect.sh"
can_open_port() { sleep 0.2; return 0; }
main
EOS
chmod +x "$tmp/runner_tty"
run_tty() {
    local cmd
    cmd=$(printf '%q ' "$tmp/runner_tty" "$REPO")
    out=$(env PATH="$tmp/bin:/usr/bin:/bin" BARRIER="$tmp/barrier_tty" TERM=xterm \
        timeout 10 script -qec "$cmd" /dev/null 2>&1)
    code=$?
    out=${out//$'\r'/}
}
run_tty
check 'terminal: spinner shows while checks run in parallel' \
    '[[ $code -eq 0 ]] && has "checking connectivity" && has "⠋" && has "everything is reachable"'

exit $status
