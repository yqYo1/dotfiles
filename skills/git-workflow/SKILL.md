---
name: git-workflow
description: "Use for Git work in ghq-managed repositories: clone, worktree branches, commit, push, and PR."
version: 1.3.0
license: MIT
metadata:
  tags: [git, ghq, worktree, workflow]
---

# Git Workflow

Keep the root checkout clean and put all work on a branch in a worktree. The
workflow below is the default; adapt commands to the repository's own
conventions while keeping the outcomes in "Invariants".

## Invariants

- The ghq root checkout mirrors the remote default branch: pull only. Do not
  commit, push, or leave tracked changes there; `.agent-notes/` is ignored
  local scratch (see "Agent notes").
- All file changes and commits happen on a branch in `.worktree/<branch>/`.
  Start a new branch in a new worktree rather than switching branches; a
  worktree stays on its branch.
- Merge only a pull request (PR) or merge request (MR) that the user explicitly
  authorized. A request to implement, push, or open a PR is not merge
  permission; passing checks and review approval are not either. One merge does
  not authorize another.
- Commit identity comes from the global Git config (`~/.gitconfig` or
  `~/.config/git/config`). Leave local `.git/config` alone; a local `user.name`
  or `user.email` overrides it and misattributes commits.
- Commit and push at natural work boundaries without waiting for a reminder.
  The user treats this as part of the work, not a separate permission.

## Starting work

Locate an existing repository before cloning or asking for its path:

```bash
ghq list --full-path | grep -i <search-term>
```

Choose the filter that fits the search; the example is illustrative. Run the
read-only search immediately, without asking for confirmation, select the
intended repository if several match, and clone with `ghq get <repo>` (or the
`ghq` at `~/.nix-profile/bin/ghq`) when nothing matches. If the intended
repository is still unclear, ask for the missing context.

Create a worktree from the current remote default branch:

```bash
git fetch origin
git worktree add -b <branch> .worktree/<branch-dir> origin/main
```

Use the branch name in `<branch>` and its hyphenated form in `<branch-dir>`:
branch `refactor/rust-core` lives in `.worktree/refactor-rust-core/`. Replace
`origin/main` with the repository's default branch when it differs.
`git worktree list` shows the real paths when the expected path is uncertain.
Work from the worktree directory. If the root checkout is on a feature branch,
move that work to a worktree and put the root back on the default branch. A
delegated subagent branches from the parent worktree.

## Committing and pushing

Commit at natural boundaries: after a self-contained fix or review item, after
a related set of patches, before switching tasks, and before ending the session.
Leaving a sequence of patches uncommitted is the failure this rule prevents.

- Commit messages, PR titles, and PR bodies default to English unless the user
  asks for another language or the repository's contribution docs or history
  establish another convention. Follow Conventional Commits unless the
  repository uses a different style, and describe what changed and why.
- Run the project formatter (for example `nix fmt`) before committing when the
  project has one.
- If a push is rejected as non-fast-forward, pull with rebase and push again.
- Before pushing from a resumed session, confirm the branch's PR is still open;
  recreating a merged PR's deleted branch is the failure to avoid. See
  [stale sessions](references/stale-sessions.md).

## Pull requests and merging

For PRs in your own repositories, target `your-username/<repo>` and use the SSH
remote (`git@github.com:your-username/...`). Push the branch, open the PR, and
report the link and check status.

Merge only after the user authorizes that specific PR and the repository's
required checks and review requirements are satisfied. If permission is
missing or unclear, leave the PR open and wait; leave auto-merge, merge queues,
and delegated merges unused until that permission exists. After the merge,
sync the root checkout with `git pull origin main` (or the default branch) and
remove the finished worktree and branch (see [cleanup](references/cleanup.md)).

## Agent notes

Agent notes are the user's local scratch space across repositories. The
user-level global ignore (`~/.config/git/ignore`, maintained as `git/ignore` in
dotfiles) excludes `.agent-notes/` in every repository, so notes stay untracked
and never enter a commit or PR. Keep `.agent-notes/` out of Git history: leave
it untracked and unstaged. Because the ignore is global, a repository does not
need its own `.agent-notes/` entry.

Read the repository's `AGENTS.md` for its note destinations. The common default
is `.agent-notes/problems.md` for transient issues: record a problem when you
find it, keep entries active-only, and remove an entry when it is resolved.
Repositories may also use `constraints.md`, `design-decisions.md`,
`operations.md`, and `todo.md`; follow the repository's list. Keep durable
conventions in `AGENTS.md` and transient issues in `.agent-notes/`. If
`.agent-notes/` is absent, use tracked documentation, issues, and workflow
files; its absence does not block work.

The repository's root checkout is the natural home for `.agent-notes/` unless
its `AGENTS.md` says otherwise: it is shared by every branch and survives
worktree cleanup. Keep notes there rather than inside a worktree; this scratch
is the exception to the root's pull-only rule. Leave the root's notes in place
during cleanup, and avoid `git clean -fdx` in the root, which would delete the
ignored notes.

## References

Load only the reference for the situation at hand:

- [Forks](references/forks.md) — clone a fork independently and keep remotes separate.
- [Stale sessions and merged PRs](references/stale-sessions.md) — reusing an old branch after its PR merged.
- [Identity problems](references/identity.md) — wrong commit author, local config overrides, history repair.
- [Worktree paths](references/worktree-paths.md) — real paths, duplicated checkouts, and locating the active worktree.
- [Cleanup](references/cleanup.md) — subagent branches and finished worktrees.
