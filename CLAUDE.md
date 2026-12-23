# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

Personal Linux dotfiles repository for an Arch Linux/Wayland development environment, managed using **GNU Stow** for symlink-based configuration deployment. Designed for both native Arch installations and Distrobox containerized environments.

## Deployment Commands

```bash
# Desktop host bootstrap (podman, seatd, greetd) — run on the workstation
sudo ./pre-req.sh

# Run inside container or on native Arch system
./install.sh

# Gaming environment (separate container with gamescope)
./steam.sh

# Cloud VM bootstrap for the remote/waypipe container
sudo ./vm-pre-req.sh
```

### Manual Stow Operations

From the repository root (`~/.dotfiles`):
```bash
stow -D <folder>    # Remove existing symlinks
stow <folder>       # Deploy symlinks to $HOME
```

## Architecture

### Directory Structure

Each top-level directory is a stow package that deploys to `$HOME`:
- Directories containing `.config/` deploy to `~/.config/`
- Directories containing `.local/` deploy to `~/.local/`
- Other dotfiles deploy directly to `~`

### Core Components

| Directory | Purpose |
|-----------|---------|
| **nvim** | Neovim config (lazy.nvim plugin manager, Lua-based) |
| **sway** | Wayland compositor (primary WM) |
| **herdr** | Default terminal multiplexer on Omarchy, bound like tmux — see below |
| **tmux** | Fallback multiplexer with sessionizer script (`DOTFILES_MUX=tmux`) |
| **zsh** | Shell config with Starship prompt |
| **alacritty** | GPU-accelerated terminal |
| **waybar** | Status bar (jsonc config) |
| **scripts** | Custom utilities in `~/.local/bin/scripts/` |
| **pi** | pi.dev agent config + hand-written extensions — see below |
| **claude** | Claude Code settings, global `CLAUDE.md` and generic skills — see below |

### claude (Claude Code)

`claude/.claude/` deploys to `~/.claude/`: `settings.json`, the user-level `CLAUDE.md` (rules
for every session), and generic skills in `skills/`. Most of those skills are copied from
`mattpocock/skills` (see `skills/UPSTREAM-mattpocock.md`, MIT licence alongside); `ship-it` and
`find-session` are hand-written.

This repo is public, so work skills and rules (anything naming Pine Media systems) live in the
private `~/PineMedia/agent-skills`, a stow package of its own. `install.sh` stows it after the
profile's packages, only where that checkout exists. Its `.claude/rules/*.md` load as user-level
rules for every project, so nothing here has to reference them. A skill for one repo belongs in
that repo's `.claude/skills/`.

#### Operating rules: CLAUDE.md states them, hooks enforce them

The "Where work runs" section of `claude/.claude/CLAUDE.md` holds the rules; anything the
harness can check mechanically is also a hook, so it holds when the agent forgets. The
`repo-agents` skill is the how-to the deny messages point at.

| Rule | Where it lives | Why there |
|------|----------------|-----------|
| Repo work runs on lewis-dev, not loki | rule + PreToolUse (file writes only) | the hook can't see *why* a task is on loki (op, Chrome, USB), so only writes are blocked and the exceptions are a rule |
| Long-running work on lewis-dev | rule only | no hook can know how long something will take |
| Pull before work; dirty main checkout → resolver session | SessionStart | runs before the first prompt, so it can't be skipped |
| Code changes in a worktree | PreToolUse | "is this file in a main checkout" is a filesystem fact |
| One repo per session | rule + PreToolUse | paths are checkable; *asking the other repo's agent* is the skill |
| ship-it | skill + PreToolUse git guard | the workflow is judgement (hunks, PR body, CI fixes); the hook only enforces no push to a PR repo's default branch, no force-push to any default branch, no `--no-verify` |

`claude/.claude/hooks/agent-rules.py` is both hooks (`pre-tool`, `session-start`); its
docstring defines each rule. Behaviour worth knowing before changing it:

- **The same `settings.json` runs on loki and lewis-dev**, so the loki rule keys on
  `hostname` = `loki`; other hosts get every rule except that one.
