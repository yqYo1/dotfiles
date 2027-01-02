{ pkgs, config }:

let
  inherit (pkgs) lib;
  cfg = config.programs.dsh;
  bundles = import ./profile-bundles.nix {
    inherit pkgs;
    dsh = cfg.package;
  };
  profiles = [
    "web"
    "headless"
  ];
  managed = name: (cfg.templates.${name}.enable or false) || (cfg.profiles.${name}.enable or false);
  patchSource = config.home.file.".dsh/cordis.patch.yml".source;
  webTemplate = cfg.templates.web.enable or false;
  webPatchesSource = builtins.path { path = cfg.templates.web.userPatchesFile; };
  preflight = pkgs.writeShellScript "dsh-check-profiles" config.home.activation.dshCheckProfiles.data;
  activate = pkgs.writeShellScript "dsh-activate-profiles" config.home.activation.dshProfiles.data;
in
# Exercise DSH's composition, not just the patch: unmatched row IDs are warnings.
assert
  !(webTemplate && (config.services.dshWeb.enable or false))
  || lib.elem (toString webPatchesSource) config.systemd.user.services.dsh-web.Unit.X-Restart-Triggers;
assert
  !(config.services.dshWeb.enable or false)
  || config.systemd.user.services.dsh-web.Service.TimeoutStopSec == 90;
assert
  !(config.services.dshWeb.enable or false)
  || config.systemd.user.services.dsh-web.Unit.X-SwitchMethod == "keep-old";
assert
  !(config.services.dshWeb.enable or false)
  || config.systemd.user.services.dsh-web.Service.Restart == "always";
assert
  !(config.services.dshWeb.enable or false)
  || lib.all (unit: lib.elem unit config.systemd.user.services.dsh-web.Unit.Wants) [
    "dsh-token-watch.service"
    "dsh-token-broker.service"
  ];
