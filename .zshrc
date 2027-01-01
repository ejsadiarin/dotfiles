##############################
#         Variables          #
##############################

if [ ! -f /usr/bin/ghostty ]; then
    export TERM=xterm-256color
    export TERMINAL=xterm-256color
else
    export TERM=xterm-ghostty
    export TERMINAL=xterm-ghostty
fi

export VISUAL="nvim"
export BROWSER='firefox'
export LC_ALL=en_US.UTF-8
export LANG=en_US.UTF-8
export GPG_TTY=$(tty)
export EDITOR='nvim'
export SHELL="/usr/bin/zsh"
export PASSWORD_STORE_ENABLE_EXTENSIONS=true
export VAULT="$HOME/vault"
export MANPAGER="nvim +Man!"
# export HISTORY_IGNORE="(ls|cd|pwd|exit|sudo reboot|history|cd -|cd ..)"

# XDG - set defaults as they may not be set
# See https://standards.freedesktop.org/basedir-spec/basedir-spec-latest.html
# and https://wiki.archlinux.org/title/XDG_Base_Directory#Support
export XDG_CONFIG_HOME="$HOME/.config"
mkdir -p "$XDG_CONFIG_HOME"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"

# NOTE this is handled by sdm/sddm/gdm (session managers, IF SYSTEM is using systemd)
# if [ ! -w ${XDG_RUNTIME_DIR:="/run/user/$UID"} ]; then
#   echo "\$XDG_RUNTIME_DIR ($XDG_RUNTIME_DIR) not writable. Unsetting." >&2
#   unset XDG_RUNTIME_DIR
# else
#   export XDG_RUNTIME_DIR
# fi

# scripts-magic-spells
mkdir -p "$HOME/.local/bin"
if [ -d "$HOME/.local/bin" ]; then
    PATH="$HOME/.local/bin:$PATH"
    PATH="$VAULT/wizardry/scripts-magic-spells:$PATH"
fi

# go
if command -v go >/dev/null 2>&1; then
    export PATH="$PATH:/usr/local/go/bin"
    export PATH="$PATH:$HOME/go/bin"
    export PATH="$PATH:$(go env GOPATH)/bin"
fi

# restic
if [[ -f "$HOME/services/restic/restic-env" ]]; then
    source "$HOME/services/restic/restic-env"
fi
if [[ -f "$HOME/.local/bin/restic-env" ]]; then
    source "$HOME/.local/bin/restic-env"
fi

# gh-cli
# if [[ -f "/usr/bin/gh" ]]; then
#     # export GITHUB_TOKEN="gh auth login"
# fi

# brew
if [[ -d "/home/linuxbrew" ]]; then
    export HOMEBREW_NO_ANALYTICS=1
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
fi

# dotnet
if [ -f "/usr/bin/dotnet" ]; then
    export PATH="$PATH:$HOME/.dotnet/tools"
fi

# rust
if [[ -d "$HOME/.cargo/bin" ]]; then
    export PATH="$PATH:$HOME/.cargo/bin"
fi

# nvm (lazy-load); only when it has a version installed, else its wrappers hide the system's node, npm and npx
if [[ -n $(ls "${XDG_CONFIG_HOME:-$HOME/.config}/nvm/versions/node" "$HOME/.nvm/versions/node" 2>/dev/null) ]] && [[ -d "$HOME/.nvm" || -d "$XDG_CONFIG_HOME/nvm" ]]; then
    export NVM_DIR="$([ -z "${XDG_CONFIG_HOME-}" ] && printf %s "${HOME}/.nvm" || printf %s "${XDG_CONFIG_HOME}/nvm")"
    _lazy_load_nvm() {
        unset -f nvm node npm npx corepack 2>/dev/null
        [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
    }
    nvm() { _lazy_load_nvm; nvm "$@"; }
    node() { _lazy_load_nvm; node "$@"; }
    npm() { _lazy_load_nvm; npm "$@"; }
    npx() { _lazy_load_nvm; npx "$@"; }
    corepack() { _lazy_load_nvm; corepack "$@"; }
fi

# pnpm
export PNPM_HOME="$HOME/.local/share/pnpm"
case ":$PATH:" in
*":$PNPM_HOME:"*) ;;
*) export PATH="$PNPM_HOME:$PATH" ;;
esac

