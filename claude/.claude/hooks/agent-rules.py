#!/usr/bin/env python3
"""Claude Code hooks that enforce where and how repo work happens.

    agent-rules.py pre-tool       PreToolUse: deny calls that break the rules below
    agent-rules.py session-start  SessionStart: fetch/pull the repo, report its state

The rules (the user-level CLAUDE.md states them for the agent; this enforces them):

  loki-local   On loki, repo files are not edited: repo work runs on lewis-dev.
               Exempt: STOW_REPOS, repos listed in LOCAL_REPOS_FILE, and sessions
               launched with CLAUDE_LOCAL=1 (only the user can set that).
  worktree     Files in a repo's main checkout are not edited; code changes start
               in a worktree made with `wt-new`. Exempt: STOW_REPOS.
  cross-repo   A session works only in the repo it started in. Another repo's files
               come from an agent started there (`claude-agent`). A session started
               outside any repo is a coordinator and reads no repo. Exempt for
               reads: READ_ANYWHERE and skill directories.
  git          No push to the default branch of a repo that merges through PRs, no
               force-push to any default branch, no --no-verify.

A guardrail against an agent's mistakes, not a boundary against crafted input: Bash
commands are scanned for paths by pattern, not parsed (see the pi gate's notes in
~/.dotfiles/CLAUDE.md for why that can be evaded). Only paths under REPO_ROOTS count
as repos, so plugin checkouts and caches elsewhere in $HOME are not repos here.

Any error inside the hook lets the call through (exit 0, a note on stderr): a broken
guard must not wedge every session.
"""

import json
import os
import re
import shlex
import socket
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
REPO_ROOTS = [HOME / "PineMedia", HOME / "cyberscape", HOME / "worktrees", HOME / ".dotfiles"]
WORKTREES = HOME / "worktrees"
# Stow packages live on every host: they are edited locally and commit to main.
STOW_REPOS = {"dotfiles", "agent-skills"}
READ_ANYWHERE = [HOME / ".dotfiles", HOME / "PineMedia" / "agent-skills", HOME / ".claude"]
SKILL_DIR = re.compile(r"/\.(claude|agents)/skills/")
LOCAL_REPOS_FILE = HOME / ".config" / "claude" / "local-repos"
LOCAL_HOST = "loki"
DEV_HOST = "lewis-dev"

FILE_WRITE_TOOLS = {"Edit", "Write", "NotebookEdit", "MultiEdit"}
FILE_READ_TOOLS = {"Read", "Grep", "Glob"}

GIT_ENV = dict(
    os.environ,
    GIT_TERMINAL_PROMPT="0",
    GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=8",
)


# ---------------------------------------------------------------- repo identity


class Repo:
    """A checkout under REPO_ROOTS. `name` is the main checkout's directory name,
    shared by all its worktrees and the same on every host."""

    def __init__(self, top, main_top, is_main):
        self.top = top  # this checkout's root (main checkout or a worktree)
        self.main_top = main_top  # the main checkout's root
        self.is_main = is_main
        self.name = canonical_name(main_top)

    @property
    def stow(self):
        return self.name in STOW_REPOS


def canonical_name(path):
    # ~/.dotfiles is the "dotfiles" repo, not ".dotfiles".
    return path.name.lstrip(".")


def under(path, root):
    try:
        path.relative_to(root)
        return True
    except ValueError:
        return False


def resolve(raw, cwd):
    """Absolute, symlink-resolved path for a path-ish string; None if not one."""
    s = raw.strip()
    if not s:
        return None
    s = re.sub(r"^(\$HOME|\$\{HOME\})(?=/|$)", str(HOME), s)
    s = os.path.expanduser(s)
    p = Path(s)
    if not p.is_absolute():
        p = Path(cwd) / p
    # realpath of the longest existing ancestor, then re-append the rest, so a
    # file about to be created still resolves through symlinked directories.
    p = Path(os.path.normpath(p))
    tail = []
    probe = p
    while not probe.exists() and probe != probe.parent:
        tail.append(probe.name)
        probe = probe.parent
    real = Path(os.path.realpath(probe))
    for part in reversed(tail):
        real = real / part
    return real


