# Forks

Work with a fork as an independent clone with its own remotes; keeping it
separate from upstream avoids pushing to the wrong place. The fork and upstream
have separate remotes, branches, and worktrees.

```bash
# Upstream for reference (read-only)
ghq get github.com/original-owner/original-repo

# Your fork for work (read-write)
ghq get github.com/your-username/forked-repo
```

- Clone both with `ghq`; each clone has its own `.git/` directory and remotes.
- Keep each fork as an independent clone; nesting a fork inside another
  repository's worktree confuses remotes and branches.
- For PRs in your repositories, target `your-username/<repo>` and use the SSH
  remote (`git@github.com:your-username/...`).
