# Root coordinator. Each directory owns its behavior in <dir>/justfile;
# this file only forwards to them or discovers them. See docs/architecture.md.

# List recipes
help:
    @echo 'Usage: just <recipe> [dir], e.g. just doctor helix'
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

# Fetch prerequisites
pull dir="": (_forward "pull" dir)

# Apply to this user
install dir="": (_forward "install" dir)

# Reverse an install
uninstall dir="": (_forward "uninstall" dir)

# Diagnose (read-only)
doctor dir="": (_forward "doctor" dir)

# Run one recipe in one directory's justfile. Aggregate (`.`) is not implemented yet.
# Errors explain themselves, so just's own "recipe failed" line is suppressed.
[no-exit-message]
_forward op dir:
    #!/usr/bin/env bash
    set -euo pipefail
    op={{ quote(op) }} name={{ quote(dir) }}
    name=${name%/}
    # Candidates are the immediate child directories that have a justfile.
    dirs() {
        local f out=
        for f in */justfile; do [[ -f $f ]] && out+=" ${f%/justfile}"; done
        echo "${out# }"
    }
    # The argument is optional only so that a bare `just pull` gets this
    # one-line usage instead of just's arity error plus its own usage block.
    if [[ -z $name ]]; then
        echo "usage: just $op <dir>  (dirs: $(dirs))" >&2
        exit 1
    fi
    if [[ $name == . ]]; then
        echo "just $op . (every directory) is not implemented yet; name one: $(dirs)" >&2
        exit 1
    fi
    if [[ ! -d $name ]]; then
        echo "no directory '$name'. Directories with a justfile: $(dirs)" >&2
        exit 1
    fi
    if [[ ! -f $name/justfile ]]; then
        echo "'$name' has no justfile yet. Directories with a justfile: $(dirs)" >&2
        exit 1
    fi
    recipes=$(just --justfile "$name/justfile" --summary)
    if [[ " $recipes " != *" $op "* ]]; then
        echo "$name has no '$op' recipe. It has: $recipes" >&2
        exit 1
    fi
    exec just --justfile "$name/justfile" "$op"
