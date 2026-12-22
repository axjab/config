# Root coordinator. Each directory owns its behavior in <dir>/justfile;
# this file only forwards to them or discovers them. See docs/architecture.md.

# List recipes
help:
    @echo 'Usage: just <recipe> <dir|.>, e.g. just doctor helix'
    @just --justfile {{ quote(justfile()) }} --list

# Container engine and image for `just shell`; ENGINE=podman also works.
engine := env("ENGINE", "docker")
image := "dotfiles-test"

# Throwaway Debian 13 shell
shell:
    #!/usr/bin/env bash
    set -uo pipefail
    # Build output is shown: the first build downloads Debian and installs
    # packages, which takes minutes; later builds come from the cache.
    echo 'Building the test image (the first build takes a few minutes)...'
    {{ quote(engine) }} build -t {{ quote(image) }} tools/container || exit
    echo 'Repo is read-only at /src; sudo password: test'
    {{ quote(engine) }} run --rm -it --hostname dotfiles-test \
        -v {{ quote(justfile_directory()) }}:/src:ro {{ quote(image) }}
    # The shell's exit code is that of your last command; only 125-127 mean
    # the engine itself failed.
    code=$?
    case $code in 125|126|127) exit $code ;; esac

# How many directories `.` runs at once.
jobs := env("JOBS", "5")

# Fetch prerequisites (every dir by default)
pull dir=".": (_forward "pull" dir)

# Apply to this user (every dir by default)
install dir=".": (_forward "install" dir)

# Reverse an install
uninstall dir="": (_forward "uninstall" dir)

# Diagnose (read-only)
doctor dir="": (_forward "doctor" dir)

# Run one recipe in one directory's justfile, or with `.` in every directory
# that has it, in parallel. install first runs the directory's pull if it has
# one that has not succeeded yet through this justfile.
# Errors explain themselves, so just's own "recipe failed" line is suppressed.
[no-exit-message]
_forward op dir:
    #!/usr/bin/env bash
    set -euo pipefail
    op={{ quote(op) }} name={{ quote(dir) }} jobs={{ quote(jobs) }}
    name=${name%/}
    # A successful pull is recorded here, so install pulls only once.
    state=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles
    # Candidates are the immediate child directories that have a justfile.
    dirs() {
        local f out=
        for f in */justfile; do [[ -f $f ]] && out+=" ${f%/justfile}"; done
        echo "${out# }"
    }
    has() { [[ " $(just --justfile "$1/justfile" --summary) " == *" $2 "* ]]; }
    # One recipe in one directory; a successful pull is recorded.
    run() {
        just --justfile "$1/justfile" "$2" || return
        if [[ $2 == pull ]]; then
            mkdir -p -- "$state/$1" && touch -- "$state/$1/pulled"
        fi
    }
    # Everything op means for one directory.
    job() {
        local d=$1
        if [[ $op == install && ! -e $state/$d/pulled ]] && has "$d" pull; then
            echo "== $d: pull (not pulled yet)"
            run "$d" pull || { echo "== $d: pull FAILED"; return 1; }
        fi
        echo "== $d: $op"
        run "$d" "$op" || { echo "== $d: $op FAILED"; return 1; }
        echo "== $d: $op done"
    }

    # The argument is optional only so that a bare `just doctor` gets this
    # one-line usage instead of just's arity error plus its own usage block.
    if [[ -z $name ]]; then
        echo "usage: just $op <dir|.>  (dirs: $(dirs))" >&2
        exit 1
    fi

    if [[ $name == . ]]; then
        if [[ ! $jobs =~ ^[1-9][0-9]*$ ]]; then
            echo "JOBS must be a positive number, not '$jobs'" >&2
            exit 1
        fi
        targets=()
        for d in $(dirs); do has "$d" "$op" && targets+=("$d"); done
        if (( ${#targets[@]} == 0 )); then
            echo "no directory has a '$op' recipe" >&2
            exit 1
        fi
        # Up to $jobs directories at once. Their output interleaves; each
        # line starting with == says which directory started or finished.
        # Package-manager prompts do not overlap: every directory's apt and
        # pacman calls wait on one shared lock. Jobs get the terminal as
        # stdin explicitly (background jobs would otherwise get /dev/null).
        fails=$(mktemp -d)
        trap 'rm -rf -- "$fails"' EXIT
        exec 3<&0
        running=0
        for d in "${targets[@]}"; do
            if (( running >= jobs )); then
                wait -n || true
                running=$((running - 1))
            fi
            { job "$d" || touch -- "$fails/$d"; } <&3 &
            running=$((running + 1))
        done
        wait
        failed=$(cd "$fails" && ls)
        if [[ -n $failed ]]; then
            echo "just $op . failed in:" $failed >&2
            exit 1
        fi
        exit 0
    fi

    if [[ ! -d $name ]]; then
        echo "no directory '$name'. Directories with a justfile: $(dirs)" >&2
        exit 1
    fi
    if [[ ! -f $name/justfile ]]; then
        echo "'$name' has no justfile yet. Directories with a justfile: $(dirs)" >&2
        exit 1
    fi
    if ! has "$name" "$op"; then
        echo "$name has no '$op' recipe. It has: $(just --justfile "$name/justfile" --summary)" >&2
        exit 1
    fi
    job "$name"
