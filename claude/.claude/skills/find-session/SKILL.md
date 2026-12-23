---
name: find-session
description: Find a past Claude Code session on this machine or lewis-dev and give the command that resumes it. Use when the user asks "did I have a session where…", "which session was that", "find the session about…", or wants to pick up earlier work.
---

# Finding a past session

Search the transcripts with the bundled script. It reads only user messages, searches
`~/.claude/projects` here and on lewis-dev over ssh, and prints newest first:

```
~/.claude/skills/find-session/scripts/find-session.py [--days N] PATTERN [PATTERN ...]
```

- Every pattern must match somewhere in the session (case-insensitive regex), so give two or
  three distinctive terms from the user's description: a device, a person, a ticket, a site.
  `ipsec router0?2` beats `cutover`.
- Start with `--days 14`. Widen only when nothing matches.
- A host that can't be reached is reported on stderr; say it wasn't searched.

Reply with the best one to three matches: date, machine, directory, what the session was
about, and the `resume:` line exactly as printed. When the user wants the work continued here
rather than resumed, read that session's transcript for its conclusions instead.

The search is done when the user's description is matched by a session, or when both machines
were searched over the window they gave and nothing matched.
