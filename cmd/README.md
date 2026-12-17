# cmd

Self-authored commands that are too small to live in their own repository.

Each entry is a separate application with its own flake (`flake.nix`,
`flake.lock`): it owns its build, dependencies, and tests. The dotfiles flake
consumes it as a path input and only passes the package to the Home Manager
module; it does not define the build.

- `dsh-token-broker/` — reverse-proxies tailnet-bound DSH Web, mints the
  browser cookie, and forwards every request to the loopback DSH; used by
  `nix/apps/dsh/`.

## Adding an entry

1. Create `cmd/<name>/flake.nix` and commit its `flake.lock`.
2. Declare it in the root `flake.nix` as an input:

   ```nix
   <name> = {
     url = "path:./cmd/<name>";
   };
   ```

The `checks.flake-lock-sync` check fails when an entry's `flake.lock` pins a
different nixpkgs than the root. The `update-flake-lock` workflow
refreshes the root and every `cmd/*/flake.lock` in one commit.

## Binary cache

`packages.default` is pushed to the `yqyo1` Cachix cache by
`.github/workflows/cmd-cache.yml` on pushes to main. The cache and its public key are declared in the entry's `nixConfig`. The
Home Manager layer writes the same cache to the user `nix.conf` through
`nix/base/caches`; the Home Manager CI passes those settings through
`NIX_CONFIG`, while `cmd-cache` uses `cachix-action`.
`nix build --accept-flake-config ./cmd/dsh-token-broker#default` and the Home
Manager build substitute the package instead of compiling it.

The push needs the `CACHIX_AUTH_TOKEN` repository secret: an auth token for the
`yqyo1` cache (`cachix authtoken` after `cachix login`, or the Cachix
dashboard). Without the secret the push is skipped and recorded in the job
summary; the build still succeeds. The subflake also declares `aarch64-linux`,
but CI currently builds only `x86_64-linux`; build aarch64 natively when needed. The public key is already in the flake. To use a dedicated cache
instead, create it on Cachix, then replace the cache name and public key in
`cmd/dsh-token-broker/flake.nix` and the `name` in the workflow; the secret
name can stay the same.

Cargo writes its build output to `target/<name>` at the repository root (see
`.cargo/config.toml` in the entry). A path input copies every file, so the
output must stay outside the entry; the per-app directory keeps entries from
sharing artifacts. Run the tests from the entry directory:

```sh
cd cmd/dsh-token-broker
cargo test
nix flake check
```