def repo_of(path):
    """The Repo containing `path`, or None outside REPO_ROOTS."""
    if path is None or not any(under(path, r) for r in REPO_ROOTS):
        return None
    probe = path
    while True:
        if any(probe == r for r in REPO_ROOTS) and probe != HOME / ".dotfiles":
            break  # reached a root without finding a checkout
        git = probe / ".git"
        if git.is_dir():
            return Repo(probe, probe, True)
        if git.is_file():
            main = main_top_of_worktree(git)
            if main is not None:
                return Repo(probe, main, False)
            return Repo(probe, probe, True)  # submodule or odd layout
        if probe == probe.parent:
            break
        probe = probe.parent
    return name_only_repo(path)


def main_top_of_worktree(gitfile):
    try:
        text = gitfile.read_text().strip()
    except OSError:
        return None
    if not text.startswith("gitdir:"):
        return None
    gitdir = Path(text.split(":", 1)[1].strip())
    if not gitdir.is_absolute():
        gitdir = (gitfile.parent / gitdir).resolve()
    common = gitdir
    commondir = gitdir / "commondir"
    if commondir.is_file():
        common = (gitdir / commondir.read_text().strip()).resolve()
    return common.parent if common.name == ".git" else None


def name_only_repo(path):
    """A path under a root that has no checkout on this host (a repo that only
    exists on the other machine, say) is still identified by its directory name."""
    for root in REPO_ROOTS:
        if root == HOME / ".dotfiles" or not under(path, root):
            continue
        parts = path.relative_to(root).parts
        if not parts:
            return None
        top = root / parts[0]
        repo = Repo(top, top, True)
        if root == WORKTREES and len(parts) >= 2:
            repo = Repo(root / parts[0] / parts[1], top, False)
        return repo
    return None


def session_repo(event):
    start = os.environ.get("CLAUDE_PROJECT_DIR") or event.get("cwd") or os.getcwd()
    return repo_of(resolve(start, "/"))


def read_exempt(path):
    return bool(SKILL_DIR.search(str(path))) or any(under(path, r) for r in READ_ANYWHERE)


def local_repos():
    try:
        lines = LOCAL_REPOS_FILE.read_text().splitlines()
    except OSError:
        return set()
    names = set()
    for line in lines:
        line = line.split("#", 1)[0].strip()
        if line:
            names.add(canonical_name(Path(os.path.expanduser(line))))
    return names


def hostname():
    # AGENT_RULES_HOST exists for the tests; hooks inherit Claude Code's own
    # environment, which a Bash command inside the session cannot change.
    return os.environ.get("AGENT_RULES_HOST") or socket.gethostname().split(".")[0]


def loki_local_ok(repo):
    return (
        hostname() != LOCAL_HOST
        or repo.stow
        or os.environ.get("CLAUDE_LOCAL") == "1"
        or repo.name in local_repos()
    )


# ---------------------------------------------------------------- deny messages


def tilde(path):
    s = str(path)
    return "~" + s[len(str(HOME)):] if s.startswith(str(HOME)) else s


def msg_loki(repo):
    return (
        f"Repo work runs on lewis-dev, and this session is on loki. Hand it off: "
        f"`claude-agent --handoff {tilde(repo.main_top)} \"<the user's request, plus what you've found so far>\"` "
        f"starts a Claude agent in that repo on lewis-dev (the repo-agents skill has the details). "
        f"Then tell the user the agent's name and stop. When the task needs something only loki has "
        f"(1Password desktop `op`, Claude in Chrome, USB or phone hardware, a Graph browser sign-in), "
        f"ask the user to relaunch with `CLAUDE_LOCAL=1 claude`."
    )


def msg_worktree(repo, path):
    return (
        f"{tilde(path)} is in the main checkout of {repo.name}; code changes start in a worktree. "
        f"Run `wt-new {tilde(repo.main_top)} <type>/<slug>` (e.g. fix/login-timeout); it prints the "
        f"worktree path, ~/worktrees/{repo.name}/<type>-<slug>. Make this edit under that path, and run "
        f"the repo's commands from there."
    )


def msg_cross(own, other, path):
    whose = f"started in {own.name}" if own else "started outside any repo, so it is a coordinator"
    return (
        f"This session {whose}; {tilde(path)} belongs to {other.name}. One repo per session: ask an agent "
        f"in that repo. `claude-agent --wait {tilde(other.main_top)} \"<question>\"` for a question or "
        f"research (prints its answer); `claude-agent {tilde(other.main_top)} \"<task>\"` for a change or "
        f"long work, then check back with `claude-agent --read <name>`. The repo-agents skill has the details."
    )


