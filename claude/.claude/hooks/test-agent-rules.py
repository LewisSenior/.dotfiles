#!/usr/bin/env python3
"""Dry-run tests for agent-rules.py pre-tool: build a throwaway HOME of git repos
(origins, main checkouts, a worktree, a dirty checkout), pipe synthetic PreToolUse
events through the hook, and check each decision. Touches nothing outside a temp dir.

    python3 ~/.claude/hooks/test-agent-rules.py
"""
import json, os, subprocess, sys, tempfile
FIXTURE = r'''H="$1"
mkdir -p "$H"/{PineMedia,cyberscape,worktrees,origins,.config/claude}
mk() { # name dir
  git init -q --bare -b main "$H/origins/$1.git"
  git clone -q "$H/origins/$1.git" "$2" 2>/dev/null
  git -C "$2" commit -q --allow-empty -m init
  git -C "$2" push -q origin main
  git -C "$2" remote set-head origin main
}
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git config --global init.defaultBranch main 2>/dev/null || true
mk webapp "$H/PineMedia/webapp"
mk portal "$H/PineMedia/portal"
mk network "$H/PineMedia/network"
mk agent-skills "$H/PineMedia/agent-skills"
mk dotfiles "$H/.dotfiles"
mkdir -p "$H/PineMedia/network/.agents/skills/x" && echo s > "$H/PineMedia/network/.agents/skills/x/SKILL.md"
echo a > "$H/PineMedia/webapp/app.py"
git -C "$H/PineMedia/webapp" add app.py && git -C "$H/PineMedia/webapp" -c commit.gpgsign=false commit -qm app && git -C "$H/PineMedia/webapp" push -q
git -C "$H/PineMedia/webapp" worktree add -q -b fix/x "$H/worktrees/webapp/fix-x" origin/main
# an extra upstream commit so webapp main is behind after fetch
git clone -q "$H/origins/webapp.git" "$H/tmpclone"; git -C "$H/tmpclone" -c commit.gpgsign=false commit -q --allow-empty -m upstream; git -C "$H/tmpclone" push -q; rm -rf "$H/tmpclone"
# portal: dirty main checkout
echo wip > "$H/PineMedia/portal/wip.txt"; git -C "$H/PineMedia/portal" add wip.txt
'''
T = tempfile.mkdtemp(prefix="agent-rules-test.")
H = f"{T}/home"
HOOK = os.path.join(os.path.dirname(os.path.realpath(__file__)), "agent-rules.py")
GITENV = dict(os.environ, HOME=H, GIT_CONFIG_GLOBAL=f"{T}/gitconfig", GIT_AUTHOR_NAME="t",
              GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
open(f"{T}/gitconfig", "w").write("[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n")
subprocess.run(["bash", "-ec", FIXTURE, "fixture", H], check=True, env=GITENV)
PM = f"{H}/PineMedia"; WT = f"{H}/worktrees/webapp/fix-x"
def run(host, proj, tool, tinput, extra_env=None, cwd=None):
    env = dict(os.environ, HOME=H, AGENT_RULES_HOST=host, CLAUDE_PROJECT_DIR=proj, GIT_CONFIG_GLOBAL=f"{T}/gitconfig")
    env.pop("CLAUDE_LOCAL", None); env.update(extra_env or {})
    ev = {"hook_event_name": "PreToolUse", "cwd": cwd or proj, "tool_name": tool, "tool_input": tinput}
    r = subprocess.run([HOOK, "pre-tool"], input=json.dumps(ev), capture_output=True, text=True, env=env)
    if r.stderr: print("STDERR", r.stderr.strip())
    if not r.stdout.strip(): return None
    return json.loads(r.stdout)["hookSpecificOutput"]["permissionDecisionReason"]
cases = [
 # (label, host, project, tool, input, expect substring or None for allow, env)
 ("dev: edit main checkout -> worktree", "lewis-dev", f"{PM}/webapp", "Edit", {"file_path": f"{PM}/webapp/app.py"}, "start in a worktree", None),
 ("dev: edit in worktree -> allow", "lewis-dev", f"{PM}/webapp", "Edit", {"file_path": f"{WT}/app.py"}, None, None),
 ("dev: write new file in worktree -> allow", "lewis-dev", f"{PM}/webapp", "Write", {"file_path": f"{WT}/new/dir/x.py"}, None, None),
 ("dev: read own main -> allow", "lewis-dev", f"{PM}/webapp", "Read", {"file_path": f"{PM}/webapp/app.py"}, None, None),
 ("dev: read other repo -> cross", "lewis-dev", f"{PM}/webapp", "Read", {"file_path": f"{PM}/portal/wip.txt"}, "belongs to portal", None),
 ("dev: grep other repo -> cross", "lewis-dev", f"{PM}/webapp", "Grep", {"pattern": "x", "path": f"{PM}/portal"}, "belongs to portal", None),
 ("dev: glob abs other repo -> cross", "lewis-dev", f"{PM}/webapp", "Glob", {"pattern": f"{PM}/portal/**/*.py"}, "belongs to portal", None),
 ("dev: read skill dir in other repo -> allow", "lewis-dev", f"{PM}/webapp", "Read", {"file_path": f"{PM}/network/.agents/skills/x/SKILL.md"}, None, None),
 ("dev: write skill dir in other repo -> cross", "lewis-dev", f"{PM}/webapp", "Write", {"file_path": f"{PM}/network/.agents/skills/x/SKILL.md"}, "belongs to network", None),
 ("dev: read dotfiles from webapp -> allow", "lewis-dev", f"{PM}/webapp", "Read", {"file_path": f"{H}/.dotfiles/README"}, None, None),
 ("dev: edit dotfiles from webapp -> cross", "lewis-dev", f"{PM}/webapp", "Edit", {"file_path": f"{H}/.dotfiles/README"}, "belongs to dotfiles", None),
 ("dev: coordinator read repo -> cross", "lewis-dev", f"{H}", "Read", {"file_path": f"{PM}/webapp/app.py"}, "coordinator", None),
 ("dev: coordinator read /etc -> allow", "lewis-dev", f"{H}", "Read", {"file_path": "/etc/hostname"}, None, None),
 ("dev: repo only on other host -> cross", "lewis-dev", f"{PM}/webapp", "Read", {"file_path": f"{PM}/ghost/x"}, "belongs to ghost", None),
 ("dev: dotfiles edit main -> allow (stow)", "lewis-dev", f"{H}/.dotfiles", "Edit", {"file_path": f"{H}/.dotfiles/x"}, None, None),
 ("loki: edit worktree -> loki", "loki", f"{PM}/webapp", "Edit", {"file_path": f"{WT}/app.py"}, "runs on lewis-dev", None),
 ("loki: edit main -> loki first", "loki", f"{PM}/webapp", "Edit", {"file_path": f"{PM}/webapp/app.py"}, "runs on lewis-dev", None),
 ("loki: read repo -> allow", "loki", f"{PM}/webapp", "Read", {"file_path": f"{PM}/webapp/app.py"}, None, None),
 ("loki: CLAUDE_LOCAL edit worktree -> allow", "loki", f"{PM}/webapp", "Edit", {"file_path": f"{WT}/app.py"}, None, {"CLAUDE_LOCAL": "1"}),
 ("loki: CLAUDE_LOCAL edit main -> worktree", "loki", f"{PM}/webapp", "Edit", {"file_path": f"{PM}/webapp/app.py"}, "start in a worktree", {"CLAUDE_LOCAL": "1"}),
 ("loki: dotfiles edit -> allow", "loki", f"{H}/.dotfiles", "Edit", {"file_path": f"{H}/.dotfiles/x"}, None, None),
 ("loki: agent-skills edit -> allow", "loki", f"{PM}/agent-skills", "Write", {"file_path": f"{PM}/agent-skills/x"}, None, None),
 ("loki: edit local-repos -> protected", "loki", f"{H}", "Write", {"file_path": f"{H}/.config/claude/local-repos"}, "only the user", None),
 ("other host: edit worktree -> allow", "vps1", f"{PM}/webapp", "Edit", {"file_path": f"{WT}/app.py"}, None, None),
 # Bash
 ("bash: ls other repo -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "ls ~/PineMedia/portal/src"}, "belongs to portal", None),
 ("bash: relative ../portal -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "grep -r foo ../portal"}, "belongs to portal", None),
 ("bash: ssh into other repo -> cross", "loki", f"{PM}/webapp", "Bash", {"command": "ssh lewis-dev 'cd ~/PineMedia/portal && git log'"}, "belongs to portal", None),
 ("bash: own repo + worktree -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": f"cd ~/worktrees/webapp/fix-x && pytest"}, None, None),
 ("bash: run skill script -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "~/PineMedia/network/.agents/skills/x/run.sh router1"}, None, None),
 ("bash: ls ~/PineMedia -> allow", "lewis-dev", f"{H}", "Bash", {"command": "ls ~/PineMedia"}, None, None),
 ("bash: write local-repos -> protected", "loki", f"{H}", "Bash", {"command": "echo webapp >> ~/.config/claude/local-repos"}, "only the user", None),
 ("bash: cat local-repos -> allow", "loki", f"{H}", "Bash", {"command": "cat ~/.config/claude/local-repos"}, None, None),
 ("bash: cd network && skill script -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "cd ~/PineMedia/network && python3 .agents/skills/librenms/scripts/librenms.py devices"}, None, None),
 ("bash: skill script + other network file -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "cd ~/PineMedia/network && python3 .agents/skills/x/s.py && cat ~/PineMedia/network/configs/router1.rsc"}, "belongs to network", None),
 ("bash: cd network alone -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "cd ~/PineMedia/network && git log"}, "belongs to network", None),
 ("delegate: claude-agent naming other repo -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "claude-agent --wait ~/PineMedia/portal \"what does ~/PineMedia/portal/src do? && ls ../portal\""}, None, None),
 ("delegate: coordinator cd ~/tmp && claude-agent -> allow", "loki", f"{H}", "Bash", {"command": "cd ~/tmp && claude-agent --wait ~/PineMedia/portal 'q'"}, None, None),
 ("delegate: ls other repo then claude-agent -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "ls ~/PineMedia/portal; claude-agent ~/PineMedia/portal 'q'"}, "belongs to portal", None),
 ("delegate: cd other repo && claude-agent -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "cd ~/PineMedia/portal && claude-agent . 'q'"}, "belongs to portal", None),
 ("bash: multiline with other repo on line 2 -> cross", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "echo hi\ncat ~/PineMedia/portal/x"}, "belongs to portal", None),
 # git
 ("git: push main in PR repo -> deny", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git push origin main"}, "merges through PRs", None),
 ("git: bare push on main -> deny", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git push"}, "merges through PRs", None),
 ("git: push HEAD from worktree -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git push -u origin HEAD"}, None, None, WT),
 ("git: push -C worktree -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": f"git -C {WT} push -u origin HEAD"}, None, None),
 ("git: force push branch -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git push --force-with-lease origin fix/x"}, None, None),
 ("git: force push main dotfiles -> deny", "lewis-dev", f"{H}/.dotfiles", "Bash", {"command": "git push -f origin main"}, "Force-pushing main", None),
 ("git: +main refspec -> deny", "lewis-dev", f"{H}/.dotfiles", "Bash", {"command": "git push origin +HEAD:main"}, "Force-pushing", None),
 ("git: dotfiles push main -> allow", "lewis-dev", f"{H}/.dotfiles", "Bash", {"command": "git push"}, None, None),
 ("git: commit --no-verify -> deny", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git commit --no-verify -m x"}, "drop --no-verify", None),
 ("git: commit -nm -> deny", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git commit -nm x"}, "drop --no-verify", None),
 ("git: commit -am -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": "git commit -am 'fix: n things'"}, None, None),
 ("git: cd worktree && push -> allow", "lewis-dev", f"{PM}/webapp", "Bash", {"command": f"cd {WT} && git push"}, None, None),
 ("mcp tool -> allow", "loki", f"{PM}/webapp", "mcp__webapp__search", {"q": "x"}, None, None),
]
fails = 0
for c in cases:
    label, host, proj, tool, tin, want, env = c[:7]; cwd = c[7] if len(c) > 7 else None
    got = run(host, proj, tool, tin, env, cwd)
    ok = (got is None) if want is None else (got is not None and want in got)
    fails += not ok
    print(("PASS" if ok else "FAIL"), label, "" if ok else f"\n     got: {got}")
print(f"{len(cases)-fails}/{len(cases)} passed")
subprocess.run(["rm", "-rf", T])
sys.exit(1 if fails else 0)
