# DSH

[Home Manager installs DSH](program.nix) and uses the profile templates from
that package. Back up `~/.dsh/profiles` before the first switch if you need
profiles that [profiles.nix](profiles.nix) disables: `removeOrphanProfiles`
removes them on activation.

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
checks below to match.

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
cookie gives a `200` for `/`.

During the [index token exchange](../../../cmd/dsh-token-broker/src/main.rs),
`502` indicates an unreachable upstream or oversized response, `503` an
unavailable or invalid launch token, and `504` an upstream timeout.

## Restart and rollback

`systemctl --user restart dsh-web` also restarts the broker and the
[token watcher](token-watch.nix). Stopping DSH removes `~/.dsh/web-token`;
the watcher saves the new launch token on startup. If systemd reports
`start-limit-hit`, reset the failed units before retrying:

```sh
systemctl --user reset-failed dsh-web.service dsh-token-watch.service \
  dsh-token-broker-env.service dsh-token-broker.service
systemctl --user restart dsh-web
```

To disable web access, remove the feature or set
`settings.services.dshWeb.enable = false;` and reapply the configuration.
Remove `broker.env` if you no longer need it.