# flyctl
if [[ -d "$HOME/.fly" || -d "$XDG_CONFIG_HOME/.fly" ]]; then
    export FLYCTL_INSTALL="$HOME/.fly"
    export PATH="$FLYCTL_INSTALL/bin:$PATH"
fi

##############################
#          Plugins           #
##############################

# initialize zinit
ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"

if [ ! -d "$ZINIT_HOME" ]; then
    mkdir -p "$(dirname $ZINIT_HOME)"
    git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME"
fi

source "${ZINIT_HOME}/zinit.zsh"

zinit light zsh-users/zsh-syntax-highlighting
zinit light zsh-users/zsh-completions
zinit light zsh-users/zsh-autosuggestions
zinit light Aloxaf/fzf-tab
# zsh-fzf-history-search
zinit ice lucid wait'0'
zinit light joshskidmore/zsh-fzf-history-search
zinit light-mode for zdharma-continuum/zinit-annex-bin-gem-node

##############################
#        Keybindings         #
##############################
# --> note that ^ means ctrl
# --> do "zle -al | fzf" to see all bindkey actions

# enable vim-like keybindings (insert mode by default, do esc for normal)
bindkey -e

# Disable ctrl+d from sending EOF (closing shell), so it can be used in TUI apps like opencode
setopt ignoreeof
bindkey -r '^d'  # unbind ctrl+d completely so apps can use it

bindkey '^p' history-search-backward
bindkey '^n' history-search-forward
bindkey '^b' backward-word
bindkey '^f' forward-word
bindkey '^l' forward-char
bindkey '^h' backward-char
# bindkey '^f' forward-word
# bindkey '^r' reverse-search-history # overidden by zsh-fzf-history-search
bindkey '^w' backward-kill-word

bindkey '^[[A' history-search-backward
bindkey '^[[B' history-search-forward

# Enable Ctrl + Left Arrow to move one word left
bindkey '^[[1;5D' backward-word

# Enable Ctrl + Right Arrow to move one word right
bindkey '^[[1;5C' forward-word

##############################
#          Autoload          #
##############################
autoload -Uz compinit && compinit -C
# autoload -Uz compinit

# for dump in ~/.config/zsh/zcompdump(N.mh+24); do
#   compinit -d ~/.config/zsh/zcompdump
# done
#
# compinit -C -d ~/.config/zsh/zcompdump

autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^X^E' edit-command-line

autoload -Uz add-zsh-hook
autoload -Uz vcs_info
precmd () { vcs_info }
_comp_options+=(globdots)

##############################
#           Styles           #
##############################
zstyle ':completion:*' verbose true
zstyle ':completion:*' matcher-list '' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'

zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS} 'ma=48;5;197;1'
# zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
#
zstyle ':completion:*' menu no
# zstyle ':completion:*:*:*:*:*' menu select
#
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'ls --color $realpath'
# zstyle ':fzf-tab:complete:__zoxide_z:*' fzf-preview 'ls --color $realpath'

zstyle ':completion:*:warnings' format "%B%F{red}No matches for:%f %F{magenta}%d%b"
zstyle ':completion:*:descriptions' format '%F{yellow}[-- %d --]%f'
zstyle ':vcs_info:*' formats ' %B[%F{blue}%f %F{yellow}%b%f]'

##############################
#          History           #
##############################
mkdir -p "$XDG_CONFIG_HOME/zsh"
HISTFILE=~/.config/zsh/zhistory
# HISTFILE=~/.zsh_history
HISTSIZE=1000000000
SAVEHIST=1000000000
# HISTSIZE=50000
# SAVEHIST=50000

