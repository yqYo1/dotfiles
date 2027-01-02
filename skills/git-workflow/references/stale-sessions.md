# Stale sessions and merged PRs

A session can resume days later, after its PR was merged and the branch was
auto-deleted. Before pushing from a resumed session, refresh the remote state
and check the PR and branch:

```bash
git fetch origin
gh pr view <branch>
git ls-remote origin refs/heads/<branch>
```

If the PR is merged, start new work in a new worktree from the updated default
branch rather than pushing the old branch; pushing to a deleted branch silently
recreates it and reports `* [new branch]`:

```bash
cd <repository-root>
git fetch origin
git worktree add -b <new-branch> .worktree/<new-branch-dir> origin/main
```

Port any local-only commits with `git cherry-pick <sha>`; a squash-merged base
makes the old branch's commits non-ancestors, so the old branch is not a clean
PR delta. If the PR is still open, continue on its branch.
