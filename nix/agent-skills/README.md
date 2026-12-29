# Agent skills

The [Home Manager module](default.nix) uses
[agent-skills-nix](https://github.com/Kyure-A/agent-skills-nix) to build one
bundle from the selected **sources**. Each enabled **target** installs that
bundle in an agent's user directory.

## Adding skills

- **Local:** create and stage `skills/<name>/SKILL.md` in the repository's
  [skills/](../../skills/) directory. This is a source for the bundle, not a
  project skill directory such as `.agents/skills/`. No list edit is needed.
- **Third-party:** pin the repository as a `flake = false` input in the
  [root flake](../../flake.nix). In [default.nix](default.nix), add its `path`
  and `subdir` to `programs.agent-skills.sources` and select the source in
  `skills.enableAll`. New upstream skills become available when the pin moves.

For nested catalogs, `skills.explicit` maps discovered paths to flat
`<target>/<skill>/SKILL.md` entries. For overlapping catalogs, filter out
skills already provided by another source. An empty source, duplicate skill
IDs or conflicting names after flattening can stop evaluation.

## Selecting targets

`agentTargets` in [default.nix](default.nix) maps packages to targets.
Detection checks `home.packages`, not `programs.*.enable`. It matches
`lib.getName` against `names`, or the output path against a derivation in
`packages` for a custom build.

DSH, OMP and Orca each enable the `agents` target. DSH reads
`~/.agents/skills` by default, so it needs no second copy in `~/.dsh/skills`.
The latter stays available for DSH-specific skills and takes precedence over
shared skills with the same name.

For an agent installed outside Home Manager, add its target name to
`enableWithoutPackage`. This supplements package detection. Unknown target
names fail evaluation.

```nix
{
  programs.agent-skills.enableWithoutPackage = [ "codex" ];
}
```

A package rename can disable a target, and an unrelated package with the
same name can enable it. To opt out, set
`programs.agent-skills.targets.<name>.enable` to `false`. Disable both
`agents` and `codex` to stop syncing their shared `~/.agents/skills`.
Activation warns about files left in a known managed destination after the
last target is disabled. It does not remove them: inspect and move them
aside if the agent should stop loading them.

`CLAUDE_CONFIG_DIR` changes the Claude skills destination at activation, not
where [Home Manager](../apps/xdg.nix) writes `claude/ccusage.json` under
`$XDG_CONFIG_HOME`. Check the old directory when changing the destination.

## Existing directories

Dry runs print the sync command without changing the directories. On a real
switch, Home Manager's `-b` backup option does not cover the skill sync.

Sync uses `rsync --delete`. Keep custom files out of managed directories.
Activation stops if a non-empty target lacks `.agent-skills-managed.json`.
**`AGENT_SKILLS_FORCE=1` replaces the contents rather than merging them.**

Back up the directory first. For example, if the backup path is unused:

```sh
mv ~/.agents/skills ~/.agents/skills.bak
```

[Add any skills you want to keep](#adding-skills) to the local source, then
[apply the configuration](../README.md#applying-the-configuration).

## Verify

From the repository root, replace `CONFIG` with the name of your
`homeConfigurations` entry. Compare the bundle with the target directory
and the agent's skill list:

```sh
bundle=$(nix build --no-link --print-out-paths \
  '.#homeConfigurations."CONFIG".config.programs.agent-skills.bundlePath') &&
  ls "$bundle"
ls ~/.agents/skills
```
