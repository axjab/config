# shellcheck shell=sh
# Shared environment setup, sourced by ~/.profile and ~/.bashrc.
# POSIX sh. Environment and PATH belong here; interactive settings live in rc.

if [ -n "${DOTFILES_ENV_LOADED:-}" ]; then
    return 0
fi

if [ -r "$HOME/.env" ]; then
    set -a
    . "$HOME/.env"
    set +a
fi

if [ -r "$HOME/.cargo/env" ]; then
    . "$HOME/.cargo/env"
fi

if [ -r "$HOME/.local/bin/env" ]; then
    . "$HOME/.local/bin/env"
fi

# A fresh host needs these before ~/.env exists.
if [ -d "$HOME/bin" ]; then
    case ":${PATH:-}:" in
        *":$HOME/bin:"*) ;;
        *) PATH="$HOME/bin${PATH:+:$PATH}" ;;
    esac
fi

if [ -d "$HOME/.local/bin" ]; then
    case ":${PATH:-}:" in
        *":$HOME/.local/bin:"*) ;;
        *) PATH="$HOME/.local/bin${PATH:+:$PATH}" ;;
    esac
fi

export PATH
DOTFILES_ENV_LOADED=1
export DOTFILES_ENV_LOADED
