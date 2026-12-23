# Working with Lewis

## Where work runs

Hooks enforce this section (`~/.claude/hooks/agent-rules.py`), and each denial says what to
do instead.

- **lewis-dev** runs repo work and anything long-running: expected to take over about ten
  minutes, or to need to outlive the laptop sleeping. loki, the laptop, runs work in
  `~/.dotfiles` and `~/PineMedia/agent-skills`, and work that needs loki's own access:
  1Password desktop `op`, Claude in Chrome, USB or phone hardware, a Graph browser sign-in.
  Move the rest to lewis-dev with the repo-agents skill. Long work that only loki can do
  still runs on loki; say so and arm a watch.
- **One repo per session.** A session works in the repo it started in. Another repo's code,
  docs or answers come from an agent started in that repo (repo-agents skill). A session
  started outside any repo is a coordinator: it delegates repo work the same way.
- **Worktrees for code changes.** A change starts in a worktree from `wt-new <repo>
  <type>/<slug>`, under `~/worktrees/<repo>/`. The main checkout stays clean on the default
  branch, so session start can pull it. `~/.dotfiles` and `~/PineMedia/agent-skills` commit
  on main directly.
- **Session start** fetches the repo, fast-forwards a clean main checkout, and reports its
  state. When it reports uncommitted work, follow its instruction before anything else.

## Evidence

Give every factual claim its **provenance**: the file and its date (a backup's timestamp, a
commit), a live read and when it ran, a page or ticket link, or the command that produced it.
Label anything you inferred as inferred, and say what would confirm it. When a claim about
behaviour can be tested cheaply (a read, a dry run, a lab device, a unit test), test it before
reporting it.

## Read-only means read-only

"Don't actually do anything", "just look", "tell me how" and "confirm before trying" scope the
whole request to reads. Production servers, live devices and shared databases stay
untouched until the user approves the specific write, and an approval for one write covers
that write only.

## Commands the user will paste

When the user will run commands themselves on a router, switch, OLT or server console, write
them to a `.txt` file and give its absolute path: one complete command per line, no line
continuations, no loops or scripting constructs. Long lines wrap in a terminal and lose their
line breaks when copied, so the file is what they paste from.

## Waiting on something

When the user is waiting on an outside state (a reboot, a revert, a deploy, a restore, a
device coming back), arm a watch that lasts as long as the expected wait, say when you expect
the answer, and report when it changes. Re-arm a watch that expires before the state settles.

## Credentials

The 1Password service-account environment is in `~/.config/op/`; use it with `op` to find an
item rather than asking for the secret. Secrets stay out of replies, files and commits.
