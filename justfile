# Root coordinator. Each directory owns its behavior in <dir>/justfile;
# this file only forwards to them or discovers them. See docs/architecture.md.

# List recipes
help:
    #!/usr/bin/env bash
    set -euo pipefail
    usage='Usage: just <recipe> [dir|.]  (edit: one dir; bare doctor: all; bare pull/install: choose)'
    runner={{ quote(justfile_directory() / ".cache" / "bin" / "run") }}
    # The built runner formats the list to the terminal width. Skip it when
    # its sources changed since it was built: an older build has no `help`.
    if [[ -t 1 && -x $runner ]] &&
        [[ -z $(find tools/run -newer "$runner" \( -name '*.go' -o -name 'go.*' \) 2>/dev/null | head -n1) ]]; then
        just --justfile {{ quote(justfile()) }} --list --unsorted | "$runner" help -usage "$usage"
    else
        echo "$usage"
        just --justfile {{ quote(justfile()) }} --list --unsorted
    fi

# How many directories `.` runs at once.
jobs := env("JOBS", "5")

# Update this repository, then fetch prerequisites (no dir: choose)
[group('daily')]
[no-exit-message]
pull dir="":
    #!/usr/bin/env bash
    set -euo pipefail
    code=0
    # A copy without .git has nothing to update. If the update fails, the
    # components are still pulled, but the result is a failure.
    if [[ -e .git ]]; then bash tools/repo.sh pull || code=1; fi
    # A new just process, because the update may have changed this file.
    just --justfile {{ quote(justfile()) }} _forward pull {{ quote(dir) }} || code=$?
    exit "$code"

# Publish this repository's commits upstream (never commits, never forces)
[group('daily')]
[no-exit-message]
push:
    @bash tools/repo.sh push

# pull ., each component's own sync, then push (with a dir: only its sync)
[group('daily')]
[no-exit-message]
sync dir="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ quote(justfile_directory() / "tools" / "palette.sh") }}
    self={{ quote(justfile()) }} dir={{ quote(dir) }}
    excluder={{ quote(justfile_directory() / "tools" / "host-exclude.sh") }}
    if [[ -n $dir && $dir != . ]]; then
        exec just --justfile "$self" _forward sync "$dir"
    fi
    code=0
    just --justfile "$self" pull . || code=1
    # One at a time: a component may ask for a passphrase.
    for f in */justfile; do
        d=${f%/justfile}
        if bash "$excluder" check "$d"; then continue; fi
        if [[ " $(just --justfile "$f" --summary) " != *' sync '* ]]; then continue; fi
        status note "$d: sync"
        if ! just --justfile "$self" _job sync "$d"; then
            status_err fail "$d: sync failed"
            code=1
        fi
    done
    just --justfile "$self" push || code=1
    exit "$code"

# Apply to this user (no dir: choose)
[group('components')]
install dir="": (_forward "install" dir)

# Reverse an install
[group('components')]
uninstall dir="": (_forward "uninstall" dir)

# Diagnose (read-only): all components, or one; components expose this as `health`
[group('components')]
doctor dir="": (_forward "health" dir)
# Alias for `doctor`
alias health := doctor

# Edit one component's config (some have several files), then offer to commit
[group('components')]
[no-exit-message]
edit dir="" file="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -e .git ]]; then exec bash tools/edit.sh {{ quote(dir) }} {{ quote(file) }}; fi
    exec just --justfile {{ quote(justfile()) }} _forward edit {{ quote(dir) }} {{ quote(file) }}

# Check the internet, alj.cx, firelink and majula (read-only)
connect:
    @bash {{ quote(justfile_directory() / "tools" / "connect.sh") }}

# Upgrade installed OS packages with apt-get or pacman (asks first)
[no-exit-message]
upgrade:
    @bash {{ quote(justfile_directory() / "tools" / "upgrade.sh") }}

alias new := add

# Create a config-only component from the template
[group('components')]
add name="" config_file="":
    @bash {{ quote(justfile_directory() / "tools" / "add.sh") }} {{ quote(name) }} {{ quote(config_file) }}

# Uninstall a component, archive it in zzz/ and delete it (asks first)
[group('components')]
rm name="":
    @bash {{ quote(justfile_directory() / "tools" / "rm.sh") }} {{ quote(name) }}

