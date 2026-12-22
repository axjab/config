# Root coordinator. Components own their behavior in <component>/justfile;
# this file only forwards to them or discovers them. See docs/architecture.md.

# List recipes
help:
    @echo 'Usage: just <recipe> [component], e.g. just doctor helix'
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
pull component="": (_forward "pull" component)

# Apply a component
install component="": (_forward "install" component)

# Reverse an install
uninstall component="": (_forward "uninstall" component)

# Diagnose (read-only)
doctor component="": (_forward "doctor" component)

# Run one recipe in one component's justfile. Aggregate (`.`) is not implemented yet.
# Errors explain themselves, so just's own "recipe failed" line is suppressed.
[no-exit-message]
_forward op component:
    #!/usr/bin/env bash
    set -euo pipefail
    op={{ quote(op) }} name={{ quote(component) }}
    name=${name%/}
    # Components are the immediate child directories that have a justfile.
    components() {
        local f out=
        for f in */justfile; do [[ -f $f ]] && out+=" ${f%/justfile}"; done
        echo "${out# }"
    }
    # The argument is optional only so that a bare `just pull` gets this
    # one-line usage instead of just's arity error plus its own usage block.
    if [[ -z $name ]]; then
        echo "usage: just $op <component>  (components: $(components))" >&2
        exit 1
    fi
    if [[ $name == . ]]; then
        echo "just $op . (every component) is not implemented yet; name one: $(components)" >&2
        exit 1
    fi
    if [[ ! -d $name ]]; then
        echo "no component named '$name'. Components: $(components)" >&2
        exit 1
    fi
    if [[ ! -f $name/justfile ]]; then
        echo "'$name' is not a component yet (it has no justfile). Components: $(components)" >&2
        exit 1
    fi
    recipes=$(just --justfile "$name/justfile" --summary)
    if [[ " $recipes " != *" $op "* ]]; then
        echo "$name has no '$op' recipe. It has: $recipes" >&2
        exit 1
    fi
    exec just --justfile "$name/justfile" "$op"
