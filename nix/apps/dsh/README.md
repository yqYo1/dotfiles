# DSH

## Before switching

Stop processes writing to profiles before updating them. `~/.dsh` and
`~/.dsh/profiles` must be directories, not symlinks, if they exist.

Home Manager links the shared patch at `~/.dsh/cordis.patch.yml`. An
unmanaged file there blocks the switch even with `-b backup`. Move it aside
and migrate only non-secret settings to `programs.dsh.homePatchesFile` in
[program.nix](program.nix). The Nix store is world-readable.

The profile patch at `~/.dsh/profiles/<name>/cordis.patch.yml` is writable.
[dsh-nix](https://github.com/yqYo1/dsh-nix#activation) leaves unchanged
profiles in place and carries local UI edits and `compatibility.json` grants
across updates. If Nix also changed the patch, independent rows can merge.
Conflicting edits, an unknown baseline or a locally changed package tree
block replacement. Back up the profile outside `~/.dsh/profiles`, compare
the patch with the artifact named by `.dsh-nix-stamp`, and reconcile before
retrying. If the artifact is gone, move the profile aside and reapply local
settings after the switch. Do not delete just the stamp.

Enabling an optional bundle in the DSH Web Plugins page writes the bundle
list to `~/.dsh/profiles/<name>/package.json`. That local package tree change
blocks managed profile replacement. Declare such bundles in
`templates.<name>.extraPlugins` in [profiles.nix](profiles.nix) instead.

[profiles.nix](profiles.nix) enables orphan removal. Only unmodified, formerly
managed profiles are removed. Profiles with edits or `compatibility.json`
grants are kept and reported. Profile updates do not replace sessions,
credentials, workspaces or attachments.
This configuration does not seed `settings.yaml`.

## Managed defaults

`programs.dsh.telemetry.enable` defaults to `false` in dsh-nix. It adds
overrides to the shared patch to disable the session exporter, session-log
and plugin-inventory uploads, desktop product telemetry and product analytics.
Model requests still include user and session IDs. The patch takes precedence
over profile edits, but a later `--patch`, a different `DSH_HOME` or removing
the link can bypass it. Headless reports skipped Web-only entries because
both profiles share the patch.

To allow upstream behavior, set `programs.dsh.telemetry.enable = true;` and
switch. In a machine file, use `settings.programs.dsh.telemetry.enable = true;`.
This removes only the module's overrides. Resuming a session after opting in
can upload history recorded while telemetry was off.

On first use with no workspaces or session history, Web creates
`deepseek-harness/default-workspace` under Home Manager's `xdg.dataHome`.
Existing workspaces stay in place. Headless keeps its working directory.

## Generated bundles

[profile-bundles.nix](profile-bundles.nix) generates configuration-only bundles
from the installed DSH patches, so preset changes survive DSH upgrades. The Web
bundle appends the skill-use policy to every shipped preset's persona prefix
and the subagent-use policy to every preset that exposes delegation tools (the
other presets receive only the skill policy), and sets the OpenCode Go
DeepSeek V4.1 subagent route (reasoning effort `max`) on every shipped
delegation tool. Its deployment system prompt keeps only the skill policy
because Web presets override that prefix and Web disables host-level delegation
tools. The headless bundle appends both policies to its system prompt because
base keeps host-level delegation tools there.

The subagent policy asks agents to maximize subagent use: delegate work that
can be split, offloaded, or run in parallel instead of doing it serially in the
main context, even when the agent could complete the task alone. It complements
DSH's built-in delegation guidance, which continues to describe the mechanics.
The policy stays Team-agnostic because headless keeps Team mode off by default;
Web enables Agent Teams separately, and DSH's built-in Team guidance covers it.
[program.nix](program.nix) adds the bundles to the Web and headless templates,
and [check-profiles.nix](check-profiles.nix) verifies both policies, the
subagent route, the headless delegation tools and both system prompts.

## Enable

DSH Web is off in the common configuration. To enable it, set `publicHost`
to the hostname browsers use to reach Traefik, without a scheme or path.
It has no default. For example, in `nix/machines/`:

```nix
{
  hosts = [ "server-a" "server-b" ];
  features = [ ../features/dsh-web.nix ];
  settings.services.dshWeb.publicHost = "dsh.example.test";
}
```

[Register the machine file](../../README.md#shared-machine-configurations)
and [apply the configuration](../../README.md#applying-the-configuration).
To start the user services at boot without logging in, run
`sudo loginctl enable-linger "$USER"` once.

Traefik sends all requests, including WebSocket upgrades, to the
[broker](../../../cmd/README.md) on the DSH host's tailnet address. The
broker forwards them to [DSH Web](web.nix) on the same port at a random
loopback address chosen on each start. If you change
`settings.services.dshWeb.port`, adjust the backend, network rules and
checks below to match. Use a fixed port from 1 through 65535. TLS terminates
at Traefik; `publicHttps` describes the browser connection, not the HTTP hop
from the broker to DSH. Add trusted authorities via `extraTrustedHosts`,
not `extraArgs`.

Keep `tokenFile` separate from `brokerEnvironmentFile`, including through
links. The watcher replaces the token on launch and the Web service deletes
it on stop. Use a location outside `/tmp` and `/var/tmp` so the watcher
and broker can see the same file despite their private temporary directories.

### Command search path

The Web service puts the Home Manager profile, the current NixOS system
and the Nix daemon's default profile (`/nix/var/nix/profiles/default/bin`)
ahead of the usual system directories in `PATH`. New commands follow the
profile links when you switch Home Manager generations or upgrade Nix.
The CLI inherits its caller's `PATH`.

### Provider API keys

With DSH Web enabled, Home Manager and the Web startup unit create
`$XDG_CONFIG_HOME/llm/keys.env` (normally `~/.config/llm/keys.env`) if it is
missing. A new file is empty with mode `0600`. Existing files and their
permissions are left alone. Keep this file separate from the launch token
and `broker.env`.

Use one `NAME=value` assignment per line, with the name referenced by the
provider's `apiKeyEnv`. Use systemd `EnvironmentFile` syntax, not shell
commands or `export`. The Web service receives **all** assignments in the
file. Only include keys you intend to make available to DSH Web. This does
not configure the CLI, the token watcher or the broker to read the file.

After editing the file, run `systemctl --user restart dsh-web.service`.
A credential saved in DSH Web under the same name takes precedence.

### DeepSeek V4.1 Flash 1214

The [Web profile](web-patches.yml) adds two providers, selects the Web default
model (Fireworks Nexus Ultra-fast, reasoning effort max), and routes Web
subagents to OpenCode Go DeepSeek V4.1 Flash with reasoning effort max. The
headless profile keeps the upstream default model. Set the key for each
provider you want to use in `keys.env`, restart DSH Web, then select the
provider and model in the conversation's model picker.

- **[OpenCode Go](https://opencode.ai/docs/console/go/)** — `OPENCODE_API_KEY`
  from a Go workspace. Allow **Global** in the workspace's region settings for
  this model. The [Go catalog](https://opencode.ai/inference/go/openai/v1/models)
  currently maps `deepseek-v4.1-flash` to 1214. The alias can move even if
  the display name in DSH stays the same.
- **[Fireworks Nexus](https://docs.fireworks.ai/nexus/harnesses/deepseek)** —
  `FIREWORKS_API_KEY` from [Nexus settings](https://nexus.fireworks.ai/settings/api-keys).
  The [versioned ID](https://docs.fireworks.ai/nexus/open-models)
  `deepseek-v4p1-flash-1214` pins the model instead of using Nexus Auto.
  The opt-in [Ultra-fast](https://docs.fireworks.ai/nexus/ultra-fast) preview
  adds `deepseek-v4p1-flash-1214-ultrafast` for the same model. It costs
  more than the standard entry outside a Lucky drop.

Keep key values out of `web-patches.yml`. If you already edited the `llm-pi-ai`
row in Web, see [Before switching](#before-switching) for how to reconcile it.

### Web profile settings

[profiles.nix](profiles.nix) declares the optional
`@deepseek-ai/dsh-experimental-forge-bundle` bundle in the Web profile.
[web-patches.yml](web-patches.yml) is the Web profile's `userPatchesFile` and
holds the settings that must survive a fresh apply:

- the OpenCode Go and Fireworks Nexus providers;
- the Web default model (`fireworks-nexus` /
  `deepseek-v4p1-flash-1214-ultrafast`, reasoning effort `max`);
- the default subagent model (`opencode-go` / `deepseek-v4.1-flash`) and a
  subagent parallelism limit of `16`; the generated Web preset bundle also
  applies that model with reasoning effort `max` to every shipped delegation
  tool;
- OpenCode Go for session titles and the auxiliary model;
- `agent-team` with `maxTasks: 256` and `defaultEnabled: true`;
- `forge-gitlab` disabled;
- `ui-settings-general` (`welcomeNoticeVersion: 2026-09-28.1`),
  `ui-sidebar-documentpreview` (`newFilePreview: false`) and
  `session-log-deepseek` (`enabled: false`).

The profile patch remains writable, so local UI edits are still carried across
updates, but settings that must be reproduced by applying this repository
belong in `web-patches.yml` or `profiles.nix`.

### Broker secret

If `~/.config/dsh/broker.env` is missing, the [broker initializer](token-broker.nix)
creates it from the [template](../../../cmd/dsh-token-broker/broker.env.example)
with mode `0600`. For a different location, set
[`settings.services.dshWeb.brokerEnvironmentFile`](options.nix) to a
normalized absolute file path without glob syntax.

If you supply the file, set mode `0600` before adding the secret. For a
symlink, protect its target. The initializer warns about group or other
permissions but never changes an existing file or its permissions.

The broker stays inactive until `DSH_BROKER_SECRET` has a valid value.
Replace the placeholder with a strong random secret using printable ASCII
without leading or trailing spaces (for example, use `openssl rand -hex 32`).
Set the same value in Traefik's `X-DSH-Token-Broker` header, then restart
only the broker:

```sh
systemctl --user restart dsh-token-broker.service
```

## Traefik

Point DNS for the public hostname at Traefik. Replace `dsh.example.test`
throughout with that hostname and keep `passHostHeader = true` so DSH can
validate the browser's origin. Basic Auth authenticates users; the shared
header authenticates Traefik to the broker. Neither uses DSH's launch token.

Use Traefik's file provider to load this dynamic configuration, for example
from `/etc/traefik/dynamic.toml`:

```toml
[http.routers.dsh]
  rule = "Host(`dsh.example.test`)"
  entryPoints = ["websecure"]
  middlewares = ["dsh-auth", "dsh-broker-header"]
  service = "dsh-token-broker"

  [http.routers.dsh.tls]
    certResolver = "le"

[http.services.dsh-token-broker.loadBalancer]
  passHostHeader = true
  [[http.services.dsh-token-broker.loadBalancer.servers]]
    url = "http://<dsh-tailnet-ip>:30304"

[http.middlewares.dsh-broker-header.headers.customRequestHeaders]
  X-DSH-Token-Broker = "<same secret as broker.env>"

[http.middlewares.dsh-auth.basicAuth]
  users = ["<user>:<password-hash>"]
```

The broker rewrites `SameSite=Strict` to `SameSite=Lax` on the index exchange
`Set-Cookie` before relaying it. DSH mints its browser cookie as `Strict`, and
a cross-site top-level navigation (for example a link from another site) would
otherwise withhold the cookie on DSH's `303` redirect and loop. `Lax` is still
not sent on cross-site `POST`, `fetch`, iframe, or WebSocket requests.

Allow only Traefik to reach the broker port. Restrict the DSH host's firewall
to Traefik's tailnet address and use a matching Headscale grant, for example:

```json
{
  "grants": [
    { "src": ["tag:traefik"], "dst": ["tag:dsh"], "ip": ["tcp:30304"] }
  ]
}
```

## Verify

On the DSH host, get the tailnet address:

```sh
ip -4 -o addr show dev tailscale0 | awk '{print $4}' | cut -d/ -f1
```

On the Traefik host, use that address to check the broker directly:

```bash
DSH_IP='<dsh-tailnet-ip>'
read -rs -p 'Broker secret: ' secret
printf '\n'
for path in /manifest.webmanifest /; do
  printf 'X-DSH-Token-Broker: %s\n' "$secret" |
    curl -sS -o /dev/null -w '%{http_code}\n' -H @- \
      -H 'Host: dsh.example.test' "http://$DSH_IP:30304$path"
done
unset secret
```

Expect `200` for the manifest and `303` with `Set-Cookie` for `/` without a
cookie. A missing or incorrect broker secret returns `403`. In a browser,
open `https://dsh.example.test/` without a token and reload. A valid DSH
cookie gives a `200` for `/`. Opening the same URL from a link on another site
should also reach the page without a redirect loop.

During the [index token exchange](../../../cmd/dsh-token-broker/src/main.rs),
`502` indicates an unreachable upstream or oversized response, `503` an
unavailable or invalid launch token, and `504` an upstream timeout.

## Restart and rollback

The [Web profile](profiles.nix) enables the experimental **Session auto-resume**
plugin. Headless does not use it. On startup, Web can start a new model turn
for each interrupted session the plugin marked while it was enabled. It asks
first if the previous process stopped before 60 seconds had passed since
startup or the most recent recovery began. Subagents do not resume on their own.

**To prevent automatic continuation, cancel the turn in Web before stopping the service.**
A restart can incur new model charges. The continuation asks the model to check
interrupted tool calls before repeating them; it cannot undo side effects or
prevent duplicate actions. Work interrupted before the plugin was enabled is
not recovered retroactively.

[systemd](web.nix) allows 90 seconds after `SIGTERM` before sending `SIGKILL`
to remaining Web processes. DSH still interrupts generation on `SIGTERM` and
has its own five-second shutdown timer. Neither timer waits for a reply to finish.

The managed Web unit uses `X-SwitchMethod = "keep-old"`: changing the effective
home patch (including the telemetry switch), Web provider patch or Web template
plugin list reloads the unit definition with `daemon-reload` but leaves the
running Web process in place. The new definition takes effect the next time the
service starts. Restart other running DSH processes to pick up changes that
affect them.

The Web unit uses `Restart = "always"`. A clean DSH exit that systemd did not
initiate (for example `/stop-dsh` or the Settings **DSH を停止** / **Stop DSH**
button calling `ctx.appExit(0)`) is followed by a systemd restart, so the newly
loaded unit starts the new generation. An explicit
`systemctl --user stop dsh-web` still stops the service without restarting it.

The [Web profile](profiles.nix) includes the `dsh-web-stop` plugin. Use
`/stop-dsh` in the composer, or **DSH を停止** / **Stop DSH** in
Settings → General (with a confirmation dialog), to stop DSH and let systemd
restart it with the newly loaded unit. The plugin does not restart the service
itself. A switch that adds `keep-old` and the stop plugin for the first time
leaves the old process running; restart it once (for example with
`systemctl --user restart dsh-web` from outside DSH) to load the new definition
and plugin. After that, use `/stop-dsh` or the Settings button.

**Keep uploads disabled when reverting other changes.** DSH retains local
history. If you roll back to a generation that allows uploads, resuming a
session can attach logs and feedback recorded while uploads were off to the
next DeepSeek request. Restore the [managed defaults](#managed-defaults)
before resuming. `DSH_TELEMETRY_DISABLED` alone does not stop these uploads.

`systemctl --user restart dsh-web` also restarts the broker and the
[token watcher](token-watch.nix). A systemd restart after a clean exit starts
them through the Web unit's `Wants` as well. Stopping DSH removes
`~/.dsh/web-token`; the watcher saves the new launch token on startup. If
systemd reports `start-limit-hit`, reset the failed units before retrying:

```sh
systemctl --user reset-failed dsh-web.service dsh-web-env.service \
  dsh-token-watch.service dsh-token-broker-env.service dsh-token-broker.service
systemctl --user restart dsh-web
```

To disable web access, remove the feature or set
`settings.services.dshWeb.enable = false;` and reapply the configuration.
Remove `broker.env` if you no longer need it.
