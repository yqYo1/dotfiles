---
name: dsh-config
description: "Use when changing DeepSeek Harness (DSH) settings, providers, models, profiles, or the Web service in this environment, or when asked how to configure DSH: DSH here is installed and configured by Home Manager from the dotfiles repository, so edit dotfiles and ask the user to switch rather than editing local files or installing locally. For developing or packaging a plugin itself, use `dsh-plugin-development`."
version: 1.0.0
license: MIT
metadata:
  tags: [dsh, configuration, home-manager, nix]
---

# DSH configuration in this environment

DeepSeek Harness (DSH) here is installed and configured by Home Manager (Nix)
from the dotfiles repository (`~/ghq/github.com/yqYo1/dotfiles`), rather than
as a local npm installation with hand-edited configuration. Home Manager builds
DSH's `web` and `headless` profiles with dsh-nix (the Nix module that builds
DSH profiles) and places them under `~/.dsh/profiles/`; `~/.dsh` also holds
runtime state such as sessions and credentials. On hosts that enable the
`dsh-web` feature (see `nix/machines/`; `hermes-vm` is one), the Web instance
runs as the user service `dsh-web.service` from the Home Manager profile, with
`DSH_HOME=%h/.dsh`.

Because the configuration is declared in dotfiles, changing DSH settings means
editing dotfiles and having the user apply the change with `nix run .#switch`
(or `nix run .`), rather than installing DSH or plugins locally or editing
`~/.dsh` directly. The rest of this skill explains where each setting lives, how
to verify, and what to watch for when switching.

## Scope

This skill is shared with DSH and non-DSH agents through agent-skills (for
example, the shared `~/.agents/skills` directory). The rules that keep DSH
configuration in dotfiles and forbid local installs or direct `~/.dsh` edits
apply only to the DSH installation and service managed by Home Manager. They do
not restrict other agents (Codex, Claude Code, OpenCode, etc.) from changing
their own configuration or installing their own tools locally.

If the user does not permit `nix run .#switch` / `nix run .` (or switch is not
available), do not work around it for the managed DSH: leave the dotfiles edit
for the user to apply and ask them to switch. An isolated DSH instance launched
with its own `DSH_HOME` for development is outside that restriction; see
`dsh-plugin-development` for plugin work.

## Where settings live

Change configuration in dotfiles, not in `~/.dsh` or the installed Nix store.
Use a worktree branch for the edit and follow the `git-workflow` skill.

| Change | Edit |
| --- | --- |
| Web profile settings: providers, default model, UI rows, plugin config rows | `nix/apps/dsh/web-patches.yml` |
| Bundles and rows for Web or headless, user profile patches | `nix/apps/dsh/profiles.nix` (`templates.<name>.extraPlugins`, `userPatches`, `userPatchesFile`, `profiles.<name>`) |
| Shared patch for every profile: default workspace parent and other non-secret machine settings | `nix/apps/dsh/program.nix` (`programs.dsh.homePatchesFile`) |
| Telemetry opt-out | dsh-nix default; opt in with `programs.dsh.telemetry.enable = true` (in a machine file, `settings.programs.dsh.telemetry.enable = true;`) |
| Web service: `publicHost` (required, no default), `port`, `extraTrustedHosts`, `tokenFile`/`brokerEnvironmentFile`, `extraArgs` | set per-host values in `settings.services.dshWeb.*` in `nix/machines/<host>.nix`; `options.nix`/`web.nix` define the module. Enable in a machine file with `features = [ ../features/dsh-web.nix ]` and `publicHost` |
| Agent skills | `skills/<name>/SKILL.md` in dotfiles (auto-discovered and synced on switch) |
| Plugin package | Its own repository (for example `dsh-ghq`), packaged as a Nix package or flake (see `dsh-plugin-development`); wire it in `flake.nix` and `profiles.nix` |

Secrets stay outside Nix (the store is world-readable):

- Provider API keys for DSH Web: `~/.config/llm/keys.env` (created mode 0600 if
  missing; existing permissions left alone). Only the Web service reads it, not
  the CLI, token watcher, or broker; all assignments are exposed to Web, so
  include only keys intended for it. After editing, ask the user to restart
  `dsh-web.service`.
- Broker secret: `~/.config/dsh/broker.env` (created mode 0600 if missing; set
  mode 0600 before adding the secret if supplying the file). After replacing the
  placeholder, restart only `dsh-token-broker.service` and update Traefik's
  `X-DSH-Token-Broker` header.

`nix/apps/dsh/README.md` is the setup, recovery and profile-update reference;
`nix/agent-skills/README.md` covers skill sources and targets; `nix/README.md`
covers applying the configuration. For the managed DSH, install only through
dsh-nix's `programs.dsh` (no `npm`/`npx`, `nix profile install`, or second `dsh`
package in `home.packages`); keep `llm-agents.dsh` out of `home.packages` (it is
commented out in `nix/home.nix`) so the CLI and managed profiles stay on the
same build.

