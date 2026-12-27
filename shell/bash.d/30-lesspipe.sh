# Lesspipe makes less handle non-text files.
if [[ -z ${LESSOPEN:-} && -x /usr/bin/lesspipe ]]; then
    eval "$(SHELL=/bin/sh /usr/bin/lesspipe)"
fi
