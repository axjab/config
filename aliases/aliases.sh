#!/bin/bash
# Aliases loaded by shell/bash.d/20-aliases.sh through ~/.aliases.

# uncategorized
alias as='as-user'
alias mk='make'

# Auth
if command -v ykman >/dev/null 2>&1; then
    alias otp='ykman oath accounts code'
fi

# System control
# sudo not required for some system commands
for cmd in mount umount shutdown poweroff reboot; do
    alias "$cmd=sudo $cmd"
done
unset cmd
alias sys='systemctl --user'
alias Sys='sudo systemctl'
alias status='systemctl --user status'
alias Status='systemctl status'
alias sys-reload='sudo systemctl daemon-reload'
alias journal='sudo journalctl -u'

# Tmux
alias attach='tmux attach -t'
alias ts='tmux ls'

# file management
alias fm=dfiles

alias -- +a='sudo chattr +a'  # makes file open in append mode only
alias -- -a='sudo chattr -a'
alias -- +i='sudo chattr +i'  # makes file immutable
alias -- -i='sudo chattr -i'
alias -- -r='chmod -r'
alias -- +r='chmod +r'
alias -- -w='chmod -w'
alias -- +w='chmod +w'
alias -- -x='chmod -x'
alias -- +x='chmod +x'

if command -v batcat >/dev/null 2>&1; then
    alias cat='batcat'
fi
alias compress='tar -czvf'
alias extract='tar -xzvf'
alias tarlist='tar -tzvf'
alias zip='zip -v'
alias rm='rm -vi'
if command -v rsync >/dev/null 2>&1; then
    alias cp='rsync -avhP'
else
    alias cp='cp -vi'
fi
alias mv='mv -vi'
alias mkdir='mkdir -v'
alias rmdir='rmdir -v'
alias chmod='chmod -v'
alias grep='grep --color=auto'

# Git
alias g='git'
alias stage='git add'
alias clone='git clone'
alias commit='git commit -v'
alias push='git push'
alias pull='git pull'

# AI
alias gemini='aichat -m gemini'

# Docker
# Add user to docker group!
alias d='docker'
alias dps='docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"'
alias dup='docker compose up --remove-orphans'
alias ddn='docker compose down --remove-orphans'
alias dwatch='docker logs -f'

# navigation
if command -v zoxide >/dev/null 2>&1; then
    alias cd='z'
fi
alias ..='cd ..'
alias .-='cd -'
alias cdi='cd "$(gum file -a --height=20 --directory)"'
eza_core="--header --long --icons --group-directories-first --time-style=relative --sort Name --ignore-glob='lost+found'"
eza_git="$eza_core --git --git-repos"
alias l='eza'
alias ls="eza $eza_core --smart-group --no-filesize"
alias ll="eza $eza_git --group --no-filesize"    # full view
alias lls='ll --total-size'                      # + sizes (slower)
alias ld="eza $eza_git --only-dirs  --all --smart-group --no-filesize"  # dirs only
alias lf="eza $eza_git --only-files --all --smart-group --total-size"   # files only

# network manager (nmcli)
alias wifi='nmcli dev wifi'
alias connect='nmcli --ask device wifi connect'

# common typos
alias gti='git'
alias sl='ls'
alias xh=hx
