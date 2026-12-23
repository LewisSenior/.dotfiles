#!/usr/bin/env python3
"""Find past Claude Code sessions whose user messages match a pattern.

Usage: find-session.py [--days N] [--all-messages] [--remote HOST ...] PATTERN [PATTERN ...]

Every PATTERN must match (case-insensitive regex) somewhere in the session's user
messages. Searches ~/.claude/projects on this machine and, over ssh, on each
--remote host (default: lewis-dev, skipped when that is this machine). Prints the
newest sessions first, with the command that resumes each one.
"""
import argparse, glob, json, os, re, socket, subprocess, sys, time


def scan(patterns, days, root="~/.claude/projects"):
    root = os.path.expanduser(root)
    cutoff = time.time() - days * 86400 if days else 0
    regs = [re.compile(p, re.I) for p in patterns]
    hits = []
    for f in glob.glob(root + "/*/*.jsonl"):
        if os.path.getmtime(f) < cutoff:
            continue
        cwd, first, last_ts, msgs = None, None, "", []
        try:
            for line in open(f, errors="ignore"):
                try:
                    d = json.loads(line)
                except ValueError:
                    continue
                cwd = cwd or d.get("cwd")
                last_ts = d.get("timestamp", last_ts) or last_ts
                if d.get("type") != "user" or d.get("isMeta") or d.get("isSidechain"):
                    continue
                c = d.get("message", {}).get("content")
                if isinstance(c, list):
                    c = " ".join(x.get("text", "") for x in c if isinstance(x, dict) and x.get("type") == "text")
                if not isinstance(c, str):
                    continue
                s = re.sub(r"<system-reminder>.*?</system-reminder>", "", c, flags=re.S).strip()
                if not s or s.startswith(("<command-", "<local-command", "<task-notification", "Caveat:", "This session is being continued")):
                    continue
                first = first or s
                msgs.append(" ".join(s.split()))
        except OSError:
            continue
        text = "\n".join(msgs)
        if msgs and all(r.search(text) for r in regs):
            snippet = next((m for m in msgs if regs[0].search(m)), msgs[0])
            hits.append({"id": os.path.basename(f)[:-6], "cwd": cwd or "?", "last": last_ts[:16],
                         "first": first[:160], "match": snippet[:200], "n": len(msgs)})
    return hits


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("patterns", nargs="+")
    ap.add_argument("--days", type=int, default=0, help="only sessions touched in the last N days")
    ap.add_argument("--remote", action="append", help="ssh host to search too (default lewis-dev)")
    ap.add_argument("--local-only", action="store_true")
    ap.add_argument("--json", action="store_true", help=argparse.SUPPRESS)
    a = ap.parse_args()

    if a.json:  # remote mode: emit raw hits
        json.dump(scan(a.patterns, a.days), sys.stdout)
        return

    host = socket.gethostname()
    results = [dict(h, host=host) for h in scan(a.patterns, a.days)]
    remotes = [] if a.local_only else (a.remote or ["lewis-dev"])
    me = open(__file__).read()
    for r in remotes:
        if r == host:
            continue
        cmd = ["ssh", "-o", "ConnectTimeout=5", "-o", "BatchMode=yes", r, "python3", "-", "--json"]
        cmd += (["--days", str(a.days)] if a.days else []) + a.patterns
        try:
            p = subprocess.run(cmd, input=me, capture_output=True, text=True, timeout=120)
            results += [dict(h, host=r) for h in json.loads(p.stdout or "[]")]
        except (subprocess.TimeoutExpired, ValueError) as e:
            print(f"! {r}: not searched ({e.__class__.__name__}: {p.stderr.strip()[:120] if 'p' in dir() else e})", file=sys.stderr)

    results.sort(key=lambda h: h["last"], reverse=True)
    if not results:
        print("no matching sessions")
    for h in results[:15]:
        print(f"{h['last']}  {h['host']}  {h['cwd']}  ({h['n']} msgs)")
        print(f"  first: {h['first']}")
        if h["match"] != h["first"]:
            print(f"  match: {h['match']}")
        inner = f"cd {h['cwd']} && claude --resume {h['id']}"
        print("  resume: " + (inner if h["host"] == host else f"ssh -t {h['host']} '{inner}'") + "\n")


if __name__ == "__main__":
    main()