# ---------------------------------------------------------------- PreToolUse


def check_file_tool(event, tool, tinput, own):
    raw_paths = [tinput.get(k) for k in ("file_path", "notebook_path", "path")]
    if tool == "Glob" and tinput.get("pattern", "").startswith(("/", "~")):
        # The literal prefix of an absolute glob, up to its first wildcard.
        raw_paths.append(re.split(r"[*?\[{]", tinput["pattern"], maxsplit=1)[0])
    cwd = event.get("cwd") or os.getcwd()
    for raw in filter(None, raw_paths):
        path = resolve(raw, cwd)
        if tool in FILE_WRITE_TOOLS and protected(path, raw):
            return f"{tilde(LOCAL_REPOS_FILE)} is the user's own allowlist; only the user edits it."
        repo = repo_of(path)
        if repo is None:
            continue
        foreign = own is None or repo.name != own.name
        if foreign and not (tool in FILE_READ_TOOLS and read_exempt(path)):
            return msg_cross(own, repo, path)
        if tool in FILE_WRITE_TOOLS:
            if not loki_local_ok(repo):
                return msg_loki(repo)
            if repo.is_main and not repo.stow:
                return msg_worktree(repo, path)
    return None


def protected(path, raw):
    target = os.path.realpath(LOCAL_REPOS_FILE)
    return path is not None and (str(path) == target or str(path) == str(LOCAL_REPOS_FILE))


HOME_PATH = re.compile(
    r"(?:~|\$HOME|\$\{HOME\}|" + re.escape(str(HOME)) + r")/(?:PineMedia|cyberscape|worktrees|\.dotfiles)(?:/[^\s'\"`;|&()<>\\]*)?"
)
WRITE_VERBS = re.compile(r"(>|\btee\b|\bcp\b|\bmv\b|\bsed\s+-i|\brm\b|\bln\b|\binstall\b|\btruncate\b|\bpython|\bperl\b|\bdd\b)")


# Commands whose arguments name other repos on purpose: delegating to the
# agent there is what the cross-repo rule asks for.
DELEGATES = {"claude-agent"}
OPERATORS = {"&&", "||", ";", "|", "&", ";;", "|&", "(", ")"}


