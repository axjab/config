y() {
    local tmp cwd
    tmp=$(mktemp -t yazi-cwd.XXXXXX) || return 1
    command yazi "$@" --cwd-file="$tmp"
    if IFS= read -r -d '' cwd < "$tmp"; then
        if [[ $cwd != "$PWD" && -d $cwd ]]; then
            builtin cd -- "$cwd"
        fi
    fi
    command rm -f -- "$tmp"
}
