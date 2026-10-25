# Omarchy environment (OMARCHY_PATH + PATH), needed even for non-interactive shells
[[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap

# If not running interactively, don't do anything else (leave this above the rc source)
[[ $- != *i* ]] && return

# All the default Omarchy aliases and functions
# (don't mess with these directly, just overwrite them here!)
source "$OMARCHY_PATH/default/bash/rc"

# Add your own exports, aliases, and functions here.

# tmux helper scripts (~/.dotfiles/tmux) live here; the tmux server inherits
# this PATH, so the status-line #(...) commands can find them too.
export PATH="$HOME/.local/bin/scripts:$PATH"

if [[ -n "$TMUX" ]]; then
    # Name the tmux window after the command being run. PS0 is expanded after a
    # command is read and before it runs; append so starship's PS0 still works.
    _tmux_window_name() {
        local _ cmd
        read -r _ cmd <<<"$(HISTTIMEFORMAT= history 1)"
        [[ -n "$cmd" ]] && printf '\033k%s\033\\' "${cmd%% *}"
    }
    PS0+='$(_tmux_window_name)'

    # tmux environment designation for remote connections
    _tmux_env_set() {
        local host="$1"
        local hosts_file="$HOME/.config/tmux-env-hosts"
        tmux set-option -p @env_host "$host"
        if [[ -f "$hosts_file" ]] && grep -qxF "$host" "$hosts_file"; then
            tmux set-option -p @env_type "TESTING"
        else
            tmux set-option -p @env_type "PRODUCTION"
        fi
    }

    _tmux_env_clear() {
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
        _tmux_env_set "${host%%.*}"
        command ssh "$@"
        _tmux_env_clear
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
        _tmux_env_set "$label"
        command psql "$@"
        _tmux_env_clear
    }
fi

# Always re-enter tmux if not already in it. Breaks out only if tmux itself
# fails, so a broken config drops you to a plain shell instead of looping.
if [[ -z "$TMUX" && "$TERM" != "dumb" ]] && command -v tmux &>/dev/null; then
    mkdir -p ~/tmp
    while true; do
        if tmux list-sessions &>/dev/null; then
            tmux attach-session || break
        else
            tmux-sessionizer ~/tmp || break
        fi
    done
fi
