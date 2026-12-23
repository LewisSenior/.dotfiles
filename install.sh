#!/bin/bash
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Which desktop this machine runs. Omarchy (Arch + Hyprland) ships its own
# desktop, shell and terminal; anything else is the sway setup (Debian host +
# arch-sway container, or native Arch with sway). /usr isn't shared into the
# container, so it is detected as sway even on an Omarchy host.
# Headless machines (e.g. a remote dev VPS) use DOTFILES_PROFILE=server; it is
# never auto-detected, because a fresh desktop install looks headless too.
if [[ -n "${DOTFILES_PROFILE:-}" ]]; then
	PROFILE="$DOTFILES_PROFILE"
elif [[ -d /usr/share/omarchy ]]; then
	PROFILE=omarchy
else
	PROFILE=sway
fi

# Stow packages per profile. Every package directory must appear in exactly one
# list (checked below), so a new package can't silently land on the wrong desktop.
COMMON_PACKAGES=(claude git mcphub nvim onedrive opencode pgsql pi pipewire ranger ssh starship tmux wireplumber xwork)
SWAY_PACKAGES=(alacritty environment.d kanshi profile scripts sway systemd waybar zsh)
OMARCHY_PACKAGES=(bash herdr hypr omarchy remote-apps tmux-omarchy)
# The server profile reuses packages from the lists above rather than owning
# any: the terminal tools plus zsh (tmux's default-shell). ssh is left out
# because its config pins IdentityAgent to the local 1Password socket, which
# would shadow the agent forwarded over SSH.
SERVER_PACKAGES=(claude git mcphub nvim opencode pgsql pi ranger starship tmux xwork zsh)

listed="$(printf '%s\n' "${COMMON_PACKAGES[@]}" "${SWAY_PACKAGES[@]}" "${OMARCHY_PACKAGES[@]}" | sort)"
present="$(cd "$DOTFILES" && ls -d */ | tr -d / | sort)"
if [[ "$listed" != "$present" ]]; then
	echo "install.sh: package lists out of sync with the repo:" >&2
	diff <(echo "$listed") <(echo "$present") >&2 || true
	exit 1
fi

case "$PROFILE" in
omarchy)
	PACKAGES=("${COMMON_PACKAGES[@]}" "${OMARCHY_PACKAGES[@]}")
	# Omarchy provides the desktop and yay; only stow itself is missing. herdr
	# (the default multiplexer, see bash/.bashrc) comes from Omarchy's repo.
	command -v stow >/dev/null || sudo pacman -S --needed stow
	command -v herdr >/dev/null || sudo pacman -S --needed herdr
	;;
sway)
	PACKAGES=("${COMMON_PACKAGES[@]}" "${SWAY_PACKAGES[@]}")
	;;
server)
	PACKAGES=("${SERVER_PACKAGES[@]}")
	if command -v apt-get >/dev/null; then
		sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
			direnv \
			fzf \
			gh \
			git \
			starship \
			stow \
			tmux \
			zsh
	fi
	[[ "$(getent passwd "$USER" | cut -d: -f7)" == */zsh ]] || sudo chsh -s "$(command -v zsh)" "$USER"
	;;
*)
	echo "install.sh: unknown profile '$PROFILE' (omarchy, sway or server)" >&2
	exit 1
	;;
esac

if [[ "$PROFILE" == sway ]] && grep -qi '^ID=arch' /etc/os-release; then
	sudo pacman -Syu --needed \
	base \
	base-devel \
	alacritty \
	autoconf \
	automake \
	bitwarden \
	direnv \
	ffmpeg \
	firefox \
	fzf \
	git \
	github-cli \
	go \
	kanshi \
	man-pages \
  neovim \
  nvidia-utils \
  openssh \
  pavucontrol \
  playerctl \
  rsync \
  seatd \
  starship \
  stow \
  sway \
  tmux \
  tree \
  ttf-hack-nerd \
  waybar \
  wget \
  wlroots0.19 \
  wofi \
  xorg-setxkbmap \
  xorg-xauth \
  xorg-xprop \
  xorg-xwayland \
  zsh

	if ! command -v yay >/dev/null; then
		tmpdir="$(mktemp -d)"
		git clone https://aur.archlinux.org/yay.git "$tmpdir/yay"
		(cd "$tmpdir/yay" && makepkg -si)
	fi

	if ! command -v 1password >/dev/null; then
		curl -sS https://downloads.1password.com/linux/keys/1password.asc | gpg --import
		tmpdir="${tmpdir:-$(mktemp -d)}"
		git clone https://aur.archlinux.org/1password.git "$tmpdir/1password"
		(cd "$tmpdir/1password" && makepkg -si)
	fi
fi

# uv is installed from upstream, not tracked in this repo
if ! command -v uv >/dev/null; then
	curl -LsSf https://astral.sh/uv/install.sh | sh
fi