setopt autocd                  # change directory just by typing its name
setopt prompt_subst            # enable command substitution in prompt
setopt menu_complete           # Automatically highlight first element of completion menu
setopt list_packed		         # The completion menu takes less space.
setopt auto_list               # Automatically list choices on ambiguous completion.
setopt hist_ignore_space       # When searching history don't display results already cycled through twice
setopt hist_ignore_dups	       # Do not write events to history that are duplicates of previous events
setopt hist_ignore_all_dups	   # Do not write events to history that are duplicates of previous events
setopt hist_find_no_dups       # When searching history don't display results already cycled through twice
setopt complete_in_word        # Complete from both ends of a word.
setopt appendhistory           # Append commands to history file rather than overwriting it
setopt sharehistory            # Share history of commands across all sessions
setopt interactivecomments

##############################
#           Prompt           #
##############################
function dir_icon {
    if [[ "$PWD" == "$HOME" ]]; then
        echo "%B%F{red} %f%b"
    else
        echo "%B%F{red} %f%b"
    fi
}

if [ -n "$SSH_TTY" ]; then
    echo "[LOG: is on SSH_TTY...]"
    PS1='%B%F{#fcffb8}:%f%b%B%F{green}$(whoami)@$(hostname) %f%b%B%F{red}%~%f%b${vcs_info_msg_0_} %(?.%B%F{#a2e57b}.%F{red})\$ %f%b'
else
    # PS1='%B%F{#fcffb8} %f%b $(dir_icon) %B%F{red}%~%f%b${vcs_info_msg_0_} %(?.%B%F{#a2e57b}⮞⮞.%F{red}⮞⮞)  %f%b'
    # PS1='%B%F{blue} %f%b %B%F{white} %f%b %B%F{red}%~%f%b${vcs_info_msg_0_} %(?.%B%F{green}.%F{red})%f%b '
    PS1='%B%F{#fcffb8}: %f%b%B%F{red}%~%f%b${vcs_info_msg_0_} %(?.%B%F{#a2e57b}.%F{red})\$ %f%b'
    # PS1='%B%F{blue}%f%b  %B%F{magenta}%n%f%b $(dir_icon)  %B%F{red}%~%f%b${vcs_info_msg_0_} %(?.%B%F{green}.%F{red})%f%b '
fi

##############################
#           Title            #
##############################
function xterm_title_precmd () {
    print -Pn -- '\e]2;%n@%m %~\a'
    [[ "$TERM" == 'screen'* ]] && print -Pn -- '\e_\005{g}%n\005{-}@\005{m}%m\005{-} \005{B}%~\005{-}\e\\'
}

function xterm_title_preexec () {
    print -Pn -- '\e]2;%n@%m %~ %# ' && print -n -- "${(q)1}\a"
    [[ "$TERM" == 'screen'* ]] && { print -Pn -- '\e_\005{g}%n\005{-}@\005{m}%m\005{-} \005{B}%~\005{-} %# ' && print -n -- "${(q)1}\e\\"; }
}

if [[ "$TERM" == (kitty*|alacritty*|termite*|gnome*|konsole*|kterm*|putty*|rxvt*|screen*|tmux*|xterm*) ]]; then
    add-zsh-hook -Uz precmd xterm_title_precmd
    add-zsh-hook -Uz preexec xterm_title_preexec
fi


##############################
#          Aliases           #
##############################

if [ -f "/usr/bin/bat" ]; then
    alias -g -- --help='--help 2>&1 | bat --language=help --style=plain'
fi

alias f='fzf -m --preview="bat --color=always {}" --bind="enter:become(nvim {})"'

if [ -f /etc/arch-release ]; then
    alias ,pac_mirrors="sudo reflector --verbose --latest 5 --country 'Singapore' --age 6 --sort rate --save /etc/pacman.d/mirrorlist"
    alias ,pac_grub-update="sudo grub-mkconfig -o /boot/grub/grub.cfg"
    alias ,pac_maintenance="yay -Sc && sudo pacman -Scc"
    alias ,pac_purge="sudo pacman -Rns $(pacman -Qtdq) ; sudo fstrim -av"
    alias ,pac_update="paru"
    # alias ,pac_update="paru -Syu --nocombinedupgrade"
fi

alias vm-on="sudo systemctl start libvirtd.service"
alias vm-off="sudo systemctl stop libvirtd.service"

