# shellcheck shell=sh
# Shared environment setup, sourced by ~/.profile and ~/.bashrc.
# POSIX sh. Environment and PATH belong here; interactive settings live in rc.

if [ -z "${DOTFILES_ENV_LOADED:-}" ]; then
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

    DOTFILES_ENV_LOADED=1
fi

# Always repair PATH: nested shells and tmux panes can inherit
# DOTFILES_ENV_LOADED from a session whose PATH predates these directories or
# ~/.env, and a fresh host needs them before ~/.env exists.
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
export DOTFILES_ENV_LOADED
