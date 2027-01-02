---
name: git-workflow
description: "Use when doing Git work in any Git repository: cloning, worktree branches, commits, pushes, pull requests, merges, and cleanup."
version: 1.4.0
license: MIT
metadata:
  tags: [git, ghq, worktree, workflow]
---

# Git Workflow

Keep the root checkout clean and put all work on a branch in a worktree. The
user's explicit instructions take precedence over this skill; otherwise adapt
commands to the repository's own conventions while keeping the outcomes in
"Invariants". If an instruction here makes you pause or conflicts with the
user's request, name the instruction and why.

Apply this workflow to every Git repository, regardless of where it lives or
how it was cloned. On machines where this skill is enabled, the user's
repositories are usually managed by `ghq`; treat `ghq` as the local convention
for finding and cloning repositories, not as a precondition for this workflow.

## Invariants

- Each repository's root checkout mirrors the remote default branch: pull only.
  Keep commits and tracked changes in worktrees; ignored local scratch such as
  `.agent-notes/` is outside the mirror (see "Agent notes").
- All versioned file changes and commits happen on a branch in a worktree. New
  worktrees use `.worktree/<branch-dir>/`; create new worktrees there. Existing
  checkouts may live elsewhere, so `git worktree list` is authoritative. Start a
  new branch in a new worktree rather than switching branches; a worktree stays
  on its branch.
- Merge only a pull request (PR) or merge request (MR) that the user explicitly
  authorized. A request to implement, push, or open a PR is not merge
  permission; passing checks and review approval are not either. One merge does
  not authorize another.
- Commit identity and signing come from the global Git config (`~/.gitconfig`
  or `~/.config/git/config`). Keep them there; a local `user.name`,
  `user.email`, or `commit.gpgsign` override changes identity or disables
  signing.
- Commit and push at natural work boundaries without waiting for a reminder.
  The user treats this as part of the work, not a separate permission.

## Starting work

Work in the repository the task is about. If you are already inside it, skip
the search and create a worktree when the task changes files or commits. To
locate an existing repository or clone one, search the user's `ghq` paths with
a filter of your choice:

```bash
ghq list --full-path | grep -i <search-term>
```

Run the read-only search immediately, without asking for confirmation; select
the intended repository if several match and use its full path. If nothing
matches, clone with `ghq get <repo>` (use `~/.nix-profile/bin/ghq` if `ghq` is
not on `PATH`). If the intended repository is still unclear, ask for the
missing context.

Create a worktree from the current remote default branch:

```bash
git fetch origin
git worktree add -b <branch> .worktree/<branch-dir> origin/main
```

Run this from the root checkout so the relative `.worktree/` path resolves at
the repository root. A delegated subagent creates its own worktree from the
parent worktree's branch, using an absolute path or the root checkout's
`.worktree/` directory.

Use the branch name in `<branch>`; the worktree directory is conventionally the
hyphenated form (branch `refactor/rust-core` → `.worktree/refactor-rust-core/`).
Replace `origin/main` with the repository's default branch when it differs.
Existing worktrees may be under another directory such as
`.agents/worktrees/`; `git worktree list` shows the actual path before you
operate. Work from the worktree directory. If the root checkout is on a feature
branch, move that work to a worktree and put the root back on the default
branch. A delegated subagent branches from the parent worktree and works in its
own worktree.

## Committing and pushing

Commit and push at natural work boundaries: when a task is complete, after a
self-contained fix or review item, after a related set of patches, after a
significant change set or phase transition, before switching tasks, and before
ending the session. Leaving a sequence of patches uncommitted is the failure
this rule prevents.

- Commit messages, PR titles, and PR bodies default to English unless the user
  asks for another language or the repository's contribution docs or history
  establish another convention. Follow Conventional Commits unless the
  repository uses a different style, and describe what changed and why.
- Run the project formatter (for example `nix fmt`) before committing when the
  project has one.