alias music="ncmpcpp"

if [ -f "/usr/bin/lsd" ]; then
    alias ls='lsd -a --group-directories-first'
    alias ll='lsd -la --group-directories-first'
else
    alias ls='ls -a --color=auto'
    alias ll='ls -la --color=auto'
fi

alias grep='grep --color=auto'
alias fgrep='fgrep --color=auto'
alias egrep='egrep --color=auto'
alias ..='cd ..'

alias neofetch="clear && neofetch"
alias ne="clear && neofetch"
alias re="OpenApps --rxfetch"
alias timezsh="time zsh -i -c exit"

alias history="history 1"

# scripts-magic-spells aliases
if [ -d "$HOME/vault/wizardry/scripts-magic-spells/" ]; then
    alias ,t=",todo"
    alias ,b=",backlog"
fi

alias ,mostusedcommands="history | awk '{print \$2}' | sort | uniq -c | sort -nr | head -10"
alias ,datezet="date +%Y%m%d"
alias ,ipshow="ip link | awk '/state UP/ {print \$2}' | tr -d :"

if [[ -f "/usr/bin/lazygit" || -f "/bin/lazygit" || -f "$HOME/go/bin/lazygit" || -f "/usr/local/bin/lazygit" ]]; then
    alias lg="lazygit"
fi

if [[ -f "/usr/bin/lazydocker" || -f "/bin/lazydocker" || -f "$HOME/go/bin/lazydocker" ]]; then
    alias lzd="lazydocker"
fi

alias clpwd="pwd | xclip -selection clipboard"
alias copy="xclip -sel clip"

if [[ -f "/usr/bin/nvim" || -f "/bin/nvim" || -f "/usr/local/bin/nvim" ]]; then
    alias snvim="sudo -E nvim $1"
    if [ -d "$XDG_CONFIG_HOME/nvim-old" ]; then
        alias nvim-old='NVIM_APPNAME="nvim-old" nvim'
    fi
    if [ -d "$XDG_CONFIG_HOME/evim" ]; then
      alias evim='NVIM_APPNAME="evim" nvim'
    fi
    if [ -d "$XDG_CONFIG_HOME/lvim" ]; then
        alias lvim='NVIM_APPNAME="lvim" nvim'
    fi
    if [ -d "$XDG_CONFIG_HOME/testnvim" ]; then
        alias testnvim='NVIM_APPNAME="testnvim" nvim'
    fi
fi

##############################
#            Eval            #
##############################
#  comment this out if not want ascii art every terminal open
# $HOME/.local/bin/colorscript -r
# eval "$(thefuck --alias)"

# ctrl+r for fzf reverse search
if [ -f "/usr/bin/fzf" ]; then
    if [ -f "/usr/share/fzf/shell/key-bindings.zsh" ]; then
        source /usr/share/fzf/shell/key-bindings.zsh
    elif [ -f "$XDG_CONFIG_HOME/fzf/shell/key-bindings.zsh" ]; then
        source "$XDG_CONFIG_HOME/fzf/shell/key-bindings.zsh"
    fi
fi

if [ -f "/usr/bin/fuck" ]; then
    eval $(thefuck --alias)
fi

if [ -f "/usr/bin/zoxide" ]; then
    eval $(zoxide init --cmd cd zsh)
fi

##############################
#         API KEYS           #
##############################
# current_dir=$(basename "$(pwd)")
# if [[ $current_dir == "nvim" ]] then
    # export OPENAI_API_KEY=$(pass show keys/openai | head -n 1)
#     export DEEPSEEK_API_KEY=$(pass show keys/deepseek | head -n 1)
#     export ANTHROPIC_API_KEY=$(pass show keys/anthropic | head -n 1)
# fi
if command -v aider >/dev/null 2>&1; then
    aider() {
        export OPENAI_API_BASE=https://api.githubcopilot.com
        export OPENAI_API_KEY=$(pass show keys/copilot | head -n 1)
        command aider "$@"
    }
fi

if command -v gemini >/dev/null 2>&1; then
    gemini() {
        export GEMINI_API_KEY=$(pass show keys/gemini | head -n 1)
        command gemini "$@"
    }
