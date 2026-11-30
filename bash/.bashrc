# Server bashrc: minimal counterpart of zsh/.zshrc

# Non-interactive shells (scp, rsync, ssh host cmd) stop here
[[ $- != *i* ]] && return

# ============ Security =============
umask 022
# ===================================

# ============ Settings =============
HISTSIZE=10000
HISTFILESIZE=10000
HISTCONTROL=ignoreboth:erasedups
shopt -s histappend checkwinsize

if command -v vim >/dev/null 2>&1; then
    export EDITOR="vim"
else
    export EDITOR="vi"
fi

PS1='\u@\h:\w\$ '
# ===================================

# ============= Aliases =============
alias ..="cd .."
alias ...="cd ../.."

alias ls="ls --color=auto"
alias l="ls -lah"
alias ll="ls -lh"
alias la="ls -lAh"

if command -v vim >/dev/null 2>&1; then
    alias vi="vim"
fi
# ===================================

# ============== PATH ===============
path_prepend() {
    [[ -d "$1" ]] && [[ ":$PATH:" != *":$1:"* ]] && PATH="$1:$PATH"
}

path_prepend "$HOME/.local/bin"
path_prepend "$HOME/.local/scripts"
export PATH
# ===================================

# =========== Local Envs ============
[[ -f "$HOME/.bashrc.local" ]] && source "$HOME/.bashrc.local"
# ===================================