- **Repos are only what's under `~/PineMedia`, `~/cyberscape`, `~/worktrees` and
  `~/.dotfiles`**, identified by the main checkout's directory name. Worktrees share their
  repo's identity, and a path for a repo that only exists on the other host still counts.
- **Exemptions**: `dotfiles` and `agent-skills` are stow packages, so they're edited locally
  and commit on main. Any session can *read* them, `~/.claude`, and any repo's
  `.claude/skills/` or `.agents/skills/`. It can also `cd` to a repo root to run that repo's
  skill scripts, since the network skills work that way.
- **Overrides only the user can set**: `CLAUDE_LOCAL=1 claude` lifts the loki rule for one
  session, and `~/.config/claude/local-repos` (untracked, one path per line, `#` comments)
  lifts it for a repo. The hook refuses edits to that file.
- **It fails open.** An exception inside the hook lets the call through with a note on
  stderr, because a broken guard would otherwise wedge every session. Like the pi gate, it
  scans Bash for paths by pattern and is a guardrail, not a boundary.
- **Tests**: `python3 claude/.claude/hooks/test-agent-rules.py` builds a throwaway HOME of git
  repos and checks every decision. `AGENT_RULES_HOST` fakes the hostname. Hooks inherit
  Claude Code's environment, so a Bash command in a session can't set it.

The scripts, in `claude/.local/bin/scripts/`:

| Script | Does |
|--------|------|
| `claude-agent` | starts or prompts a named Claude agent in a repo through herdr (always lewis-dev unless `--local`): one workspace per repo, one tab per agent, reused by name. `--wait` returns its answer; `--handoff`, `--dirty` (sets `CLAUDE_AGENT_ROLE=dirty`, which the session-start hook reads), `--read`, `--wait-for`, `--list` |
| `wt-new` | `~/worktrees/<repo>/<type>-<slug>` on branch `<type>/<slug>` from fresh `origin/<default>`, untracked, opened as herdr workspace `<repo>:<slug>` |
| `wt-prune` | dry run by default; `--yes` removes clean worktrees whose branch is merged or whose upstream is gone, plus the local branch and herdr workspace. A never-pushed branch is always kept |

### Neovim Plugin Architecture

Plugins are defined in `/nvim/.config/nvim/lua/lewis/plugins/` as modular Lua specs:
- `lsp.lua` - Mason-managed LSP servers (intelephense, basedpyright, bashls)
- `telescope.lua` - Fuzzy finder
- `harpoon.lua` - Quick file navigation
- `copilot.lua`, `codecompanion.lua` - AI assistance
- Leader key: Space

### Custom Scripts

Located in `scripts/.local/bin/scripts/`:
- `tmux-sessionizer` - Fuzzy project session launcher (searches ~/PineMedia, ~/cyberscape, ~/.dotfiles, ~/, ~/tmp); `herdr-sessionizer` is its herdr port
- `sway-launch` - Sway wrapper applying the NVIDIA proprietary-driver workarounds
- `callmix-setup.sh` - PipeWire virtual audio sink for call recording

### herdr (default multiplexer) and tmux (fallback)

Every interactive shell attaches a multiplexer: herdr where it is installed
(Omarchy's repo only), tmux otherwise. `DOTFILES_MUX=tmux` in `~/.bashrc`
(Omarchy) or `~/.zshrc` (sway/server) switches back; nothing tmux-related was
removed. The VPS binding (`SUPER+SHIFT+RETURN`) stays tmux.

**lewis-dev as a herdr machine.** lewis-dev (Debian) runs a headless herdr
server that the desktop herdr drives as a saved SSH machine (`herdr machine
add lewis-dev`), so its workspaces sit in the local sidebar alongside local
ones; `herdr --machine lewis-dev …` targets it from scripts. Host-local, untracked:

| On lewis-dev | Why |
|--------------|-----|
| `~/.local/bin/herdr` | upstream release binary (no Debian package); `herdr update` there |
| `~/.config/systemd/user/herdr-server.service` + linger | the server outlives logouts and reboots |
| `~/.zprofile`: `export DOTFILES_MUX=tmux` | SSH logins still land in tmux, not a nested herdr TUI |

Its panes get the forwarded agent through `~/.ssh/agent.sock` (see `.zshenv`):
the systemd-started server has no `SSH_CONNECTION`, and herdr's own SSH
connection (`ForwardAgent yes`) is what keeps that link live.

Custom commands (`prefix+f` and the rest) run on the machine the TUI is showing, so the
sessionizer there lists that machine's own tabs and folders. herdr 0.9.5 has no API to switch
the TUI's machine, so `herdr-machine-picker` (Hyprland `SUPER+ALT+M`, not a herdr key, so it
works from lewis-dev too) opens a floating fzf of machines and then *types* `prefix+s`, Up/Down
to the target machine's focused workspace, Enter into the herdr window with `wtype`. It
assumes the picker walks Local then saved machines in catalog order, skipping disconnected
ones, starting from the current workspace. `prefix+g` (Goto) also crosses machines by hand.

