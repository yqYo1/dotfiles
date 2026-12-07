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

Cargo writes its build output to the repository's `/target/` (see
`.cargo/config.toml` in the entry) so the path input never carries build
output. Run the tests from the entry directory:

```sh
cd cmd/dsh-token-broker
cargo test
nix flake check
```
