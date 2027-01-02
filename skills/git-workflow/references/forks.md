# Forks

Work with a fork as an independent clone, not as a worktree of the upstream
repository. The fork and upstream have separate remotes, branches, and
worktrees; keeping them separate avoids pushing to the wrong place.

```bash
# Upstream for reference (read-only)
ghq get github.com/original-owner/original-repo

# Your fork for work (read-write)
ghq get github.com/your-username/forked-repo
```

- Clone both with `ghq`; each clone has its own `.git/` directory and remotes.
- Never nest a fork inside another repository's worktree.
- For PRs in your repositories, target `your-username/<repo>` and use the SSH
  remote (`git@github.com:your-username/...`).
