[[ -r "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"

# Local 1Password agent on the desktops. Over SSH (server profile) use the
# forwarded agent: a fresh login keeps the socket sshd hands over, which
# ~/.ssh/rc (run through this shell) links to ~/.ssh/agent.sock; tmux/herdr
# panes outlive their login, so they use that stable link instead. A server
# with no 1Password but that link (lewis-dev's herdr server, started by systemd
# with no SSH_CONNECTION) uses the link too; -L, as it dangles between logins.
if [[ -n "$SSH_CONNECTION" ]]; then
  if [[ -z "$TMUX" && -z "$HERDR_ENV" && -S "$SSH_AUTH_SOCK" ]]; then
    :
  elif [[ -S ~/.ssh/agent.sock ]]; then
    export SSH_AUTH_SOCK=~/.ssh/agent.sock
  fi
elif [[ ! -S ~/.1password/agent.sock && -L ~/.ssh/agent.sock ]]; then
  export SSH_AUTH_SOCK=~/.ssh/agent.sock
else
  export SSH_AUTH_SOCK=~/.1password/agent.sock
fi

# Canonical PATH for all zsh instances (login, interactive, scripts).
# typeset -U dedupes against whatever the session already provides.
# ~/.profile mirrors the system extras for the graphical login session.
typeset -U path
path=(
  "$HOME/bin"
  "$HOME/.local/bin"
  "$HOME/.local/bin/scripts"
  "$HOME/.local/bin/odin"
  "$HOME/.opencode/bin"
  $path
  /opt/nvim-linux-x86_64/bin
  /opt/Postman
  /usr/pgadmin4/bin
  /usr/sbin
  /snap/bin
)