`herdr/.config/herdr/config.toml` mirrors `tmux/.tmux.conf` key for key (session →
workspace, window → tab). The binds that ran tmux scripts call herdr ports in
`herdr/.local/bin/scripts/`:

| tmux | herdr |
|------|-------|
| `tmux-sessionizer` (f/t/H, nvim `<C-f>`) | `herdr-sessionizer` — dir → workspace named after it |
| `tmux-join-pane` (J/V), `break-pane` (B) | `herdr-join-pane`, `herdr-break-pane` |
| `tmux-kill-default-windows` (x) | `herdr-kill-default-tabs` |
| `tmux-popup-persist` (m/p) | `herdr-popup-persist` |
| `tmux-window-name` + `\033k` rename | `herdr-tab-name` (shell hooks; `--default` for new tabs) |
| `tmux-env-*` pane options | `herdr-env` — pane metadata tokens; shares `~/.config/tmux-env-hosts` |

The shell hooks (`ssh`/`psql` wrappers, `pgc`, `.psqlrc`) dispatch on `$TMUX` vs
`$HERDR_ENV`, so the same rc works under either. herdr can't colour a tab-bar
command, so the PRODUCTION/TESTING tag is plain text (`▲`/`●`).

`herdr-tab-name --default` waits for herdr's own label before renaming: the TUI's
new-tab key labels a tab with a number, then its directory name, and that second
label overwrites any rename that landed first.

### pi (pi.dev agent)

`pi/.pi/` deploys to `~/.pi/`. Only hand-written config is tracked; pi's own state
stays in `$HOME`:

| Tracked | Not tracked (see `.gitignore`) |
|---------|-------------------------------|
| `agent/settings.json` — packages, default provider/model | `agent/auth.json` — credential store |
| `agent/extensions/permission-gate.ts` — bash/write gate | `agent/sessions/` — transcripts (work content) |
| `agent/extensions/gate-policy.json.example` — policy shape | |
| `agent/extensions/claude-code-aliases.ts` | `agent/npm/`, `agent/bin/` — fetched by pi |
| `agent/extensions/sandbox.json` — network/fs allowlist | `agent/extensions/sandbox/` — vendored upstream example |
| `web-search.json` | `agent/gate-requests/` — parked escalations; a recorded command can carry a credential |
| | `agent/extensions/gate-policy.json` — what an unattended agent may do here; may carry the judge secret |
| | `agent/cc-cli-logs/` — provider request/response logs (work content) |
| | `agent/models-store.json` — pi state |

Two things this package depends on:

- **`--no-folding` in `.stowrc` is load-bearing.** It keeps `~/.pi/agent/` a real
  directory with per-file symlinks. Fold it and `~/.pi` becomes one symlink into this
  repo — pi would then write `auth.json` and `sessions/` **into a public checkout**.
  Stow reads `.stowrc` from the *current directory* (`man stow`, RESOURCE FILES), so
  this only applies when stow runs from the repo root — `install.sh` does (`cd
  "$DOTFILES"`), but `stow -d ~/.dotfiles -t ~ pi` from elsewhere silently folds.
  `~/.stowrc` carries `--no-folding` as well to close that gap; it is untracked, so a
  fresh machine has only the repo copy until it is recreated. The `.gitignore` block
  is the portable half of the defence.
