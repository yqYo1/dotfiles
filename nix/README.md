# Home Manager

[home.nix](home.nix) defines the common profile: user settings, the state
version, packages and module imports.

- [apps/](apps/) keeps each application's program, services and other settings
  together. See [DSH](apps/dsh/README.md) for profiles and web access.
- [Agent skills](agent-skills/README.md) covers sources, target selection
  and how to preserve existing skills before the first switch.
- [base/](base/) contains shared settings and helpers, including
  [binary caches](base/caches/) and [config file mapping](base/config-entries.nix).
- [checks/](checks/) contains the flake checks, including the
  [lockfile requirements for local commands](../cmd/README.md#adding-an-entry).

## Applying the configuration

From the repository root, use `nix run .#build` to build without activating.
To apply the configuration, use the [switch command](../README.md) or its
shorthand `nix run .`.

Both commands [select a profile](base/select-home.nix) using the short
hostname (the part of `uname -n` before the first dot). Unregistered hosts
use the common profile. To override this selection, put the selector after
`--`, before any Home Manager arguments:

- `nix run .#build -- --default` selects the common profile.
- `nix run .#build -- --host NAME` selects a specific host. Replace `NAME`
  with a registered short hostname. An unknown name here is an error.

`nix run .#generations` lists this user's Home Manager generations. It takes
no host selector (`--host`/`--default` are rejected): the listing comes from
the running user's profile, not from the flake configuration.

## Optional Linux assets

This generation deploys the WezTerm configuration but no WezTerm binary.
It does not deploy `sway/`, `tofi/`, `emacs/` or `starship.toml`: the shell
prompt is Powerlevel10k, and Home Manager generates the bat configuration
instead of using `bat/config`.

## Shared machine configurations

Register each machine file in [machines/default.nix](machines/default.nix).
Stage new files so the Git-backed flake can see them.

- `hosts` is the only required field. List one or more case-sensitive short
  hostnames to share the entire configuration. Each hostname must be
  [valid and unique](base/machines.nix) across all lists.
- `features` selects reusable [Home Manager modules](features/). Separate
  machine files can select the same feature with different settings.
- `settings` takes Home Manager options directly. A one-host change does not
  need a new feature. Keep secrets outside Nix.

See [a single-host configuration](machines/hermes.nix) and the
[DSH Web example for multiple hosts](apps/dsh/README.md#enable).

For overridable scalar options, use `lib.mkDefault` in common modules,
`lib.mkOverride 900` in features and ordinary assignments in `settings`.
Change fixed common assignments to defaults before overriding them.
Conflicting values at the same priority fail unless a stronger definition
resolves them. Keep additive lists at the same priority so the option's
normal merge rules apply.