## Changing configuration

1. Identify the owning file from the table and edit the dotfiles worktree.
   Local UI edits in `~/.dsh/profiles/<name>/cordis.patch.yml` are writable and
   dsh-nix carries compatible rows across updates, but only dotfiles changes
   are reproducible from this repository.
2. Do not install/remove bundles or enable optional bundles on a managed
   profile via the Web Plugins page, `dsh plugin --profile <name> add`/`remove`,
   or `plugin_manager`; those change the profile's package tree and block
   replacement. Declare bundles and rows in `profiles.nix` instead.
3. Verify without activating: `nix run .#build -- --host <host>` (for example
   `hermes-vm`) builds the Home Manager generation without touching `~/.dsh` or
   restarting Web. Do not use `nix run .` or `nix run .#switch` as a build check.
   Stage new files with `git add` first; Git-backed flakes ignore untracked
   files.
4. Commit, push and open a PR. Ask the user to apply the change with
   `nix run .#switch` (or `nix run .`). Do not run the switch on your own; run
   it only when the user explicitly asks. Before switching, ask the user to stop
   any other running DSH process that writes to profiles and to cancel an active
   Web turn. Auto-resume can otherwise start a new turn on restart,
   incurring charges and potentially repeating interrupted tool calls or causing
   duplicate actions. The switch activates Home Manager, may replace managed
   profiles and may restart `dsh-web.service`, interrupting the current Web
   session.
5. After the switch, Web restarts automatically when the effective home patch,
   the Web profile patch (`web-patches.yml`) or the Web template plugin list
   changes. Restart headless and other running DSH processes to pick up changes
   that affect them.

Restarting `dsh-web.service` directly (for example after editing `keys.env`)
has the same session-interrupting effect; ask the user unless they explicitly
request the restart.

On a profile conflict, back up the affected profile outside `~/.dsh/profiles`,
compare its `cordis.patch.yml` with the artifact named in
`~/.dsh/profiles/<name>/.dsh-nix-stamp`, and reconcile before retrying. If the
old artifact is gone, move the profile aside and reapply local settings after
the switch; do not delete just the stamp. `removeOrphanProfiles = true` keeps
profiles with edits or `compatibility.json` grants and reports them. `~/.dsh`
and `~/.dsh/profiles` must be real directories, not symlinks.
`~/.dsh/cordis.patch.yml` is a Home Manager link to the Nix store; an unmanaged
file there blocks the switch. `~/.dsh/profiles/<name>/cordis.yml` is rewritten
by DSH at startup and is not a place for settings. Re-enabling telemetry can
attach history recorded while uploads were off when a session is resumed.

## nix run cautions

- `nix run .` is the default app and runs `home-manager switch -b backup`; it
  activates the configuration and can restart the service hosting this session.
  Leave it to the user.
- `nix run .#build` only builds the generation. It is the safe way to check a
  dotfiles change locally; it writes a gitignored `result` link and does not
  activate. `nix run .#generations` only lists generations and rejects host
  selectors.
- Host selection uses the short hostname (`uname -n` before the first dot);
  unregistered hosts get the common profile. Override with `-- --host NAME` or
  `-- --default` as the first argument after `--`; an unknown explicit host
  fails.
- `nix run` of another flake or package runs an unmanaged binary outside Home
  Manager. Do not use it to launch DSH against the managed `~/.dsh` or install
  plugins into managed profiles; it may use the default `~/.dsh` and execute
  unreviewed code. For development, use the plugin repository's build/tests or
  an isolated `DSH_HOME` launch (`dsh-plugin-development`), and add tools to
  dotfiles for persistent use.

## Plugin development

For developing, testing, packaging or troubleshooting a DSH plugin or bundle,
load the `dsh-plugin-development` skill. This skill owns where the managed
profiles declare bundles and rows, and how configuration changes are applied.

## Skills distribution

`~/.agents/skills` is one managed target; agent-skills-nix (the Home Manager
module that distributes skills) also syncs per-agent targets such as
`~/.claude/skills` and `~/.config/opencode/skills` with `rsync --delete` on
switch. Author skills in dotfiles `skills/<name>/SKILL.md`; the local source
installs everything discovered there without a list edit. DSH reads the shared
`~/.agents/skills`; `~/.dsh/skills` is for DSH-only skills and takes precedence.
Do not add or edit files in managed target directories. Activation stops if a
non-empty target lacks `.agent-skills-managed.json`, and `-b backup` does not
cover this sync. `AGENT_SKILLS_FORCE=1` replaces each target's contents, so back
up first and use it only on explicit user request.
