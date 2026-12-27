# Dircolors for ls-style tools.
if [[ -z ${LS_COLORS:-} && -x /usr/bin/dircolors ]]; then
    if [[ -r $HOME/.dircolors ]]; then
        eval "$(dircolors -b "$HOME/.dircolors")"
    else
        eval "$(dircolors -b)"
    fi
fi
