# Cleanup

## Subagent branches

Delegated subagents may create temporary branches and worktrees (for example
`phase4-*`, `phase5-*`, `phase6-*`). They accumulate locally and on the remote.

Prevention: when spawning subagents for parallel work, give them one branch
naming convention or consolidate their work into fewer branches. Prefer
sequential work on a single branch unless parallelism is required.

After subagent work completes, audit and remove temporary branches:

```bash
# Local branches excluding main/develop
git branch | grep -v "main\|develop"

# Remote branches
git branch -r

# Delete remote temporary branches
git push origin --delete <temp-branch-1> <temp-branch-2> ...

# Remove the worktree before deleting its branch
git worktree remove <worktree-path>
git worktree remove --force <worktree-path>

# Delete local branches
git branch -D <temp-branch-1> <temp-branch-2> ...
```

Use `--force` and `-D` only after confirming that no unmerged work would be lost
or that the branch is merged or has an open PR.

Keep:

- The user's main working branch (for example `refactor/rust-core`)
- Branches with open PRs
- Branches explicitly requested by the user
- The current active worktree

Remove:

- Temporary branches created by subagents (`phase*-*`)
- Detached HEAD worktrees
- Branches already merged to the default branch
- Branches not referenced by an open PR and not actively being worked on

## Finished worktrees

When a worktree is no longer needed, remove it before deleting its branch:

```bash
git worktree remove <worktree-path>          # clean
git worktree remove --force <worktree-path>  # dirty; confirm no work is lost
git branch -D <branch-name>
```

Remove worktrees for merged PRs, abandoned branches, detached HEADs, and
temporary experiments. Keep the current active worktree, worktrees with open
PRs, worktrees the user requested, and the user's main working branch.

Cleanup covers worktrees and branches. Leave the root checkout's `.agent-notes/`
in place; do not run `git clean -fdx` in the root, because it would delete the
ignored notes.
