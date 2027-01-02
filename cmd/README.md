# Local commands

Each command has its own flake, which defines its build, dependencies and
tests. The root flake passes the resulting package to Home Manager.

- [dsh-token-broker](dsh-token-broker/) is the tailnet reverse proxy for
  [DSH Web](../nix/apps/dsh/README.md).

## Adding an entry

1. Create `cmd/<name>/flake.nix` and commit its `flake.lock`.
2. To use the command in Home Manager, declare `path:./cmd/<name>` as an
   input in the [root flake](../flake.nix).

Keep the command's nixpkgs pin in sync with the root. The
[lockfile check](../nix/checks/flake-lock-sync.nix) enforces this, and the
[update workflow](../.github/workflows/update-flake-lock.yml) refreshes the
lockfiles together.

## Building and testing

Keep build output outside the command directory so Nix does not copy it into
the path input. Give each command its own `target/<name>` directory at the
repository root. See the broker's
[Cargo configuration](dsh-token-broker/.cargo/config.toml).

From the repository root, `nix flake check ./cmd/dsh-token-broker` builds
and tests the broker. To run just the Rust tests, use `cargo test` from
`cmd/dsh-token-broker/`.

## Binary cache

The [cache workflow](../.github/workflows/cmd-cache.yml) checks the commands
whose files changed on pull requests and pushes, and publishes their default
packages to Cachix when those changes land on `main`. Manual dispatch checks
and pushes every command. A command is selected by changes under
`cmd/<name>/`, so unrelated `cmd/` edits do not run its tests. Without the
`CACHIX_AUTH_TOKEN` repository secret, it skips the upload and records that
in the job summary.

From the repository root,
`nix build --accept-flake-config ./cmd/dsh-token-broker#default` uses the
cache settings in the [broker's flake](dsh-token-broker/flake.nix). Home
Manager gets its [cache settings](../nix/base/caches/) separately. Nix can
use a cached build when one is available for the target system. If you change
caches, update the name and public key in the flake and point the workflow
at the same cache.
