# cmd

Self-authored commands that are too small to live in their own repository.

Each entry is a separate application with its own flake (`flake.nix`,
`flake.lock`): it owns its build, dependencies, and tests. The dotfiles flake
consumes it as a path input and only passes the package to the Home Manager
module; it does not define the build.

- `dsh-token-broker/` — mints DSH's browser cookie behind Traefik; used by
  `nix/dsh-web.nix`.

## Adding an entry

1. Create `cmd/<name>/flake.nix` and commit its `flake.lock`.
2. Declare it in the root `flake.nix` as an input:

   ```nix
   <name> = {
     url = "path:./cmd/<name>";
     inputs.nixpkgs.follows = "nixpkgs";
   };
   ```

The `checks.flake-lock-sync` check fails when an entry is missing from the root
flake, when its `nixpkgs` does not follow the root, or when its own
`flake.lock` pins a different nixpkgs. The `update-flake-lock` workflow
refreshes the root and every `cmd/*/flake.lock` in one commit.

## Binary cache

`packages.default` is pushed to the `yqyo1` Cachix cache by
`.github/workflows/broker-cache.yml` on pushes to main. The cache and its
public key are declared in the entry's `nixConfig` and in the root flake, so
`nix build --accept-flake-config ./cmd/dsh-token-broker#default` and the Home
Manager build substitute the package instead of compiling it.

The push needs the `CACHIX_AUTH_TOKEN` repository secret: an auth token for the
`yqyo1` cache (`cachix authtoken` after `cachix login`, or the Cachix
dashboard). The public key is already in the flake. To use a dedicated cache
instead, create it on Cachix, then replace the cache name and public key in
`cmd/dsh-token-broker/flake.nix` and the `name` in the workflow; the secret
name can stay the same.

Cargo writes its build output to the repository's `/target/` (see
`.cargo/config.toml` in the entry) so the path input never carries build
output. Run the tests from the entry directory:

```sh
cd cmd/dsh-token-broker
cargo test
nix flake check
```