# Local-only configs: copy each tracked *.example to its real (gitignored)
# name if it doesn't exist yet, then fill in real values by hand.
while IFS= read -r example; do
	target="${example%.example}"
	if [[ ! -e "$target" ]]; then
		cp "$example" "$target"
		chmod 600 "$target"
		echo "created $target from $(basename "$example") — edit it with real values"
	fi
done < <(find "$DOTFILES" -name '*.example' -not -path "$DOTFILES/.git/*")

# Omarchy writes its own defaults for some files we replace (~/.bashrc,
# ~/.config/hypr/bindings.lua, ~/.config/tmux/tmux.conf,
# ~/.config/herdr/config.toml), and a server comes
# with distro defaults. Stow refuses to overwrite real files, so move them
# aside first.
if [[ "$PROFILE" == omarchy || "$PROFILE" == server ]]; then
	if [[ "$PROFILE" == omarchy ]]; then
		aside_packages=("${OMARCHY_PACKAGES[@]}")
	else
		aside_packages=("${SERVER_PACKAGES[@]}")
	fi
	stamp="$(date +%s)"
	for pkg in "${aside_packages[@]}"; do
		while IFS= read -r file; do
			target="$HOME/${file#"$DOTFILES/$pkg/"}"
			if [[ -e "$target" && ! -L "$target" ]]; then
				mv "$target" "$target.pre-dotfiles.$stamp"
				echo "moved $target aside to $target.pre-dotfiles.$stamp"
			fi
		done < <(find "$DOTFILES/$pkg" -type f)
	done
fi

# Symlink this profile's packages into $HOME. --restow prunes stale links on
# re-runs. Run from the repo root so .stowrc (--no-folding) applies.
cd "$DOTFILES"
stow --restow --target="$HOME" "${PACKAGES[@]}"

# Private work skills and rules for Claude Code live in their own repo, since
# this one is public. Stow it only where it's checked out; real files already in
# its way (skills copied in by hand) are moved aside first.
PRIVATE_SKILLS="$HOME/PineMedia/agent-skills"
if [[ -d "$PRIVATE_SKILLS/.claude" ]]; then
	stamp="$(date +%s)"
	while IFS= read -r file; do
		target="$HOME/${file#"$PRIVATE_SKILLS/"}"
		if [[ -e "$target" && ! -L "$target" ]]; then
			mv "$target" "$target.pre-agent-skills.$stamp"
			echo "moved $target aside to $target.pre-agent-skills.$stamp"
		fi
	done < <(find "$PRIVATE_SKILLS/.claude" -type f)
	stow --restow --dir="$(dirname "$PRIVATE_SKILLS")" --target="$HOME" "$(basename "$PRIVATE_SKILLS")"
fi

# NetworkManager dispatcher scripts must be root-owned real files, so they're
# copied rather than stowed. The script goes in wherever NetworkManager runs:
# its LAN and Proton VPN rules need no config. The bypass config holds real
# network names and prefixes (local-only), so it is copied only once it has
# been filled in from the example; until then the script runs without it.
NM_SRC="$DOTFILES/.host/networkmanager"
NM_ETC=/etc/NetworkManager
if command -v nmcli >/dev/null; then
	nm_changed=0
	if [[ -f "$NM_SRC/tailscale-bypass.conf" ]] \
		&& ! cmp -s "$NM_SRC/tailscale-bypass.conf" "$NM_SRC/tailscale-bypass.conf.example" \
		&& ! cmp -s "$NM_SRC/tailscale-bypass.conf" "$NM_ETC/tailscale-bypass.conf"; then
		sudo install -m 644 -o root -g root "$NM_SRC/tailscale-bypass.conf" "$NM_ETC/tailscale-bypass.conf"
		nm_changed=1
	fi
	if ! cmp -s "$NM_SRC/50-tailscale-bypass" "$NM_ETC/dispatcher.d/50-tailscale-bypass"; then
		sudo install -m 755 -o root -g root "$NM_SRC/50-tailscale-bypass" "$NM_ETC/dispatcher.d/50-tailscale-bypass"
		nm_changed=1
	fi
	if ((nm_changed)); then
		sudo systemctl enable --now NetworkManager-dispatcher.service
		# Apply now rather than at the next NetworkManager event
		sudo "$NM_ETC/dispatcher.d/50-tailscale-bypass"
		echo "installed tailscale-bypass dispatcher script"
	fi
fi

# systemd user units placed by stow still need enabling once
if [[ "$PROFILE" == sway ]] && command -v systemctl >/dev/null; then
	systemctl --user daemon-reload || true
	systemctl --user enable kanshi.service 2>/dev/null || true
fi
if [[ "$PROFILE" == omarchy ]] && command -v systemctl >/dev/null; then
	systemctl --user daemon-reload || true
	systemctl --user enable --now callmix.service 2>/dev/null || true
fi