fi


##############################
#          DEVOPS            #
##############################

if [[ -f "/usr/local/bin/kubectl" || -f "/usr/bin/kubectl" || -f "/usr/local/bin/k3s" ]]; then
    # kubectl completions
    source "$HOME/dotfiles/config/zsh/kubectl-completion.zsh"
    # source <(kubectl completion zsh)
    # export KUBECONFIG="$HOME/.kube/configs/leap25-config"
    # export KUBECONFIG="$HOME/personal/core-k8s-homelab/kubeconfig"
    # export KUBECONFIG="$HOME/.kube/config"
    export KUBECONFIG="$HOME/.kube/homelab.yaml"
    alias k="kubectl"
    alias kx="kubectx"
    alias kn="kubens"
    alias kgp="kubectl get pods"
    alias kgel="k get events --sort-by=.metadata.creationTimestamp"

    if [[ -f "/usr/bin/nvim" ]]; then
        export KUBE_EDITOR="nvim"
    elif [[ -f "/usr/bin/vim" ]]; then
        export KUBE_EDITOR="vim"
    else
        export KUBE_EDITOR="vi"
    fi

    # NOTE: for Accessing the Cluster from Outside with kubectl
    # ref: https://docs.k3s.io/cluster-access#accessing-the-cluster-from-outside-with-kubectl
    if [[ ! -d "$HOME/.kube" ]]; then
        mkdir -p "$HOME/.kube"
        if [[ ! -f "$HOME/.kube/config" ]]; then
            echo -n "[IMPORTANT to run kubectl without sudo] Configure ~/.kube/config with /etc/rancher/k3s/k3s.yaml manually with: install -D /etc/rancher/k3s/k3s.yaml ~/.kube/config\n\n"
            echo -n "[OPTIONAL] Edit the server var to access any cluster with kubectl from anywhere (if have remote cluster)\n\n"
            # install -D "/etc/rancher/k3s/k3s.yaml" "$KUBECONFIG"
        fi
    fi
fi


# docker completions (use static file if available, avoid subprocess)
if [[ -f "/usr/share/zsh/site-functions/_docker" ]]; then
    fpath=(/usr/share/zsh/site-functions $fpath)
elif [[ -f "/usr/local/share/zsh/site-functions/_docker" ]]; then
    fpath=(/usr/local/share/zsh/site-functions $fpath)
fi

# k3s completions
#compdef k3s
_cli_zsh_autocomplete() {

        local -a opts
        local cur
        cur=${words[-1]}
        if [[ "$cur" == "-"* ]]; then
        opts=("${(@f)$(_CLI_ZSH_AUTOCOMPLETE_HACK=1 ${words[@]:0:#words[@]-1} ${cur} --generate-bash-completion)}")
        else
        opts=("${(@f)$(_CLI_ZSH_AUTOCOMPLETE_HACK=1 ${words[@]:0:#words[@]-1} --generate-bash-completion)}")
        fi

        if [[ "${opts[1]}" != "" ]]; then
        _describe 'values' opts
        else
        _files
        fi

        return
}

compdef _cli_zsh_autocomplete k3s

##############################
#      DATA ENGINEERING      #
##############################
# uv (lazy-load completions)
if (( $+commands[uv] )); then # /usr/bin/uv (Fedora/Arch) or ~/.local/bin/uv (Ubuntu)
    _lazy_load_uv() {
        unset -f uv uvx 2>/dev/null
        eval "$(uv generate-shell-completion zsh)"
        eval "$(uvx --generate-shell-completion zsh)"
    }
    uv() { _lazy_load_uv; uv "$@"; }
    uvx() { _lazy_load_uv; uvx "$@"; }
fi