def bash_commands(command):
    """Split a script into simple commands (token lists), honouring quotes, so a
    quoted prompt stays one token and `a && b` is two commands."""
    lexer = shlex.shlex(command.replace("\n", " ; "), posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    try:
        tokens = list(lexer)
    except ValueError:
        tokens = command.split()
    commands, current = [], []
    for tok in tokens:
        if tok in OPERATORS or set(tok) <= set("&|;()"):
            if current:
                commands.append(current)
            current = []
        else:
            current.append(tok)
    if current:
        commands.append(current)
    return commands


def bash_paths(command, cwd):
    found = []
    for words in bash_commands(command):
        verb = next((w for w in words if not re.match(r"^\w+=", w)), "")
        if Path(verb).name in DELEGATES:
            continue
        for tok in words:
            found += [m.group(0) for m in HOME_PATH.finditer(tok)]
            tok = tok.split("=", 1)[1] if re.match(r"^-{0,2}[\w.-]+=", tok) else tok
            if tok.startswith(("../", "./")) or tok == "..":
                found.append(tok)
    return [p for p in (resolve(f, cwd) for f in found) if p is not None]


def check_bash(event, command, own):
    cwd = event.get("cwd") or os.getcwd()
    if "local-repos" in command and ".config/claude" in command and WRITE_VERBS.search(command):
        return f"{tilde(LOCAL_REPOS_FILE)} is the user's own allowlist; only the user edits it."
    # Skills such as the network repo's run their scripts from that repo's root
    # (`cd ~/PineMedia/network && python3 .agents/skills/x/scripts/y.py`) and
    # apply from any session, so a bare repo root counts as part of running a skill.
    runs_skill = bool(re.search(r"\.(agents|claude)/skills/", command))
    for path in bash_paths(command, cwd):
        repo = repo_of(path)
        if repo is None or read_exempt(path):
            continue
        if runs_skill and path == repo.top:
            continue
        if own is None or repo.name != own.name:
            return msg_cross(own, repo, path)
    return check_git(command, cwd)


SEGMENT_SPLIT = re.compile(r"&&|\|\||[;|\n]")


def check_git(command, cwd):
    here = cwd
    for segment in SEGMENT_SPLIT.split(command):
        try:
            words = shlex.split(segment)
        except ValueError:
            words = segment.split()
        while words and re.match(r"^\w+=", words[0]):
            words = words[1:]
        if not words:
            continue
        if words[0] == "cd" and len(words) > 1:
            target = resolve(words[1], here)
            here = str(target) if target else here
            continue
        if Path(words[0]).name != "git":
            continue
        args = words[1:]
        gitdir = here
        while args and args[0].startswith("-"):
            opt = args.pop(0)
            if opt in ("-C", "-c", "--git-dir", "--work-tree") and args:
                val = args.pop(0)
                if opt == "-C":
                    target = resolve(val, gitdir)
                    gitdir = str(target) if target else gitdir
        if not args:
            continue
        sub, rest = args[0], args[1:]
        if sub == "commit" and no_verify(rest, short_n=True):
            return "Commits run the repo's hooks: drop --no-verify (-n) and fix what the hook reports."
        if sub == "push":
            reason = check_push(rest, gitdir)
            if reason:
                return reason
    return None


def no_verify(args, short_n):
    for a in args:
        if a == "--no-verify":
            return True
        if short_n and re.match(r"^-[a-zA-Z]*n[a-zA-Z]*$", a) and not a.startswith("--"):
            return True
    return False


def git_out(gitdir, *args):
    try:
        r = subprocess.run(["git", "-C", gitdir, *args], capture_output=True, text=True, timeout=5, env=GIT_ENV)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def default_branch(gitdir):
    ref = git_out(gitdir, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    return ref.split("/", 1)[1] if "/" in ref else None


def check_push(args, gitdir):
    if no_verify(args, short_n=False):
        return "Pushes run the repo's hooks: drop --no-verify and fix what the hook reports."
    force = any(a in ("-f", "--force") or a.startswith("--force-with-lease") for a in args)
    positional = [a for a in args if not a.startswith("-")]
    refspecs = positional[1:]
    force = force or any(r.startswith("+") for r in refspecs)
    default = default_branch(gitdir)
    defaults = {default} if default else {"main", "master"}
    current = git_out(gitdir, "rev-parse", "--abbrev-ref", "HEAD")
    dests = []
    for r in refspecs or ["HEAD"]:
        r = r.lstrip("+")
        dest = r.split(":", 1)[1] if ":" in r else r
        dest = dest.removeprefix("refs/heads/")
        dests.append(current if dest == "HEAD" else dest)
    mirror = any(a in ("--all", "--mirror") for a in args)
    hits_default = mirror or any(d in defaults for d in dests)
    if not hits_default:
        return None
    repo = repo_of(Path(gitdir))
    branch = (defaults & set(dests)) or defaults
    branch = sorted(branch)[0]
    if force:
        return f"Force-pushing {branch}, the default branch, is not done here. Push a branch and open a PR (ship-it skill)."
    if repo is not None and not repo.stow:
        return (
            f"{repo.name} merges through PRs, so {branch} is not pushed to directly. Commit on a branch in a "
            f"worktree (`wt-new`), push that branch, and open a PR (ship-it skill)."
        )
    return None


def pre_tool(event):
    tool = event.get("tool_name", "")
    tinput = event.get("tool_input") or {}
    own = session_repo(event)
    if tool == "Bash":
        reason = check_bash(event, tinput.get("command", ""), own)
    elif tool in FILE_WRITE_TOOLS | FILE_READ_TOOLS:
        reason = check_file_tool(event, tool, tinput, own)
    else:
        reason = None
    if reason:
        print(json.dumps({
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": reason,
            }
        }))


# ---------------------------------------------------------------- SessionStart


def git(top, *args, timeout=20):
    return subprocess.run(["git", "-C", str(top), *args], capture_output=True, text=True, timeout=timeout, env=GIT_ENV)


def repo_state(repo):
    """Fetch, fast-forward a clean main checkout on its default branch, and describe it."""
    notes = []
    try:
        fetched = git(repo.top, "fetch", "--quiet", "--prune", "origin")
        if fetched.returncode != 0:
            err = " ".join(fetched.stderr.split())[:200]
            notes.append(f"`git fetch` failed, so that state may be stale: {err}")
    except subprocess.TimeoutExpired:
        notes.append("`git fetch` timed out, so that state may be stale.")
    default = default_branch(str(repo.top)) or "main"
    status = git(repo.top, "status", "--porcelain=v1", "--branch").stdout.splitlines()
    head = status[0] if status else ""
    files = status[1:]
    staged = sum(1 for f in files if f[0] not in " ?")
    unstaged = sum(1 for f in files if len(f) > 1 and f[1] not in " ?")
    untracked = sum(1 for f in files if f.startswith("??"))
    branch = git(repo.top, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    behind = ahead = 0
    counts = git(repo.top, "rev-list", "--left-right", "--count", f"HEAD...origin/{default}").stdout.split()
    if len(counts) == 2:
        ahead, behind = int(counts[0]), int(counts[1])
    dirty = staged or unstaged
    pulled = 0
    if repo.is_main and branch == default and not dirty and behind and not ahead:
        pull = git(repo.top, "merge", "--ff-only", "--quiet", f"origin/{default}")
        if pull.returncode == 0:
            pulled, behind = behind, 0
        else:
            notes.append("Fast-forward failed: " + " ".join(pull.stderr.split())[:200])
    where = "main checkout" if repo.is_main else f"worktree {tilde(repo.top)}"
    summary = f"{repo.name} ({where}, branch {branch}, default {default})"
    facts = []
    if pulled:
        facts.append(f"pulled {pulled} commit(s) from origin/{default}")
    if ahead or behind:
        facts.append(f"{ahead} ahead / {behind} behind origin/{default}")
    if dirty:
        facts.append(f"{staged} staged and {unstaged} unstaged file(s)")
    if untracked:
        facts.append(f"{untracked} untracked file(s)")
    facts = facts or ["clean and up to date"]
    return summary, facts, notes, bool(dirty), default


def session_start(event):
    if event.get("source") == "compact":
        return
    cwd = resolve(event.get("cwd") or os.getcwd(), "/")
    repo = repo_of(cwd)
    lines = []
    if repo is None:
        lines.append(
            "This session started outside any repo, so it is a coordinator: work that needs a repo's files "
            "goes to an agent started in that repo (repo-agents skill)."
        )
    elif not loki_local_ok(repo):
        lines.append(
            f"This session is on loki in {repo.name}. Repo work runs on lewis-dev: unless the task needs "
            f"something only loki has (1Password desktop `op`, Claude in Chrome, USB or phone hardware, a "
            f"Graph browser sign-in), hand it off now with `claude-agent --handoff {tilde(repo.main_top)} "
            f"\"<request>\"` (repo-agents skill). Edits to this repo are blocked here."
        )
    elif not Path(repo.top).exists():
        pass
    else:
        summary, facts, notes, dirty, default = repo_state(repo)
        lines.append(f"Repo state at session start: {summary}: " + "; ".join(facts) + ".")
        lines.extend(notes)
        role = os.environ.get("CLAUDE_AGENT_ROLE")
        if dirty and repo.is_main and not repo.stow:
            if role == "dirty":
                lines.append(
                    "You are the resolver for this uncommitted work. Work out what it is and where it came "
                    "from, then commit it on a branch via ship-it, or stash it under a descriptive name, or "
                    "ask the user. Ask before discarding anything."
                )
            else:
                lines.append(
                    "The main checkout holds uncommitted work that isn't this session's. Leave those files "
                    f"alone. For a read-only request, mention the work in your answer and go on. Otherwise, "
                    f"before anything else, start its resolver: `claude-agent --dirty {tilde(repo.main_top)}` "
                    "(no --wait), then do this task in a fresh worktree (`wt-new`), which branches from "
                    f"origin/{default} without that work."
                )
    if lines:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": "\n".join(lines)}}))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        event = json.load(sys.stdin)
        {"pre-tool": pre_tool, "session-start": session_start}[mode](event)
    except Exception as exc:  # a broken guard must not wedge the session
        print(f"agent-rules {mode}: {type(exc).__name__}: {exc}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
