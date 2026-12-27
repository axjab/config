# Optional tools loaded at interactive startup.
if [[ -r $HOME/.nvm/nvm.sh ]]; then
    source "$HOME/.nvm/nvm.sh"  # This loads nvm
fi

if [[ -z ${SSH_CONNECTION:-} && -n ${DNS_CONTROL_DIR:-} ]] && command -v dns >/dev/null 2>&1; then
    if __shell_init=$(timeout 0.2s dns shell-completion bash 2>/dev/null); then
        eval "$__shell_init"
    fi
fi

if command -v zoxide >/dev/null 2>&1; then
    if __shell_init=$(timeout 0.2s zoxide init bash 2>/dev/null); then
        eval "$__shell_init"
    fi
fi

if [[ -n ${NVM_DIR:-} && -s $NVM_DIR/bash_completion ]]; then
    source "$NVM_DIR/bash_completion"
fi
unset __shell_init
