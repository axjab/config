# Bash completion without relying on Debian's startup files.
if [[ -z ${BASH_COMPLETION_VERSINFO:-} ]] && ! shopt -oq posix; then
    if [[ -r /usr/share/bash-completion/bash_completion ]]; then
        source /usr/share/bash-completion/bash_completion
    elif [[ -r /etc/bash_completion ]]; then
        source /etc/bash_completion
    fi
fi