# Background sync: status, start or stop (draft; set up by `install daemon`)
[no-exit-message]
daemon action="status":
    @just --justfile daemon/justfile {{ quote(action) }}

# Placeholders for commands that are not built yet; see docs/planned.md.

# Enroll and bootstrap this host
[group('planned, not built')]
[no-exit-message]
kindle:
    @bash tools/planned.sh kindle

# Provision a server
[group('planned, not built')]
[no-exit-message]
server:
    @bash tools/planned.sh server

# Remove what uninstall keeps
[group('planned, not built')]
[no-exit-message]
purge dir="":
    @bash tools/planned.sh purge

# Standalone command that works without this checkout
[group('planned, not built')]
[no-exit-message]
cli:
    @bash tools/planned.sh cli

# tools/run is the terminal interface for help, pull and install, built into
# the gitignored .cache/bin. The first build downloads its Charm v2 modules.

# Build the terminal views and width-aware help (needs Go 1.24.2+)
build:
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ quote(justfile_directory() / "tools" / "palette.sh") }}
    if ! command -v go >/dev/null 2>&1; then
        status_err fail "Go 1.24.2+ is not on PATH."
        status_err note "tools/run is optional; pull, install and help use plain output without it."
        exit 1
    fi
    version=$(go version | awk '{print $3}')
    if [[ $version =~ ^go([0-9]+)\.([0-9]+)(\.([0-9]+))? ]]; then
        major=${BASH_REMATCH[1]} minor=${BASH_REMATCH[2]} patch=${BASH_REMATCH[4]:-0}
        if (( major < 1 || (major == 1 && (minor < 24 || (minor == 24 && patch < 2))) )); then
            status_err fail "Go 1.24.2+ is required (found $version)."
            status_err note "tools/run is optional; pull, install and help use plain output without it."
            exit 1
        fi
    else
        status_err fail "could not determine Go version from '$version'."
        exit 1
    fi
    cd {{ quote(justfile_directory() / "tools" / "run") }}
    CGO_ENABLED=0 GOTOOLCHAIN=local go build -trimpath -o ../../.cache/bin/run .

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

