---
name: ship-it
description: Take finished work from the working tree to merged on main - stage, commit, branch, push, PR, CI, merge, delete the branch, pull main. Use when the user says commit, push, "open a PR", merge, or "tidy up branches", in any combination.
---

# Shipping a change

Run the steps up to the furthest one the user asked for ("commit" stops at 3, "push and open a
PR" at 5, "merge" at 7). The user's request is the approval for each step it names. A step
they didn't name still needs a question.

1. **Scope.** Run `git status` and `git diff --stat`. Stage only this task's changes. When a
   file mixes this task's hunks with the user's other edits, stage hunks
   (`git diff file > p; edit p; git apply --cached p`) and show `git diff --cached --stat`.
   Files this session never touched stay unstaged unless the user said "everything".
2. **Branch.** Work in a worktree from `wt-new` is already on its branch. Work found on the
   default branch of a repo that merges through PRs (check `gh pr list --state merged
   --limit 3`) moves to a branch named after the change. `~/.dotfiles` and
   `~/PineMedia/agent-skills` commit straight to main.
3. **Commit.** Write the message in the repo's own style (`git log --oneline -10`). Commits
   are signed through the 1Password SSH agent. When signing fails (`agent refused`,
   `failed to sign`, `communication with agent failed`), ask once, in one line: "1Password is
   locked: unlock and I'll retry, or commit unsigned?" Then do exactly what they answer.
   `git -c commit.gpgsign=false commit` is the unsigned form, for this commit only.
4. **Push.** `git push -u origin HEAD`. `Repository not found` on a repo you know exists means
   the wrong gh account is active: `gh auth status`, then `gh auth switch -u LewisPINEMEDIA`
   for `pine-media/*` repos or `-u LewisSenior` for personal ones, and push again.
5. **PR.** Use the `pr` skill for the body. `gh pr create`, or `--draft` when asked.
6. **CI.** `gh pr checks --watch`. On red, read the failing log, fix, push, and watch again.
   Report a failure you can't fix rather than merging past it.
7. **Merge.** Use the repo's usual method (`gh pr list --state merged` shows squash vs merge
   commits), with `--delete-branch`. From a worktree, `wt-prune --yes <worktree>` then
   removes it, its local branch and its herdr workspace, and
   `git -C <main checkout> pull --ff-only` brings the default branch up to date. Without a
   worktree, `git switch <default> && git pull --ff-only` and delete the local branch.

Shipping is done when the work is merged and the main checkout is clean on an up-to-date
default branch, or at the step the user stopped at. Report the commit hash, the PR URL and anything left unstaged on purpose.
