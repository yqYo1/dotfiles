---
name: github-api
description: "Use when calling GitHub REST or GraphQL via gh, curl, or code, including public reads of PRs, issues, releases, and CI runs. Skip local Git operations."
version: 1.0.0
license: MIT
metadata:
  tags: [github, api, gh]
---

# GitHub API authentication

Authenticate every GitHub API request, including public reads, with the
token GitHub CLI (`gh`) resolves for the intended host and account.
Let `gh` resolve environment overrides rather than reading or supplying
`GH_TOKEN` or `GITHUB_TOKEN` yourself.

- With `gh api` or another authenticated `gh` command, let `gh` attach
  the token. If unsure about the login, check the exit status of
  `gh auth status --active --hostname HOST`.
- With another client, capture `gh auth token --hostname HOST` in memory
  at runtime. Check for success and a nonempty token **before starting the
  request**. Send it only to that host's GitHub API as a bearer token in
  the `Authorization` header.

For example, use `github.com` for `api.github.com`. In Bash, reserve curl's
stdin for headers and pass any request body separately. Piping `gh` directly
into curl would start the request even if token lookup failed.

```bash
(
  set +x
  token=$(gh auth token --hostname github.com) || exit 1
  [ -n "$token" ] || exit 1
  printf 'Authorization: Bearer %s\n' "$token" |
    curl -qfsS -H @- https://api.github.com/repos/cli/cli
)
```

If `gh` is unavailable, returns no token, or fails authentication, stop and
report which host needs authentication. Do not search the environment or
files for another token, ask the user to paste one, or retry anonymously.
Keep token values out of process arguments, tool output, logs, files, and chat.