# Run one recipe in one directory's justfile, or with `.` in every directory
# that has it, in parallel. edit (with a directory) forwards to that
# component; it never aggregates because editing is interactive.
#
# pull and install with no directory let you choose directories (all, or
# some) in a picker that also lists the packages each would add. Before
# running, they list every package the directories need (their `packages`
# recipes); `install .` (and bare `install` via the numbered prompt) asks
# once unless the picker already confirmed them, while naming a single
# directory skips the question since the command is explicit. pull only
# downloads and does not ask. Then `sudo -v` runs once, the jobs run with
# DOTFILES_YES=1, and their output goes to one log file each.
# Errors explain themselves, so just's own "recipe failed" line is suppressed.
[no-exit-message]
_forward op dir arg="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ quote(justfile_directory() / "tools" / "palette.sh") }}
    op={{ quote(op) }} name={{ quote(dir) }} jobs={{ quote(jobs) }}
    self={{ quote(justfile()) }}
    excluder={{ quote(justfile_directory() / "tools" / "host-exclude.sh") }}
    host=$(bash "$excluder" host)
    excluded=()
    mapfile -t excluded < <(bash "$excluder" list)
    is_excluded() {
        local component=$1 item
        for item in "${excluded[@]}"; do
            if [[ $item == "$component" ]]; then
                return 0
            fi
        done
        return 1
    }
    display=$op
    if [[ $op == health ]]; then
        display=doctor
    fi
    name=${name%/}
    logs=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/logs
    # Candidates are the immediate child directories that have a justfile.
    dirs() {
        local f out= d
        for f in */justfile; do
            if [[ -f $f ]]; then
                d=${f%/justfile}
                if ! is_excluded "$d"; then
                    out+=" $d"
                fi
            fi
        done
        echo "${out# }"
    }
    has() { [[ " $(just --justfile "$1/justfile" --summary) " == *" $2 "* ]]; }

    # Bare doctor checks every directory; bare pull/install choose on a
    # terminal; other ops without a directory print one-line usage instead of
    # just's arity error plus its own usage block.
    explicit=$name
    pick=
    if [[ -z $name ]]; then
        if [[ $op == health ]]; then
            name=.
        elif [[ $op != pull && $op != install ]]; then
            scope='<dir|.>'
            [[ $op == edit ]] && scope='<dir>'
            echo "usage: just $display $scope  (dirs: $(dirs))" >&2
            exit 1
        else
            # No directory: choose from all of them (below), when there is a
            # terminal to ask on; otherwise the same as `.`.
            pick=1 name=.
        fi
    fi
    # Editing is interactive; only forward to one named component.
    if [[ $op == edit && $name == . ]]; then
        echo "edit takes one directory, not '.'" >&2
        exit 1
    fi
    # `doctor` already checks every directory without a dot.
    if [[ $op == health && $explicit == . ]]; then
        echo "doctor takes one directory or no argument, not '.'" >&2
        exit 1
    fi
    if [[ ! $jobs =~ ^[1-9][0-9]*$ ]]; then
        echo "JOBS must be a positive number, not '$jobs'" >&2
        exit 1
    fi

    targets=()
    if [[ $name == . ]]; then
        for d in $(dirs); do has "$d" "$op" && targets+=("$d"); done
        if (( ${#targets[@]} == 0 )); then
            echo "no directory has a '$op' recipe" >&2
            exit 1
        fi
    else
        if [[ ! -d $name ]]; then
            echo "no directory '$name'. Directories with a justfile: $(dirs)" >&2
            exit 1
        fi
        if [[ ! -f $name/justfile ]]; then
            echo "'$name' has no justfile yet. Directories with a justfile: $(dirs)" >&2
            exit 1
        fi
        if is_excluded "$name"; then
            echo "$name is excluded on host $host (see exclusions); set DOTFILES_INCLUDE_EXCLUDED=1 to override" >&2
            exit 1
        fi
        if ! has "$name" "$op"; then
            echo "$name has no '$op' recipe. It has: $(just --justfile "$name/justfile" --summary)" >&2
            exit 1
        fi
        targets=("$name")
    fi

    # health and uninstall stream their output when plain output is needed;
    # on a terminal the report view takes over, and a single named component
    # renders its own report.
    if [[ $op != pull && $op != install ]]; then
        runner={{ quote(justfile_directory() / ".cache" / "bin" / "run") }}
        if [[ -t 1 && -x $runner ]]; then
            if [[ -n $(find tools/run -newer "$runner" \( -name '*.go' -o -name 'go.*' \) 2>/dev/null | head -n1) ]]; then
                status note "tools/run changed since it was built; run 'just build' to update it"
            fi
            if (( ${#targets[@]} == 1 )); then
                exec just --justfile "$self" _job "$op" "${targets[0]}" {{ quote(arg) }}
            fi
            code=0
            "$runner" -op "$op" -logs "$logs" -j "$jobs" \
                -cmd "DOTFILES_UI_PLAIN=1 just --justfile $(printf %q "$self") _job $(printf %q "$op")" "${targets[@]}" || code=$?
            exit "$code"
        fi
        if (( ${#targets[@]} == 1 )); then
            exec just --justfile "$self" _job "$op" "${targets[0]}" {{ quote(arg) }}
        fi
        fails=$(mktemp -d)
        trap 'rm -rf -- "$fails"' EXIT
        exec 3<&0
        running=0
        for d in "${targets[@]}"; do
            if (( running >= jobs )); then wait -n || true; running=$((running - 1)); fi
            { just --justfile "$self" _job "$op" "$d" || touch -- "$fails/$d"; } <&3 &
            running=$((running + 1))
        done
        wait
        failed=$(cd "$fails" && ls)
        if [[ -n $failed ]]; then
            target=$display
            [[ $op == health ]] || target="$display ."
            echo "just $target failed in:" $failed >&2
            exit 1
        fi
        exit 0
    fi

    runner={{ quote(justfile_directory() / ".cache" / "bin" / "run") }}
    declare -A needs=()
    for d in "${targets[@]}"; do
        if has "$d" packages; then needs[$d]=$(just --justfile "$d/justfile" packages); fi
    done

    # Choose directories: the picker when built, else a numbered prompt.
    confirmed=
    if [[ -n $pick ]] && { exec 4</dev/tty; } 2>/dev/null; then
        if [[ -x $runner ]]; then
            args=()
            for d in "${targets[@]}"; do args+=("$d=${needs[$d]:-}"); done
            if ! chosen=$("$runner" pick -op "$op" "${args[@]}"); then
                status note "Nothing changed."
                exit 1
            fi
            mapfile -t targets <<<"$chosen"
            confirmed=1
        else
            echo "Which directories should $op run in?"
            i=0
            for d in "${targets[@]}"; do
                i=$((i + 1))
                printf '  %d) %-8s %s\n' "$i" "$d" "${needs[$d]:+needs ${needs[$d]}}"
            done
            echo "  a) all"
            read -r -u 4 -p "Numbers separated by spaces, or a for all (empty cancels): " answer
            if [[ -z $answer ]]; then
                status note "Nothing changed."
                exit 1
            fi
            if [[ $answer != [aA] ]]; then
                picked=()
                for n in $answer; do
                    if [[ ! $n =~ ^[0-9]+$ ]] || (( n < 1 || n > ${#targets[@]} )); then
                        echo "'$n' is not one of 1-${#targets[@]} or a" >&2
                        exit 1
                    fi
                    picked+=("${targets[n - 1]}")
                done
                targets=("${picked[@]}")
            fi
        fi
        exec 4<&-
    fi

    # Every package the chosen directories need: install asks once when
    # multiple/unspecified directories were selected (unless the picker
    # showed and confirmed them); a named single directory skips the prompt.
    # pull only downloads, so it lists them without asking.
    plan=() total=0
    for d in "${targets[@]}"; do
        pkgs=${needs[$d]:-}
        [[ -n $pkgs ]] || continue
        plan+=("$(printf '%-8s needs: %s' "$d" "$pkgs")")
        total=$((total + $(wc -w <<<"$pkgs")))
    done
    if (( total )); then
        [[ -n $confirmed ]] || printf '%s\n' "${plan[@]}"
        if [[ $op == install && $name == . && -z $confirmed && ${DOTFILES_YES:-} != 1 ]]; then
            q="Install these $total packages?"
            if ! { exec 4</dev/tty; } 2>/dev/null; then
                echo "$q No terminal to ask on; rerun with DOTFILES_YES=1 to agree in advance." >&2
                exit 1
            fi
            read -r -u 4 -p "$q [Y/n] " answer
            exec 4<&-
            if [[ $answer == [nN]* ]]; then
                status note "Nothing changed."
                exit 1
            fi
        fi
        sudo -v
    fi

    # Confirm link conflicts while the terminal is free, before the status
    # view or logs take over; the install run itself then skips the prompt.
    if [[ $op == install ]]; then
        preflight_done=
        for d in "${targets[@]}"; do
            if just --justfile "$d/justfile" --show preflight >/dev/null 2>&1; then
                just --justfile "$d/justfile" preflight || exit 1
                preflight_done=1
            fi
        done
        if [[ -n $preflight_done ]]; then
            export DOTFILES_LINKS_CONFIRMED=1
        fi
    fi
    if (( total )); then
        export DOTFILES_YES=1
    fi

    early=
    require_early() {
        if [[ -n $early ]]; then
            status_err fail "failed before the others:$early"
            exit 1
        fi
    }

    # A directory with a `first` recipe provides something the others install
    # from (apt adds repositories), so it finishes before the rest start.
    if [[ $op == install ]] && (( ${#targets[@]} > 1 )); then
        # If it fails, the others still run: most do not depend on it.
        rest=()
        for d in "${targets[@]}"; do
            if has "$d" first; then
                if ! just --justfile "$self" install "$d"; then
                    early+=" $d"
                    status_err fail "$d failed; continuing, but directories that depend on it may fail too"
                fi
            else
                rest+=("$d")
            fi
        done
        if (( ${#rest[@]} == 0 )); then
            require_early
            exit 0
        fi
        targets=("${rest[@]}")
    fi

    # On a terminal, the live status view (tools/run) takes over when built.
    if [[ -t 1 && -x $runner ]]; then
        if [[ -n $(find tools/run -newer "$runner" \( -name '*.go' -o -name 'go.*' \) 2>/dev/null | head -n1) ]]; then
            status note "tools/run changed since it was built; run 'just build' to update it"
        fi
        code=0
        "$runner" -op "$op" -logs "$logs" -j "$jobs" \
            -cmd "DOTFILES_UI_PLAIN=1 just --justfile $(printf %q "$self") _job $(printf %q "$op")" "${targets[@]}" || code=$?
        require_early
        exit "$code"
    fi

    # Otherwise each directory's output goes to its own log and the terminal
    # gets one line per finished directory.
    mkdir -p -- "$logs"
    took() { if (( $1 >= 60 )); then printf '%dm%02ds' $(($1 / 60)) $(($1 % 60)); else printf '%ds' "$1"; fi; }
    nameW=0
    for d in "${targets[@]}"; do
        if (( ${#d} > nameW )); then nameW=${#d}; fi
    done
    opW=${#op}
    unit() {
        local d=$1 log="$logs/$op-$1.log" t0=$SECONDS out warns
        if just --justfile "$self" _job "$op" "$d" >"$log" 2>&1 </dev/null; then
            warns=$(grep -c '^warn:' "$log" || true)
            if (( warns )); then
                out="$(paint warn '!') $(printf '%-*s %-*s %s' "$nameW" "$d" "$opW" "$op" "$(took $((SECONDS - t0)))")  $(grep -m1 '^warn:' "$log")"
            else
                out="$(paint ok '✓') $(printf '%-*s %-*s %s' "$nameW" "$d" "$opW" "$op" "$(took $((SECONDS - t0)))")"
            fi
            printf '%s\n' "$out"
        else
            out="$(paint fail '✗') $(printf '%-*s %-*s failed after %s' "$nameW" "$d" "$opW" "$op" "$(took $((SECONDS - t0)))")"
            printf '%s\n%s\n  log: %s\n' "$out" "$(tail -n 10 "$log" | sed 's/^/    /')" "$log"
            return 1
        fi
    }
    status note "Running $op in: ${targets[*]} (logs: $logs)"
    if [[ -t 1 ]]; then
        status note "(run 'just build' once for a live status view)"
    fi
    t0=$SECONDS
    fails=$(mktemp -d)
    trap 'rm -rf -- "$fails"' EXIT
    running=0
    for d in "${targets[@]}"; do
        if (( running >= jobs )); then wait -n || true; running=$((running - 1)); fi
        { unit "$d" || touch -- "$fails/$d"; } &
        running=$((running + 1))
    done
    wait
    failed=$(cd "$fails" && ls)
    n=${#targets[@]}
    if [[ -n $failed ]]; then
        # shellcheck disable=SC2086
        status_err fail "$(( n - $(wc -w <<<"$failed") ))/$n done in $(took $((SECONDS - t0))); failed:" $failed
        require_early
        exit 1
    fi
    status ok "$n/$n done in $(took $((SECONDS - t0)))"
    require_early

# Everything op means for one directory: install first runs the directory's
# pull if it has one that has not succeeded yet through this justfile.
[no-exit-message]
_job op dir arg="":
    #!/usr/bin/env bash
    set -euo pipefail
    source {{ quote(justfile_directory() / "tools" / "palette.sh") }}
    op={{ quote(op) }} d={{ quote(dir) }} arg={{ quote(arg) }}
    # A successful pull is recorded here, so install pulls only once.
    state=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles
    has() { [[ " $(just --justfile "$1/justfile" --summary) " == *" $2 "* ]]; }
    run() {
        just --justfile "$d/justfile" "$1" ${arg:+"$arg"} || return
        if [[ $1 == pull ]]; then
            mkdir -p -- "$state/$d" && touch -- "$state/$d/pulled"
        fi
    }
    if [[ $op == install && ! -e $state/$d/pulled ]] && has "$d" pull; then
        status note "$d: pull (not pulled yet)"
        run pull || { status_err fail "$d: pull failed"; exit 1; }
    fi
    run "$op"
    if [[ $op == install ]] && has "$d" health; then
        run health || { status_err fail "$d: health failed after install"; exit 1; }
    fi
