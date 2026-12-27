__shell_prompt_fallback() {
    if [[ -z ${debian_chroot:-} && -r /etc/debian_chroot ]]; then
        debian_chroot=$(< /etc/debian_chroot)
    fi

    PS1='${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '

    case $TERM in
        xterm*|rxvt*)
            PS1="\[\e]0;${debian_chroot:+($debian_chroot)}\u@\h: \w\a\]$PS1"
            ;;
    esac
}

if command -v starship >/dev/null 2>&1; then
    if __shell_init=$(timeout 0.2s starship init bash 2>/dev/null); then
        eval "$__shell_init"
    else
        __shell_prompt_fallback
    fi
else
    __shell_prompt_fallback
fi
unset __shell_init
