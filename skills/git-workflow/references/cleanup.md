# Cleanup

## Subagent branches

Delegated subagents may create temporary branches and worktrees (for example
`phase4-*`, `phase5-*`, `phase6-*`). They accumulate locally and on the remote.

Prevention: when spawning subagents for parallel work, give them one branch
naming convention or consolidate their work into fewer branches. Sequential
work on one branch is simpler when parallelism is not needed.

After subagent work completes, audit the branches and worktrees, then remove
only temporary ones you or a subagent created:

```bash
# List local and remote branches and worktrees
git branch --sort=-committerdate
git branch -r
git worktree list

# Delete remote temporary branches
git push origin --delete <temp-branch-1> <temp-branch-2> ...

# Remove the worktree before deleting its branch
git worktree remove <worktree-path>
git worktree remove --force <worktree-path>

# Delete local branches
git branch -D <temp-branch-1> <temp-branch-2> ...
```

Use `--force` and `-D` only for those temporary branches/worktrees, after
confirming that no unmerged work would be lost or that the branch is merged or
has an open PR.

Keep:

- The user's main working branch (for example `refactor/rust-core`)
- Branches with open PRs
- Branches explicitly requested by the user
- The current active worktree

Remove:

- Temporary branches created by you or a subagent (`phase*-*`)
- Detached HEAD worktrees created for temporary work
- Merged branches you or a subagent created
- Temporary worktrees created for experiments

Leave alone branches you did not create, even when they have no open PR or look
unused; ask the user before removing them.

## Finished worktrees

When a worktree is no longer needed, remove it before deleting its branch:

```bash
git worktree remove <worktree-path>          # clean
git worktree remove --force <worktree-path>  # dirty; confirm no work is lost
git branch -D <branch-name>
```

Delete only branches you or a subagent created; ask before removing the user's
branches.

Remove worktrees you or a subagent created for merged PRs, temporary
experiments, or abandoned temporary work. Keep the current active worktree,
worktrees with open PRs, worktrees the user requested, and the user's main
working branch. Ask before removing a worktree you did not create.

Cleanup covers worktrees and branches. Leave the root checkout's `.agent-notes/`
in place; do not run `git clean -fdx` in the root, because it would delete the
ignored notes. Notes written inside a worktree are removed with the worktree, so
keep them in the root checkout.
