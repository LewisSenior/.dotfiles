---
name: repo-agents
description: Start or prompt a Claude agent in another repo, or on lewis-dev, through herdr with `claude-agent`. Use when a hook denies a call as cross-repo or loki-local, when the task needs another repo's code or docs, or when session start reports uncommitted work in the main checkout.
---

# Agents in other repos

Each repo's work belongs to an agent started in that repo, on lewis-dev. `claude-agent` (in
`~/.local/bin/scripts/`) starts one in a herdr tab and prompts it: one workspace per repo,
one tab per agent, from any host. `claude-agent --help` lists the flags.

The agent starts with no context. Write each prompt **self-contained**: the goal, what is
already known, what to send back, and when it is done.

## Pick the branch

**Question or research in another repo** (how does X work, where is Y defined, what does
the API return): run `claude-agent --wait <repo> "<question>"`. It blocks until the agent
settles and prints its screen; the agent's last message is the answer. Cite it as that
repo's agent's answer, and for facts you'll act on, ask it for file paths and line numbers.
Done when the answer is in hand, or the agent says it can't answer.

**A change or long work in another repo**: run `claude-agent <repo> "<task>"` without
`--wait`, then arm a watch: `claude-agent --wait-for <name> <minutes>` as a background
command, which exits when the agent settles. Carry on with your own task meanwhile. When it
exits, read the result and report it.

**Handing this task off** (a hook said repo work runs on lewis-dev): run
`claude-agent --handoff <repo> "<prompt>"`. The prompt is the user's request word for word,
then what you've found so far, so the agent starts where you stopped. Then tell the user
the agent's name and where to find it (herdr, machine lewis-dev, workspace `<repo>`, tab
`<repo>-handoff`), and stop.

**Uncommitted work in the main checkout** (session start says so): run
`claude-agent --dirty <repo>`, which starts `<repo>-dirty` to resolve it. Then do your own
task in a worktree (`wt-new <repo> <type>/<slug>`), which branches from origin without that
work.

## Names and follow-ups

The default name is `<target>-for-<caller-repo>` (`--name` overrides it). Prompting the same
name again reuses that agent and its context: use it for follow-up questions rather than
starting another. `claude-agent --read <name>` shows its screen; `--list` shows all agents.

## When it stops

Exit code 3 means the agent is waiting at a prompt only the user can answer: folder trust
on a repo it has never opened, or a permission dialog. Tell the user which workspace and tab
it is in, and run the command again once they've answered. A busy agent (exit 1) is
mid-turn: `--wait-for` it, then prompt again.
