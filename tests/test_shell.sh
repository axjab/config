#!/bin/sh
# Offline tests for `just shell`. A fake container engine (ENGINE=<path>)
# logs its arguments to a file instead of running anything; FAKE_EXIT is
# the exit code of `run`, FAKE_BUILD_EXIT that of `build`.
set -u

REPO=$(cd -- "$(dirname -- "$0")/.." && pwd)
DOCKERFILE=$REPO/tools/container/Dockerfile
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
status=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/    /'; status=1; }
check() { if eval "$2"; then pass "$1"; else fail "$1"; fi; }
logged() { grep -qF -- "$1" "$log"; }

log=$tmp/engine.log
engine=$tmp/engine
cat > "$engine" <<EOF
#!/bin/sh
echo "\$*" >> "$log"
case \$1 in
    build) exit "\${FAKE_BUILD_EXIT:-0}" ;;
    run) exit "\${FAKE_EXIT:-0}" ;;
esac
EOF
chmod +x "$engine"

# Run `just shell` from the repo with the fake engine; sets out and code.
shell() {
    : > "$log"
    out=$(cd "$REPO" && env ENGINE="$engine" "$@" just shell 2>&1); code=$?
    out="$out
--- engine log:
$(cat "$log")"
}

shell
check 'ENGINE override runs the given engine' 'logged "build " && logged "run "'
check 'the image is built from tools/container' 'grep -q "^build .*-t dotfiles-test tools/container$" "$log"'
check 'the repo is mounted read-only at /src' 'logged "-v $REPO:/src:ro"'
check 'run passes --rm and -it' 'grep "^run " "$log" | grep -qF -- "--rm" && grep "^run " "$log" | grep -qF -- " -it "'
check 'run uses the built image' 'grep -q "^run .* dotfiles-test$" "$log"'
check 'build happens before run' '[ "$(cut -d" " -f1 "$log" | tr "\n" " ")" = "build run " ]'

for c in 0 1 2 130; do
    shell FAKE_EXIT=$c
    check "shell exit $c is not a failure" '[ "$code" -eq 0 ]'
done
for c in 125 126 127; do
    shell FAKE_EXIT=$c
    check "engine error $c fails just shell" '[ "$code" -ne 0 ]'
done

shell FAKE_BUILD_EXIT=1
check 'a failing build fails just shell' '[ "$code" -ne 0 ]'
check 'a failing build stops before run' '! grep -q "^run " "$log"'

# The image itself is only inspected here; building it needs an engine.
out=$(cat "$DOCKERFILE")
check 'the image is Debian 13 (trixie-slim)' 'grep -q "^FROM debian:trixie-slim$" "$DOCKERFILE"'
for pkg in just vim git ca-certificates g++; do
    check "the image installs $pkg" 'grep -A3 "apt-get install" "$DOCKERFILE" | grep -qw -- "$pkg"'
done
check 'the image creates user tester with sudo' 'grep -q "useradd .*--groups sudo tester" "$DOCKERFILE"'
check "tester's password is test" 'grep -qF "tester:test'"'"' | chpasswd" "$DOCKERFILE"'
check 'no NOPASSWD sudo' '! grep -q NOPASSWD "$DOCKERFILE"'
check 'the image pre-builds grammars into tester'"'"'s runtime directory' \
    'grep -q "hx --grammar fetch" "$DOCKERFILE" && grep -q "hx --grammar build" "$DOCKERFILE" && grep -q "/home/tester/.config/helix/runtime/grammars" "$DOCKERFILE"'
check 'grammar fetch cannot prompt for a login' 'grep -q "GIT_TERMINAL_PROMPT=0" "$DOCKERFILE"'
check 'hx is removed again, so install still installs it' 'grep -q "apt-get purge -y --autoremove hx" "$DOCKERFILE"'
check 'the shell runs as tester in /src' 'grep -q "^USER tester$" "$DOCKERFILE" && grep -q "^WORKDIR /src$" "$DOCKERFILE"'

exit $status