- Before the first commit in a worktree, check the effective identity and
  signing with `git config --show-origin --get user.name`, `user.email`, and
  `commit.gpgsign`; remove any local override (see
  [identity](references/identity.md)).
- If a push is rejected as non-fast-forward, pull with rebase and push again.
- Push the branch with its upstream (`git push -u origin <branch>` on the first
  push).
- Before pushing from a resumed session, confirm the branch's PR is still open;
  recreating a merged PR's deleted branch is the failure to avoid. See
  [stale sessions](references/stale-sessions.md).

## Pull requests and merging

For PRs in your own repositories, target `your-username/<repo>` and push over
SSH (an SSH remote such as `git@github.com:your-username/...`; the global config
also maps HTTPS GitHub URLs to SSH via `pushInsteadOf`). Open the PR and report
the link and check status; opening it does not need separate permission.
When the task is to land a change through a PR, complete commit, push, and
opening it; only the merge waits for authorization.

Merge only after the user authorizes that specific PR and the repository's
required checks and review requirements are satisfied. If permission is
missing or unclear, leave the PR open, report its status, ask for that
authorization, and continue unrelated work; use auto-merge, merge queues, or
delegated merges only after that authorization. After confirming the merge,
sync the root checkout with `git pull origin <default-branch>` (for example
`git pull origin main`) and remove the finished worktree and branch you created
(see [cleanup](references/cleanup.md); ask before removing anything you did not
create).

## Agent notes

Agent notes separate what belongs in the repository from what does not, and
give the non-committable material one consistent destination. They are local
scratch kept in `.agent-notes/`, normally excluded by the user-level global
ignore (`~/.config/git/ignore`). If a repository's own `.gitignore` overrides
that, set a repository-local ignore for `.agent-notes/` (for example
`.agent-notes/.gitignore` containing `*`) and keep it in place; a worktree does
not carry an untracked ignore file, so `.agent-notes/` created there can appear
untracked.

Use `.agent-notes/` for information that should not be committed:

- environment-specific facts about this machine or setup;
- personal development-style instructions that only the user's own agents need,
  not other contributors' coding agents;
- future plans, implementation ideas, and problems expected later (a public
  repository is not the same as open development);
- transient issues and other short-lived information.

Keep committed material in the repository: durable conventions, operation
rules, current public state, and project documentation that all contributors
and their agents need. `AGENTS.md` is injected automatically, so every extra
line costs tokens for every agent. Keep it lean and current by moving
personal-style or transient instructions to `.agent-notes/` instead of
`AGENTS.md` and removing instructions that no longer apply. Follow the
repository's `AGENTS.md` for its note destinations and rules; the common
default is `.agent-notes/problems.md` for transient issues and known problems.
Record a transient issue when you find it, keep entries active-only, and remove
an entry once it is resolved.

If `.agent-notes/` is absent, use tracked documentation, issues, and workflow
files when you need project context; its absence does not block work. When you
have non-committable information to record, create `.agent-notes/` and write it
there rather than committing it or putting it in `AGENTS.md`.

Keep notes in the repository's root checkout unless its `AGENTS.md` says
otherwise: the root's `.agent-notes/` is shared by every branch and survives
worktree cleanup, while notes inside a worktree are removed with it. This
scratch is the exception to the root's pull-only rule. Keep it out of Git
history: leave it untracked and unstaged, and check `git status` before staging
so notes never appear in a commit. During cleanup, keep the root's notes in
place; `git clean -fdx` in the root would delete them.

## References

Load only the reference for the situation at hand:

- [Forks](references/forks.md) — clone a fork independently and keep remotes separate.
- [Stale sessions and merged PRs](references/stale-sessions.md) — reusing an old branch after its PR merged.
- [Identity problems](references/identity.md) — wrong commit author, local config overrides, history repair.
- [Worktree paths](references/worktree-paths.md) — real paths, duplicated checkouts, and locating the active worktree.
- [Cleanup](references/cleanup.md) — subagent branches and finished worktrees.
