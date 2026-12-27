# -----------------------------------------------
# SHELL OPTIONS
# -----------------------------------------------
shopt -s checkwinsize        # update LINES and COLUMNS after each command
shopt -s expand_aliases      # allow aliases to propagate to subshells
shopt -s histappend          # append to history, don't overwrite

HISTCONTROL=ignoreboth       # ignore duplicates and lines starting with space
HISTSIZE=5000
HISTFILESIZE=10000

debug "loaded shell"