- **`settings.json` is mutable.** pi rewrites it with a plain `writeFileSync`
  (no temp-file-and-rename), so it writes *through* the symlink and the link survives —
  but `pi install` and version bumps (`lastChangelogVersion`) will show up as repo diffs.

`permission-gate.ts` prompts only in the TUI (`ctx.mode === "tui"`; `ctx.hasUI` is
true in RPC mode too, so gating on it made shim-driven runs block forever on a
dialog nobody would answer). Everywhere else each rule id resolves through
`gate-policy.json` to allow | deny | escalate, with an optional judge to grade the
specific command. It fails closed: a missing or malformed policy denies everything,
an unknown verdict floors to deny, and an unreachable judge parks the call rather
than approving it. `gate-policy.json.example` documents the file's shape.

#### What this gate is, and what it is not

It is a guardrail against an agent's **mistakes**. It is **not** a boundary against
crafted input, and must not be relied on as one. It matches regexes over shell text
that it tokenises itself, and that tokenisation is defeatable:

| Evasion | Effect |
|---------|--------|
| `r'm' -rf /`, `d'd' of=/dev/sda`, `'sudo' x` | **no findings at all** — `splitQuotes()` blanks quoted runs out of the text every rule matches against, so splitting a command *name* across a quote boundary hides it. This defeats the DENY tier too |
| `mysql -e 'DROP TA'"BLE users"` | `ARG_ASK` tests each quoted run separately; bash concatenates adjacent ones into a single word |
| `echo x > "/etc/passwd"` | `sensitive-redirect` scans for an unquoted target |

Fixing these properly needs a real shell parser rather than a split-and-match pass;
they are recorded here rather than fixed. Note the threat model this is scoped to —
a well-intentioned agent will not write `r'm'`, and every one of these requires
deliberate construction.

Rules that must not be missed carry `raw: true` and are additionally matched against
the whole unsplit script, which sidesteps the tokeniser entirely. `DENY` gets the
same second pass. Heredoc bodies are stripped from it, so writing a file that merely
*mentions* `rm -rf /` is not itself an unappealable denial.

**`agent-selfconfig` protects the gate from the agent it governs.** Writing an
allow-everything `gate-policy.json` tripped no rule at all, and `loadPolicy()`
re-reads per decision — so one unremarkable redirect left the next tool call, and
every one after it, ungoverned. `SELF_PROTECTED` now covers `~/.pi/agent/`, `~/.ssh/`,
`authorized_keys` and shell rc files across both the redirect scan and the write/edit
path, and the rule catches the non-redirect routes (`cp`, `mv`, `sed -i`, `tee`).

Known and unfixed: **"Allow for this session" in the TUI is keyed on the rule id
alone.** Approving `rm -rf ./build` that way adds `rm-recursive` to the allow-set, so
every later recursive delete in that session runs with no prompt — `rm -rf ~/.ssh`
included. It is filtered before the interactive/headless split, so a grant also
short-circuits the headless lane. Scope it to the command, or drop the option to
"allow once", if that trade is not what you want.

**For enforcement rather than detection, use the sandbox extension** — `sandbox.json`
already carries a network and filesystem allowlist, and the vendored
`extensions/sandbox/` wraps `@anthropic-ai/sandbox-runtime`. It is currently
`"enabled": false`. Kernel-enforced write confinement does not care how the command
was spelled, which is exactly the property this file cannot have.

A containment feature — relaxing verdicts for commands whose operands provably
resolve under `ctx.cwd` — was built and **removed** as unsound. Static analysis of a
shell script cannot establish that property: `ln -s /anywhere ./x && rm -rf ./x/y`
trips no rule and plants the symlink it then traverses, so the filesystem at analysis
time is not the filesystem at execution time. Beyond that, `toCommands()` splits on
`$(`, backtick and braces *as segment separators*, so `rm -rf ./sub/$(echo ../../x)`
left a truncated, genuinely-inside-cwd operand; and `path.resolve()` folds `..`
lexically, so `symlink/../x` escaped before any `realpath()` ran. Don't rebuild it
without kernel enforcement underneath.

