#!/usr/bin/env bash
# Clone this repository and install the native just binary.
#
# Usage: ./install.sh
# Overrides: REPO_URL, TARGET_DIR, JUST_BIN_DIR
set -euo pipefail

readonly REPO_URL=${REPO_URL:-https://github.com/axjab/dotfiles.git}
readonly TARGET_DIR=${TARGET_DIR:-$PWD}
readonly JUST_VERSION=1.60.0
readonly JUST_BIN_DIR=${JUST_BIN_DIR:-$HOME/.local/bin}
readonly JUST_BIN=$JUST_BIN_DIR/just

main() {
    require_command git
    require_command curl
    require_command tar
    require_checksum_tool
    confirm_target
    clone_repository
    install_just
    print_next_steps
}

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "error: '$1' is required but was not found on PATH" >&2
        exit 1
    fi
}

require_checksum_tool() {
    if command -v sha256sum >/dev/null 2>&1 || command -v shasum >/dev/null 2>&1; then
        return
    fi
    echo "error: 'sha256sum' or 'shasum' is required to verify the just download" >&2
    exit 1
}

confirm_target() {
    local answer
    # Piped/non-interactive runs (curl | bash) proceed without asking.
    if [[ ! -t 0 ]]; then
        return
    fi
    if ! read -r -p "Clone $REPO_URL into $TARGET_DIR and install just? [y/N] " answer; then
        echo
        echo "Nothing changed." >&2
        exit 1
    fi
    case "$answer" in
        [Yy]|[Yy][Ee][Ss])
            ;;
        *)
            echo "Nothing changed." >&2
            exit 1
            ;;
    esac
}

clone_repository() {
    local entries
    if [[ -e $TARGET_DIR/.git ]]; then
        echo "ok: repository already cloned at $TARGET_DIR"
        return
    fi
    if [[ -d $TARGET_DIR ]]; then
        # An empty current directory is fine; git clone accepts it.
        entries=$(ls -A -- "$TARGET_DIR")
        if [[ -n $entries ]]; then
            echo "error: $TARGET_DIR is not empty and is not a git clone; run from an empty directory or set TARGET_DIR" >&2
            exit 1
        fi
    elif [[ -e $TARGET_DIR || -L $TARGET_DIR ]]; then
        echo "error: $TARGET_DIR exists and is not a directory" >&2
        exit 1
    else
        mkdir -p -- "$TARGET_DIR"
    fi
    echo "Cloning $REPO_URL into $TARGET_DIR"
    git clone -- "$REPO_URL" "$TARGET_DIR"
}

install_just() {
    local existing platform expected actual url tmp tarball
    if is_native_just "$JUST_BIN"; then
        echo "ok: native just $JUST_VERSION already at $JUST_BIN"
        return
    fi
    if [[ -e $JUST_BIN || -L $JUST_BIN ]]; then
        echo "error: $JUST_BIN exists but is not a native just $JUST_VERSION; move it aside or set JUST_BIN_DIR" >&2
        exit 1
    fi
    existing=$(command -v just || true)
    if [[ -n $existing ]] && is_native_just "$existing"; then
        echo "ok: native just $JUST_VERSION already at $existing"
        return
    fi

    platform=$(detect_just_platform)
    expected=$(just_checksum "$platform")
    url="https://github.com/casey/just/releases/download/$JUST_VERSION/just-$JUST_VERSION-$platform.tar.gz"

    tmp=$(mktemp -d)
    # Expand the path now: $tmp is local to this function and gone at exit.
    # shellcheck disable=SC2064
    trap "rm -rf -- $(printf '%q' "$tmp")" EXIT
    tarball=$tmp/just.tar.gz

    echo "Downloading just $JUST_VERSION ($platform)"
    curl -fsSL --retry 3 --proto '=https' -o "$tarball" "$url"
    actual=$(file_sha256 "$tarball")
    if [[ $actual != "$expected" ]]; then
        echo "error: checksum mismatch for $url (expected $expected, got $actual)" >&2
        exit 1
    fi

    tar -xzf "$tarball" -C "$tmp" just
    mkdir -p -- "$JUST_BIN_DIR"
    install -m 0755 -- "$tmp/just" "$JUST_BIN"
    echo "Installed native just $JUST_VERSION at $JUST_BIN"
}

detect_just_platform() {
    local os arch
    os=$(uname -s)
    arch=$(uname -m)
    case "$os:$arch" in
        Linux:x86_64|Linux:amd64)
            echo x86_64-unknown-linux-musl
            ;;
        Linux:aarch64|Linux:arm64)
            echo aarch64-unknown-linux-musl
            ;;
        Darwin:x86_64)
            echo x86_64-apple-darwin
            ;;
        Darwin:arm64)
            echo aarch64-apple-darwin
            ;;
        *)
            echo "error: unsupported platform $os $arch" >&2
            exit 1
            ;;
    esac
}

just_checksum() {
    case "$1" in
        x86_64-unknown-linux-musl)
            echo c8f0c3c43a4ad4061857a491dce23427f2828f24cff2ebb6dd8d8024ba79a131
            ;;
        aarch64-unknown-linux-musl)
            echo 0f87f3faa0b6de4316e75e599543d9011476299702015191ad085870466125ca
            ;;
        x86_64-apple-darwin)
            echo b6eb1eac785f2cde6257b5414848e45402151b491ca1fa18db622c7c8554eb77
            ;;
        aarch64-apple-darwin)
            echo e106705404a9d8a6309378437503bc32d5e81c60afb194996ea8079f0936debd
            ;;
        *)
            echo "error: no checksum for platform $1" >&2
            exit 1
            ;;
    esac
}

file_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

is_native_just() {
    local path=$1 magic version
    if [[ ! -x $path ]]; then
        return 1
    fi
    # npm's rust-just shim and other launchers start with a shebang.
    magic=$(head -c 2 -- "$path" 2>/dev/null || true)
    if [[ $magic == '#!' ]]; then
        return 1
    fi
    version=$("$path" --version 2>/dev/null || true)
    [[ $version == "just $JUST_VERSION" ]]
}

print_next_steps() {
    local resolved
    echo
    echo "Next steps:"
    echo "  cd $(printf '%q' "$TARGET_DIR")"
    echo "  just install ."
    resolved=$(command -v just || true)
    if [[ -z $resolved ]]; then
        echo
        echo "note: $JUST_BIN_DIR is not on PATH; add it to use just"
    elif [[ $resolved != "$JUST_BIN" ]] && ! is_native_just "$resolved"; then
        echo
        echo "note: '$resolved' is not the native just; put $JUST_BIN_DIR before it on PATH"
    fi
}

if [[ -z ${BASH_SOURCE[0]:-} || ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
