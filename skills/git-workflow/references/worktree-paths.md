# Worktree paths

Use the branch name for `-b`; the worktree directory is usually the branch name
with slashes replaced by hyphens. `git worktree list` is authoritative.

- Branch `refactor/rust-core` → `.worktree/refactor-rust-core/`
- Branch `feature/new-ui` → `.worktree/feature-new-ui/`

Each worktree is bound to exactly one branch. Create a new worktree for new
branch work rather than switching branches inside an existing one.

## Finding the real path

The `.git` file in a worktree directory contains a `gitdir:` pointer. If
`git status` fails with "not a git repository", the path may be a symlink or a
copied checkout rather than the actual worktree. Use `git worktree list` to see
the real paths:

```bash
git worktree list
```

Existing worktrees may live under `.agents/worktrees/` rather than `.worktree/`;
`git worktree list` is authoritative. For example, with the ghq root at
`~/ghq/github.com/your-username/repo`, the worktree for `refactor/rust-core` is
at `~/ghq/github.com/your-username/repo/.worktree/refactor-rust-core/`, not at
`~/repo/.worktree/refactor-rust-core/`.

## Locating the active worktree

When the current directory is not a git repository (for example, inside an
agent's own installation or configuration directory):

1. Find the repository with `ghq list --full-path` and a filter.
2. Compute the worktree path from the branch (slashes become hyphens).
3. Verify with `git -C <worktree-path> status`.
4. Run Git and file operations from the worktree directory.

## Duplicate file path pitfall

The same file can appear at two paths:

- `~/ghq/github.com/<user>/<repo>/.worktree/<branch>/<file>` — the actual git worktree
- `~/<repo>/.worktree/<branch>/<file>` — a stale copy or symlink target, not tracked

Symptom: a patch appears to succeed but `git diff` shows no changes, and the
two files differ in size.

```bash
ls -la ~/ghq/.../.worktree/<branch>/FILE
ls -la ~/<repo>/.worktree/<branch>/FILE
md5sum ~/ghq/.../.worktree/<branch>/FILE
md5sum ~/<repo>/.worktree/<branch>/FILE
```

Use the path under `~/ghq/` for git operations. Before modifying a file, confirm
its directory is git-tracked:

```bash
cd "$(dirname FILE)" && git rev-parse --git-dir
```
