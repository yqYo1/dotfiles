{ pkgs, dsh }:

let
  instruction = "Skill policy: before acting, always check whether any available skill applies to the task. If an applicable skill exists, you must use it. Load the applicable skill and follow its full instructions unless the user gives an explicit, specific instruction that overrides them.";

  # Build a configuration-only bundle from the shipped profile patches. Every
  # persona prefix in the selected patches gets the skill policy appended.
  # Reading the installed DSH keeps preset updates intact across upgrades.
  mkBundle =
    {
      name,
      packageName,
      files,
    }:
    pkgs.runCommand name
      {
        nativeBuildInputs = [ pkgs.yq-go ];
        inherit instruction;
      }
      ''
        set -eu
        mkdir -p "$out"
        cp ${
          pkgs.writeText "${name}-package.json" (
            builtins.toJSON {
              name = packageName;
              version = "1.0.0";
              private = true;
              type = "module";
              dsh = {
                bundle = {
                  patch = "./cordis.patch.yml";
                };
              };
            }
          )
        } "$out/package.json"
        : > "$out/cordis.patch.yml"
        for file in ${files}
        do
          ${pkgs.yq-go}/bin/yq -o=yaml '
            [ .[]
              | if (has("id") and .id == "system-prompt" and (.config | has("personaPrefix"))) then
                  {"id": .id, "config": (.config | .personaPrefix += "\n\n" + strenv(instruction))}
                elif has("insert") then
                  .insert[]
                  | select(.name == "@deepseek-ai/dsh-agent-preset")
                  | . as $preset
                  | ($preset.config.plugins | map(select(.name == "@deepseek-ai/dsh-persona")) | length) as $personas
                  | if $personas != 1 then
                      error("preset " + $preset.id + " must have exactly one persona row")
                    else
                      {"id": .id, "name": .name, "config": (.config | .plugins = (.plugins | map(if .name == "@deepseek-ai/dsh-persona" then .config.prefix += "\n\n" + strenv(instruction) else . end)))}
                    end
                else select(false) end ]
          ' "$file" > "$out/.rows"
          if ! grep -q '^- ' "$out/.rows"; then
            echo "no persona prompt targets in $file" >&2
            exit 1
          fi
          cat "$out/.rows" >> "$out/cordis.patch.yml"
        done
        rm -f "$out/.rows"
      '';
in
{
  inherit instruction;

  webBundle = mkBundle {
    name = "dsh-skill-prompt-web";
    packageName = "@local/dsh-skill-prompt-web";
    files = ''
      "${dsh}/packages/bundle/web-app/cordis.patch.yml" ${dsh}/packages/bundle/web-app/presets/*.patch.yml
    '';
  };

  headlessBundle = mkBundle {
    name = "dsh-skill-prompt-headless";
    packageName = "@local/dsh-skill-prompt-headless";
    files = ''"${dsh}/packages/bundle/headless/cordis.patch.yml"'';
  };
}
