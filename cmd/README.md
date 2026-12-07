# cmd

Self-authored commands that are too small to live in their own repository.

Each entry is a separate application with its own flake (`flake.nix`,
`flake.lock`): it owns its build, dependencies, and tests. The dotfiles flake
consumes it as a path input and only passes the package to the Home Manager
module; it does not define the build.

- `dsh-token-broker/` — mints DSH's browser cookie behind Traefik; used by
  `nix/dsh-web.nix`.

Cargo writes its build output to the repository's `/target/` (see
`.cargo/config.toml` in the entry) so the path input never carries build
output. Run the tests from the entry directory:

```sh
cd cmd/dsh-token-broker
cargo test
nix flake check
```