### Container Architecture

The containerized sway desktop (`.host/`) runs on rootless podman, not Distrobox:
- `--systemd=always --userns=keep-id --user 0` — full systemd as PID 1
- GPU via NVIDIA Container Toolkit / CDI (`--device nvidia.com/gpu=all`)
- Input via host `seatd` (fds passed over the socket); `/dev/input` is
  deliberately never mounted, so container apps cannot read raw evdev
- USB hotplug via a udev-maintained staging dir — see below

### USB Hotplug Passthrough

podman resolves devices at `podman run` time, so anything plugged in later is
invisible to a running container. Two halves work around this:

| Piece | Runs on | Role |
|-------|---------|------|
| `.host/udev/99-container-devices.rules` | host | allowlists device classes |
| `.host/bin/container-device-export` | host | mknods staged nodes into `/run/container-devices` + ACLs them to your uid |
| `.host/systemd/container-devices.service` | host | mounts the staging tmpfs at boot, replays what's already plugged in |
| `.host/containers/arch-sway/container-device-mirror.sh` | container | bind-mounts staged nodes onto their real `/dev` paths |

Allowlist: USB bus nodes, hidraw, USB serial (`ttyUSB*`/`ttyACM*`), webcams,
USB storage. To add a class, edit the `.rules` file — but read the security
note at the top of `container-device-export` first.

### Remote Container (cloud VM + waypipe)

`.host/containers/arch-remote/` is a **sibling** of `arch-sway`, not a variant.
The desktop image exists to be a compositor on real hardware; this one runs
Wayland clients that are displayed elsewhere, so it has no sway/waybar/wofi, no
seatd, no `/dev/dri`, no udev, no device passthrough and no audio stack —
waypipe forwards no audio at all.

```bash
sudo ./vm-pre-req.sh                            # podman, subuid, lingering
.host/containers/arch-remote/build.sh           # prompts; --apps full|base
arch-remote-run                                 # prompts; --port, --electron
# from the laptop:
waypipe ssh -p 2222 lewis@vm alacritty
```

Both scripts are interactive when run bare and fully flag-driven otherwise
(`--yes`), so they also work from cloud-init or a systemd unit.

| Decision | Why |
|----------|-----|
| `--net=host` by default, `--net bridge` available | host netns is the chosen default; note that under it **every** port the container binds is public on the VM's address, not just sshd |
| sshd port comes from a generated drop-in, never the image | under host netns there is no translation layer, so sshd must bind the real port itself; keeping it out of the image leaves the port a runtime flag |
| The image ships **no** `Port` directive at all | sshd *accumulates* `Port` lines rather than overriding them. A `Port 22` in the image plus `Port 2222` in the drop-in makes sshd listen on both, and binding 22 collides with the VM's own sshd — taking the whole daemon down. `sshd -t` reports that config as valid, so it fails only at bind time |
| Refuses `--net host` with port 22 or any port <1024 | rootless podman cannot bind privileged ports, and 22 would collide with the VM's sshd |
| Host keys in `~/.local/share/arch-remote/ssh` | baked-in keys would ship a private key with the image; regenerating per start trips known_hosts on every restart |
| Key-only auth, `AllowUsers`, no root | the port faces the internet the moment it is published |
| `--cap-add=sys_admin` behind `--electron` | bitwarden/1password need it for their SUID sandbox; not a default on an internet-facing box |
| `loginctl enable-linger` | otherwise the container dies when you log out of the VM |

Usernames are hardcoded to `lewis` in `sshd-container.conf` and
`runtime-dir.conf`, matching the existing convention in `arch-sway`
(`container-device-groups.sh`, `sway.service`).

## Key Bindings Reference

**Sway**: Mod key = Super (Windows key), terminal = Alacritty, launcher = wofi
**Tmux / herdr**: Prefix = Ctrl+A, vim-style navigation (h/l tabs, j/k workspaces) — same keys in both
**Zsh**: Ctrl+T (sessionizer), Ctrl+H (sessionizer home), Ctrl+S (sessionizer ~/tmp)
