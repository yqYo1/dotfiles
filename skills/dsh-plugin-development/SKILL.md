---
name: dsh-plugin-development
description: "Use when developing, testing, packaging or troubleshooting a DeepSeek Harness (DSH) plugin or bundle in this Home Manager dotfiles environment: isolated DSH_HOME previews, bundle vs plugin-package wiring, engines.dsh, DSH-only docs, and shipping through dotfiles without mutating managed profiles."
version: 1.0.0
license: MIT
metadata:
  tags: [dsh, plugin, home-manager, nix]
---

# DSH plugin development

Develop DSH plugins in their own repositories and preview them in an isolated
`DSH_HOME`; changes to the managed `web` and `headless` profiles go through
dotfiles and a user-run switch.

## Scope

This skill is shared with DSH and non-DSH agents through agents-skills. The
Home Manager rules here apply only to the DSH installation and service managed
by Home Manager: keep its profiles in dotfiles and do not install or edit
plugins locally. If `nix switch` is not permitted, that restriction applies only
to DSH running as a Home Manager-managed service; other agents (Codex, Claude
Code, OpenCode, etc.) may change their own configuration and install their own
tools locally, and an isolated DSH instance launched with its own `DSH_HOME` for
development is outside it. For managed configuration changes, switch requests,
and `nix run` cautions, use the `dsh-home-manager` skill.

## Plugin shapes

A DSH plugin is a bundle (a package declaring `dsh.bundle.patch`) or a plugin
package mounted by a patch row. Official bundle names resolve from the DSH
installation; out-of-tree plugins must be provided as a Nix package or path to
dsh-nix. `dsh-ghq` is the local example of a flake-packaged bundle wired into
the Web template.

## Develop and preview

- Work in the plugin's own repository/worktree. For example, `dsh-ghq` uses
  `npm install`, `npm run build`, `npm test`, and `nix flake check`. These do
  not touch the managed DSH installation.
- Preview in an isolated state directory: set `DSH_HOME` to a workspace-local or
  temporary directory (for example `DSH_HOME="$PWD/DSH_TEST_HOME"`) and launch a
  dev profile or `--patch` overlay there. Do not point a development DSH at
  `~/.dsh` even when `dsh-web.service` is stopped: it shares managed profiles
  and session state, and edits can block a later switch.
- An isolated `DSH_HOME` lacks the managed home patch (including the telemetry
  opt-out), managed provider settings, and `keys.env`; do not assume the managed
  defaults apply. The Web service loads `keys.env`; the CLI does not, so pass
  credentials through the environment for headless or dev runs.
- Do not run `nix run .` against the dotfiles flake for plugin testing: it
  activates Home Manager (switch) and can restart the managed Web service. Use
  the plugin repository's own commands or an isolated `DSH_HOME` launch.

## Ship to the managed profile

- Package the plugin in its repository and add the flake input/package to
  dotfiles. For a bundle, add it to `templates.<name>.extraPlugins`; for a
  plugin package without `dsh.bundle`, also mount it with a row via
  `templates.<name>.userPatches` or `userPatchesFile` (`extraPlugins` alone only
  installs it as a dependency).
- Do not install/remove bundles or enable optional bundles on a managed profile
  via the Web Plugins page, `dsh plugin --profile <name> add`/`remove`, or
  `plugin_manager`; those change the profile's package tree and block managed
  profile replacement. Edit `nix/apps/dsh/profiles.nix` instead and ask the user
  to run `nix run .#switch` (see `dsh-home-manager` for switch and `nix run`
  cautions).
- Check `engines.dsh` against the DSH version pinned by dsh-nix. For a plugin
  that stops loading after an upgrade, in a DSH session use
  `dsh-upgrade-plugin` to diagnose only; fix the plugin version or `engines.dsh`
  in its repository and dotfiles, then ask the user to switch. Do not install or
  re-enable the plugin in the managed profile.

## DSH documentation and runtime

- `dsh-doc` and `dsh-upgrade-plugin` ship with DSH and are available only in DSH
  sessions, not through agent-skills. Non-DSH agents should read the installed
  DSH documentation (`docs/user/develop/`, `docs/upgrade-guide/`) or the source
  checkout instead.
- Inside plugin code, persist configuration through the DSH config editor and
  secrets through credentials rather than rewriting `cordis.patch.yml` or
  `package.json`; for DSH APIs, bundle manifests and UI details use the running
  installation's documentation (`dsh-doc` in DSH sessions; in a source checkout,
  `docs/user/develop/`).