##############################
#           JAVA             #
##############################
#THIS MUST BE AT THE END OF THE FILE FOR SDKMAN TO WORK!!!
export SDKMAN_DIR="$HOME/.sdkman"
# Lazy-load sdkman init
_lazy_load_sdkman() {
    unset -f sdk java gradle maven 2>/dev/null
    [[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"
}
sdk() { _lazy_load_sdkman; sdk "$@"; }
java() { _lazy_load_sdkman; java "$@"; }
gradle() { _lazy_load_sdkman; gradle "$@"; }
maven() { _lazy_load_sdkman; mvn "$@"; }
# Pre-set JAVA_HOME so PATH works without sdkman init
export JAVA_HOME="$HOME/.sdkman/candidates/java/current"
export PATH="$JAVA_HOME/bin:$PATH"

# if on MacOS uncomment: for homebrew installed apps available on PATH 
# eval "$(/opt/homebrew/bin/brew shellenv)" 

##############################
#        Useful Things       #
##############################
# useful commands
# time the zsh startup: 
# time zsh -i -c exit (or use /usr/bin/time instead of time, if time not available)

# xprop | grep WM_CLASS
# xinput => to see devices connected
# xinput set-prop "<device name here>" "libinput Natural Scrolling Enabled" 1
# xinput list-props "<device name here>" => to see all properties of device

# https://stackoverflow.com/questions/11124053/accidentally-committed-idea-directory-files-into-git
# - this just removes .idea directory from git tracking (staging)
# git rm -r --cached .idea

# Bluetoothctl => connect and pair via bluetooth (tab completion is available for MAC_addresses)
# ref: https://wiki.archlinux.org/title/bluetooth
#
# check if bluetooth is on
# systemctl status bluetooth.service
# systemctl start bluetooth.service --> start bluetooth 
#  - can use "enable" but not ideal since bluetooth will turn on when startup
#
# bluetoothctl --> enter bluetooth shell
# devices --> see devices (if no showing, do a "scan on" first)
# scan on --> scan devices with bluetooth turned on
# agent on --> default-agent should be appropriate on most cases
# pair <MAC_address> --> pair device via bluetooth, use tab for completion
#   - trust <MAC_address> --> if using devices without a PIN, need to manually trust it before it can reconnect
#   successfully
#   - connect <MAC_address> --> establish a connection
#   Sesh Evo: 60:C5:E6:9F:0D:E9
#   Just `connect 60:C5:E6:9F:0D:E9

# [ Adding submodules to a git repo: ]
# git submodule add <url> <path>
# -- TO UPDATE SUBMODULES (when the linked repo updated, ex. new nvim configs):
# git submodule update --recursive --remote

# [ Copy contents of output (works in X11 only with xclip)]
# <command> | xclip -selection clipboard 
# or <command> | xclip -sel clip 
# ex. pwd | xclip -selection clipboard
# UPDATE (December 24, 2023 3:32 AM): made an alias for this, clpwd
# best when using with lg (my lazygit alias)
#
# Warpinator (ftp in LAN)
# - updating firewalld rules via firewall-config (GUI) or firewall-cmd
# - also changing the default ports
# https://forum.endeavouros.com/t/firewalld-setting-to-connect-via-warpinator/26323
# - remember to uncheck zones after using warpinator
#
# Firewalld [ UPDATE: just use ufw and save the hassle ] 
# - see fedora docs: https://docs.fedoraproject.org/en-US/quick-docs/firewalld/
# - useful to install the GUI version also
#
# ufw
# - ufw allow 22/tcp 22/udp 80/tcp 80/udp 443/tcp 443/udp
# nvm bash_completion is loaded when nvm is lazy-loaded

# OPENSPEC:START
# OpenSpec shell completions configuration
fpath=("$HOME/.zsh/completions" $fpath)
# OPENSPEC:END

# TODO: add if on work-wsl (work machine)
# export NODE_EXTRA_CA_CERTS="/etc/ssl/certs/ca-certificates.crt"
# export REQUESTS_CA_BUNDLE="/etc/ssl/certs/ca-certificates.crt"
# export SSL_CERT_FILE="/etc/ssl/certs/ca-certificates.crt"
# nvm is already loaded above (line ~84)

# opencode
export PATH=/home/ejs/.opencode/bin:$PATH
export PATH=$PATH:/usr/local/go/bin


# Added by Antigravity CLI installer
export PATH="/home/ejs/.local/bin:$PATH"
