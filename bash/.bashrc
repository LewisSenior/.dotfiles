# Omarchy environment (OMARCHY_PATH + PATH), needed even for non-interactive shells
[[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap

# 1Password's SSH agent, for ssh and git commit signing. The desktop session
# gets it from ~/.config/uwsm/env.d/20-ssh-agent; this covers shells started
# before that login, or by a herdr server that predates it. Over SSH, keep the
# forwarded agent. zsh (lewis-dev) does the same in .zshenv.
if [[ -z $SSH_CONNECTION && -S $HOME/.1password/agent.sock ]]; then
    export SSH_AUTH_SOCK="$HOME/.1password/agent.sock"
fi

# If not running interactively, don't do anything else (leave this above the rc source)
[[ $- != *i* ]] && return

# All the default Omarchy aliases and functions
# (don't mess with these directly, just overwrite them here!)
source "$OMARCHY_PATH/default/bash/rc"

# Add your own exports, aliases, and functions here.

# Terminal multiplexer every interactive terminal lands in: herdr (Omarchy's
# package) by default, tmux as the fallback. Set DOTFILES_MUX=tmux to switch
# back; both configs stay in the repo. Falls back to tmux if herdr is missing.
: "${DOTFILES_MUX:=herdr}"

# tmux/herdr helper scripts (~/.dotfiles/tmux, ~/.dotfiles/herdr) live here;
# the multiplexer's server inherits this PATH, so status-line commands find
# them too.
export PATH="$HOME/.local/bin/scripts:$PATH"

# Hooks for whichever multiplexer this shell is running inside.
if [[ -n "$TMUX" || -n "$HERDR_ENV" ]]; then
    # Name the window (tmux) or tab (herdr) after the command being run. PS0 is
    # expanded after a command is read and before it runs; append so starship's
    # PS0 still works. herdr's rename is a socket call, so it runs in the
    # background rather than holding up the command.
    _mux_window_name() {
        local _ cmd
        read -r _ cmd <<<"$(HISTTIMEFORMAT= history 1)"
        [[ -n "$cmd" ]] || return
        if [[ -n "$TMUX" ]]; then
            printf '\033k%s\033\\' "${cmd%% *}"
        else
            ( herdr-tab-name "${cmd%% *}" >/dev/null 2>&1 & )
        fi
    }
    PS0+='$(_mux_window_name)'

    # A new herdr tab gets tmux-window-name's "~adj-noun" until a command runs.
    [[ -n "$HERDR_ENV" ]] && ( herdr-tab-name --default >/dev/null 2>&1 & )

    # Environment designation (PRODUCTION/TESTING) for remote connections
    _mux_env_set() {
        local host="$1"
        if [[ -n "$HERDR_ENV" ]]; then
            herdr-env set "$host"
            return
        fi
        local hosts_file="$HOME/.config/tmux-env-hosts"
        tmux set-option -p @env_host "$host"
        if [[ -f "$hosts_file" ]] && grep -qxF "$host" "$hosts_file"; then
            tmux set-option -p @env_type "TESTING"
        else
            tmux set-option -p @env_type "PRODUCTION"
        fi
    }

    _mux_env_clear() {
        if [[ -n "$HERDR_ENV" ]]; then
            herdr-env clear
            return
        fi
        tmux set-option -pu @env_type
        tmux set-option -pu @env_host
    }

    ssh() {
        # Extract hostname (skip flags and their arguments)
        local host="" skip_next=false arg
        for arg in "$@"; do
            if $skip_next; then skip_next=false; continue; fi
            case "$arg" in
                -*) [[ "$arg" =~ ^-[bcDEeFIiJLlmOopQRSWw]$ ]] && skip_next=true ;;
                *) host="$arg"; break ;;
            esac
        done
        _mux_env_set "${host%%.*}"
        command ssh "$@"
        _mux_env_clear
    }

    psql() {
        # Extract host and database from flags or connection string
        local host="localhost" db="" prev="" arg
        for arg in "$@"; do
            case "$prev" in
                -h) host="$arg"; prev=""; continue ;;
                -d) db="$arg"; prev=""; continue ;;
                -U|-p|-f|-o|-L|-v|-c) prev=""; continue ;;
            esac
            case "$arg" in
                -h|-d|-U|-p|-f|-o|-L|-v|-c) prev="$arg" ;;
                -*) ;;
                *) [[ -z "$db" ]] && db="$arg" ;;
            esac
        done
        local label="${host%%.*}"
        [[ -n "$db" ]] && label="${label}/${db}"
        _mux_env_set "$label"
        command psql "$@"
        _mux_env_clear
    }
fi

# Always re-enter the multiplexer if not already in one. Breaks out only if it
# fails, so a broken config drops you to a plain shell instead of looping.
if [[ -z "$TMUX" && -z "$HERDR_ENV" && "$TERM" != "dumb" ]]; then
    mkdir -p ~/tmp
    if [[ "$DOTFILES_MUX" == herdr ]] && command -v herdr &>/dev/null; then
        # herdr attaches to its one persistent server, starting it if needed;
        # a fresh server opens its first workspace in ~/tmp, as
        # `tmux-sessionizer ~/tmp` did. Detaching reattaches, as with tmux; an
        # exit within a second means herdr can't run, so stop.
        while true; do
            start=$SECONDS
            (cd ~/tmp && herdr) || break
            (( SECONDS - start < 1 )) && break
        done
        unset start
    elif command -v tmux &>/dev/null; then
        while true; do
            if tmux list-sessions &>/dev/null; then
                tmux attach-session || break
            else
                tmux-sessionizer ~/tmp || break
            fi
        done
    fi
fi