pkgs.runCommand "dsh-profiles" { nativeBuildInputs = [ pkgs.yq-go ]; } ''
  skillPolicy=${lib.escapeShellArg bundles.skillPolicy}
  subagentPolicy=${lib.escapeShellArg bundles.subagentPolicy}
  export skillPolicy subagentPolicy
  export HOME="$TMPDIR/home"
  export DSH_HOME="$HOME/.dsh"
  patch="$DSH_HOME/cordis.patch.yml"
  mkdir -p "$HOME" "$TMPDIR/other"
  ${preflight}
  for root in "$DSH_HOME" "$DSH_HOME/profiles"; do
    ln -s "$TMPDIR/other" "$root"
    if ${preflight} 2>/dev/null; then echo "Accepted symlink: $root" >&2; exit 1; fi
    unlink "$root"
    mkdir "$root"
  done

  # Even an identical unmanaged file must not be moved aside by switch -b.
  cp ${patchSource} "$patch"
  if HOME_MANAGER_BACKUP_EXT=backup ${preflight} 2>error; then
    echo 'Accepted unmanaged home patch' >&2; exit 1
  fi
  grep -F 'refusing to replace unmanaged' error
  unlink "$patch"
  ${preflight}
  ${activate}

  # DSH would silently synthesize a missing profile during --dump-config.
  for profile in ${lib.escapeShellArgs (builtins.filter managed profiles)}; do
    test -s "$DSH_HOME/profiles/$profile/package.json" || {
      echo "Missing managed profile: $profile" >&2
      exit 1
    }
  done

  ${lib.optionalString (managed "web") ''
    yq -e '.dsh.profile.bundles | contains(["@deepseek-ai/dsh-experimental-forge-bundle"])' \
      "$DSH_HOME/profiles/web/package.json"
  ''}

  # Reapplying the managed profile must not discard an application edit.
  ${lib.optionalString (managed "web") ''
    localPatch="$DSH_HOME/profiles/web/cordis.patch.yml"
    printf '\n# local preference\n' >> "$localPatch"
    cp "$localPatch" before
    ${preflight}
    ${activate}
    cmp before "$localPatch"
  ''}

  dumpProfiles() {
    ln -sfn "$1" "$patch"
    for profile in ${lib.escapeShellArgs profiles}; do
      ${cfg.package}/bin/dsh --profile "$profile" --dump-config > "$profile.yml" 2> diagnostics || {
        cat diagnostics >&2; exit 1
      }
      comm -23 <(sort diagnostics) <(sort "$profile.allowed") > unexpected
      if [[ -s unexpected ]]; then cat unexpected >&2; exit 1; fi
      if [[ $profile == web ]]; then
        yq -e '
          [.[] | select(.id == "agent-default-model")] | select(length == 1) | .[0].config
          | (.provider == "fireworks-nexus"
             and .model == "deepseek-v4p1-flash-1214-ultrafast"
             and .reasoningEffort == "max")
        ' web.yml
      else
        yq -e '
          [.[] | select(.id == "agent-default-model")] | select(length == 1) | .[0].config
          | (.provider == "deepseek-official" and .model == "deepseek-flash")
        ' headless.yml
      fi
    done
    echo "Checking web: workspace-controller"
    dataHome=${lib.escapeShellArg config.xdg.dataHome} yq -e '
      [.[] | select(.id == "workspace-controller")] | select(length == 1) | .[0]
      | select((has("disabled") | not) or (.disabled | tag) == "!!null" or
               ((.disabled | tag) == "!!bool" and .disabled == false))
      | ((.config.documentsDirectory | tag) == "!!str" and .config.documentsDirectory == strenv(dataHome))
    ' web.yml
    yq -e '[.[] | select(.id == "workspace-controller")] | length == 0' headless.yml

    yq -e '
      [.[] | select(.id == "session-auto-resume" or .name == "@deepseek-ai/dsh-session-auto-resume")]
      | length == 0
    ' headless.yml
    ${lib.optionalString webTemplate ''
      echo "Checking web: session-auto-resume"
      yq -e '
        [.[] | select(.id == "session-auto-resume" or .name == "@deepseek-ai/dsh-session-auto-resume")]
        | select(length == 1) | .[0]
        | select(.id == "session-auto-resume" and .name == "@deepseek-ai/dsh-session-auto-resume")
        | select((has("disabled") | not) or (.disabled | tag) == "!!null" or
                 ((.disabled | tag) == "!!bool" and .disabled == false))
        | ((.config.policy == null or .config.policy == "resume") and
           (.config.unsettledPolicy == null or .config.unsettledPolicy == "ask") and
           (.config.settleMs == null or .config.settleMs == 60000))
      ' web.yml

      echo "Checking web: pi-ai providers"
      yq -e '
        [.[] | select(.id == "llm-pi-ai")] | select(length == 1) | .[0].config.providers
        | .["opencode-go"] as $go | .["fireworks-nexus"] as $nexus
        | ($go.apiKeyEnv == "OPENCODE_API_KEY"
          and ($go.models | length == 1)
          and $go.models[0].id == "deepseek-v4.1-flash"
          and ($go | has("api") | not) and ($go | has("baseURL") | not)
          and $nexus.apiKeyEnv == "FIREWORKS_API_KEY"
          and $nexus.api == "openai-completions"
          and $nexus.baseURL == "https://api.fireworks.ai/inference/v1"
          and ($nexus.models | length == 2)
          and $nexus.models[0].id == "deepseek-v4p1-flash-1214"
          and $nexus.models[0].name == "DeepSeek V4.1 Flash 1214"
          and $nexus.models[1].id == "deepseek-v4p1-flash-1214-ultrafast"
          and $nexus.models[1].name == "DeepSeek V4.1 Flash 1214 Ultra-fast")
      ' web.yml

      echo "Checking web: profile settings"
      yq -e '
        [.[] | select(.id == "ui-settings-general")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-client-ui-settings-general")
        | select(.config.welcomeNoticeVersion == "2026-09-28.1")
      ' web.yml
      yq -e '
        [.[] | select(.id == "ui-sidebar-documentpreview")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-client-ui-sidebar-documentpreview")
        | select(.config.newFilePreview == false)
      ' web.yml
      yq -e '
        [.[] | select(.id == "session-log-deepseek")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-session-log-deepseek")
        | select(.config.enabled == false)
      ' web.yml
      yq -e '
        [.[] | select(.id == "agent-team")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-agent-team")
        | select(.config.maxTasks == 256 and .config.defaultEnabled == true)
      ' web.yml
      echo "Checking web: subagent"
      yq -e '
        [.[] | select(.id == "subagent")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-subagent")
        | select(.config.maxActiveSubagents == 16)
      ' web.yml
      yq -e '
        [.[] | select(.id == "subagent-model-selection-settings")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-tool-subagent/model-selection-settings")
        | select(.config.defaultModel.provider == "opencode-go"
                 and .config.defaultModel.model == "deepseek-v4.1-flash")
      ' web.yml
      yq -e '
        [.[] | select(.name == "@deepseek-ai/dsh-agent-preset")
          | .config.plugins[] | select(.name == "@deepseek-ai/dsh-tool-subagent")]
        | length >= 6
      ' web.yml
      yq -e '
        [.[] | select(.name == "@deepseek-ai/dsh-agent-preset")
          | .config.plugins[] | select(.name == "@deepseek-ai/dsh-tool-subagent")
          | select(.config.agentOptions.provider != "opencode-go"
                or .config.agentOptions.model != "deepseek-v4.1-flash"
                or .config.agentOptions.reasoningEffort != "max")]
        | length == 0
      ' web.yml
      yq -e '
        [.[] | select(.id == "forge-gitlab")] | select(length == 1) | .[0]
        | select((.disabled | tag) == "!!bool" and .disabled == true)
      ' web.yml
      yq -e '
        [.[] | select(.id == "auxiliary-model-session-title")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-auxiliary-model/slot")
        | select(.config.model.provider == "opencode-go"
                 and .config.model.model == "deepseek-v4.1-flash")
      ' web.yml
      yq -e '
        [.[] | select(.id == "auxiliary-model")] | select(length == 1) | .[0]
        | select(.name == "@deepseek-ai/dsh-auxiliary-model")
        | select(.config.model.provider == "opencode-go"
                 and .config.model.model == "deepseek-v4.1-flash"
                 and .config.reasoningEffort == "low")
      ' web.yml
    ''}
    yq -e '
      [.[] | select(.id == "llm-pi-ai")] | select(length == 1) | .[0].config.providers
      | (.["opencode-go"] == null and .["fireworks-nexus"] == null)
    ' headless.yml

    echo "Checking skill and subagent prompts"
    yq -e '
      [.[] | select(.name == "@deepseek-ai/dsh-agent-preset")
        | (.config.plugins | map(select(.name == "@deepseek-ai/dsh-persona")) | length) == 1]
      | length > 0 and all
    ' web.yml
    yq -e '
      [.[] | select(.name == "@deepseek-ai/dsh-agent-preset")
        | .config.plugins[] | select(.name == "@deepseek-ai/dsh-persona")
        | .config.prefix | contains(strenv(skillPolicy))]
      | length > 0 and all
    ' web.yml
    yq -e '
      [.[] | select(.name == "@deepseek-ai/dsh-agent-preset")
        | select(.config.plugins | map(select(.name == "@deepseek-ai/dsh-tool-subagent")) | length > 0)
        | .config.plugins[] | select(.name == "@deepseek-ai/dsh-persona")
        | .config.prefix | contains(strenv(subagentPolicy))]
      | length > 0 and all
    ' web.yml
    yq -e '
      [.[] | select(.name == "@deepseek-ai/dsh-agent-preset")
        | select(.config.plugins | map(select(.name == "@deepseek-ai/dsh-tool-subagent")) | length == 0)
        | .config.plugins[] | select(.name == "@deepseek-ai/dsh-persona")
        | select(.config.prefix | contains(strenv(subagentPolicy)))]
      | length == 0
    ' web.yml
    yq -e '
      [.[] | select(.id == "system-prompt")
        | .config.personaPrefix | contains(strenv(skillPolicy))]
      | length == 1 and all
    ' web.yml
    yq -e '
      [.[] | select(.id == "system-prompt")
        | select(.config.personaPrefix | contains(strenv(subagentPolicy)))]
      | length == 0
    ' web.yml
    yq -e '
      [.[] | select(.id == "system-prompt")
        | ((.config.personaPrefix | contains(strenv(skillPolicy))) and
           (.config.personaPrefix | contains(strenv(subagentPolicy))))]
      | length == 1 and all
    ' headless.yml
    yq -e '
      [.[] | select(.name == "@deepseek-ai/dsh-tool-subagent")
        | select((has("disabled") | not) or (.disabled | tag) == "!!null" or
                 ((.disabled | tag) == "!!bool" and .disabled == false))]
      | length >= 1
    ' headless.yml
  }

  disabled() {
    echo "Checking $1: $2"
    id="$2" yq -e '
      [.[] | select(.id == strenv(id))] | select(length == 1) | .[0]
      | ((.disabled | tag) == "!!bool" and .disabled == true)
    ' "$1.yml"
  }

  # Opt-in passes through the workspace patch, not an empty home layer.
  # Exercise that composition on every build, including the default-off CI host.
  touch web.allowed
  printf 'dsh: [%s] patch: entry "%s" not found\n' "$patch" workspace-controller > headless.allowed
  dumpProfiles ${cfg.homePatchesFile}
  if ${lib.boolToString cfg.telemetry.enable}; then
    cmp ${patchSource} "$patch"
  else
    # Only the opt-out patch also addresses the two Web-only desktop senders.
    printf 'dsh: [%s] patch: entry "%s" not found\n' \
      "$patch" desktop-product-telemetry "$patch" product-analytics >> headless.allowed
    dumpProfiles ${patchSource}
    for profile in ${lib.escapeShellArgs profiles}; do
      disabled "$profile" session-telemetry-otel
      disabled "$profile" session-log-deepseek
      disabled "$profile" plugin-package-inventory-deepseek
    done
    disabled web desktop-product-telemetry
    disabled web product-analytics
  fi
  touch "$out"
''
