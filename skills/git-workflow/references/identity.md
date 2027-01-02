# Identity problems

Commit identity comes from the global Git config (`~/.gitconfig` or
`~/.config/git/config`). A local `user.name` or `user.email` in the
repository's `.git/config` overrides it (worktrees share that config) and can
author commits under another identity (for example a project-specific identity
instead of the user's GitHub account).

Commit signing comes from the same global config (`commit.gpgsign = true` in
this environment). Keep it enabled.

Before committing in a worktree, check the effective identity and signing:

```bash
git config --show-origin --get user.name
git config --show-origin --get user.email
git config --show-origin --get commit.gpgsign
```

The origin should be the global config file (`~/.gitconfig` or
`~/.config/git/config`). If a local value exists, remove it:

```bash
git config --local --unset user.name 2>/dev/null || true
git config --local --unset user.email 2>/dev/null || true
git config --local --unset commit.gpgsign 2>/dev/null || true
```

Keep local `.git/config` for repository-specific technical needs (hooks,
worktree-specific paths); identity and preferences come from the global config.
Before setting a local value, confirm it is a repository-specific technical
need.

## Wrong commit author

Find commits with the wrong author:

```bash
git log --oneline --author="Wrong Name" --format="%h %an <%ae> %s"
```

For unpushed commits, amend the author:

```bash
git commit --amend --author="Correct Name <correct@email.com>" --no-edit
```

Rewriting published history force-pushes and can disrupt collaborators, so do
it only with the user's explicit approval. Prefer a targeted rewrite of the
affected branch over `--all`, and use `--force-with-lease` when pushing. With
that approval, the history-rewrite example is:

```bash
git filter-branch --env-filter '
if [ "$GIT_AUTHOR_NAME" = "Wrong Name" ]; then
    export GIT_AUTHOR_NAME="Correct Name"
    export GIT_AUTHOR_EMAIL="correct@email.com"
fi
if [ "$GIT_COMMITTER_NAME" = "Wrong Name" ]; then
    export GIT_COMMITTER_NAME="Correct Name"
    export GIT_COMMITTER_EMAIL="correct@email.com"
fi
' --force -- <branch>

git push --force-with-lease origin <branch>
```

If the user wants every ref rewritten, that is a separate, broader decision.
