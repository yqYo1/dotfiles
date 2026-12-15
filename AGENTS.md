# Agent notes

## Review cadence

Periodically review the whole DSH Web path (Nix modules, systemd units, broker,
CI, and documentation), including files outside the current diff. Do not limit
reviews to changed lines.

## Known issues outside this PR

- `.github/workflows/update-flake-lock.yml` calls `gh pr merge` directly. With
  `strict: true` branch protection, a main advance during the CI wait makes the
  PR BEHIND and the merge fails. This predates PR #1534; update-branch and
  re-wait, or use auto-merge.
- `actionlint` reports `runs-on: ubuntu-26.04` as an unknown label. The runner
  label predates PR #1534 and the scheduled workflow runs there; this is an
  actionlint data gap.
