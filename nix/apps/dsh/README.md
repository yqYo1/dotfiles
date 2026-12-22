# DSH

`programs.dsh` installs dsh; the shipped profile templates are read from the
installed package.

## DSH Web behind Traefik

`services.dshWeb` binds DSH Web to a random loopback address and runs a small
Rust broker on the tailnet address with the same port. The broker is the only
ingress: it proxies every request to DSH and handles the index token exchange.

## Components

- `dsh-web.service` — `dsh web --no-open --host <random 127.x.x.x>` on `port`
  with `--trusted-host <publicHost>` and `--public-url <scheme>://<publicHost>/`.
  The chosen loopback address is written to `%t/dsh-web/loopback` for the broker.
- `dsh-token-watch.service` — follows the current systemd invocation's journal
  and writes `$DSH_HOME/web-token` with mode 0600.
- `dsh-token-broker-env.service` — runs once before each broker start to create
  the environment file if missing. The proxy itself keeps read-only access to
  the home directory.
- `dsh-token-broker.service` — the Rust broker from `cmd/dsh-token-broker/`.
  It binds the tailnet address on the same `port` and proxies every request to
  the loopback DSH, handling the index token exchange itself.
- `cmd/dsh-token-broker/` is an independent flake with its own
  `packages.<system>.default` and `checks.<system>.default`; the dotfiles
  flake consumes the package as a path input and does not define its build,
  dependencies, or tests.

## Enable

Add `../features/dsh-web.nix` to `features` in a
[machine configuration](../../README.md#shared-machine-configurations) and set
`settings.services.dshWeb.publicHost` to the hostname browsers use to reach
Traefik, without a URL scheme or path. This option has no default. The common
configuration leaves DSH Web off and does not need a hostname.

Use the same hostname in Traefik. Replace `dsh.example.test` in the examples
below with your public hostname. If you override `settings.services.dshWeb.port`
(default `30304`), update the Traefik backend and network policy to match.

The broker bind address is read from
`tailscale0` (IPv4 `inet` by default) when the service starts; DSH binds a
random `127.0.0.0/8` address chosen on each start.

Before each start, the initializer creates `~/.config/dsh/broker.env` (mode
`0600`) if it is missing. To change the location for a machine, set
`settings.services.dshWeb.brokerEnvironmentFile` to an absolute path to a
single file.
systemd interprets `EnvironmentFile` as a pattern, so the module rejects
wildcards (`*`, `?`), brackets (`[`, `]`) and backslashes. Use a normalized
path without empty, `.` or `..` components, control characters or trailing
spaces. Spaces inside the path and literal `%` characters are supported.

If you provision the file before the first switch, set its mode to `0600`
before adding the secret. For a symlink, protect the target file. The
initializer warns if group or other permissions are set but never changes
an existing file or its permissions.

The generated [template](../../../cmd/dsh-token-broker/broker.env.example)
contains this assignment:

```dotenv
DSH_BROKER_SECRET=replace-here
```

Replace `replace-here` with a strong random secret. Use printable ASCII with
no leading or trailing spaces so the HTTP header reaches the broker unchanged.
For example, you can generate a value with `openssl rand -hex 32`. Neither
OpenSSL nor hexadecimal encoding is required.

The broker stays inactive if the value read by systemd is missing, blank,
invalid for this header, or still set to the current or previous placeholder.
Set Traefik's `X-DSH-Token-Broker` header to the same value, then restart only
the broker:

```sh
systemctl --user restart dsh-token-broker.service
```

For boot without an interactive login, enable lingering once:

```sh
sudo loginctl enable-linger "$USER"
```

## Traefik

Create a DNS record for your public hostname pointing at the Traefik host; the
`certResolver` below needs it. Traefik routes every request to the broker; the
broker forwards to DSH. Keep `passHostHeader = true`; DSH's Host/Origin fence
requires the public authority.

Save the following in Traefik's dynamic configuration (TOML) file, for example
`/etc/traefik/dynamic.toml` loaded by the file provider:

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
  users = ["you:$apr1$..."]
```

The DSH host must carry `tag:dsh` and the Traefik host `tag:traefik`. The
Headscale policy must allow Traefik to reach the DSH host on port 30304. This
is the grants form (Headscale's current syntax; the legacy `acls` form needs
`"action": "accept"` and ports in `dst` instead):

```json
{
  "grants": [
    { "src": ["tag:traefik"], "dst": ["tag:dsh"], "ip": ["tcp:30304"] }
  ]
}
```

The broker binds only the tailnet address; the loopback DSH needs no inbound
rule. Restrict the DSH host firewall to the Traefik tailnet address on
`tcp/30304`, for example with an `nft` rule equivalent to allowing
`<traefik-tailnet-ip>` to `tcp dport 30304`. `dsh-auth` is the real user gate;
the broker secret only protects the Traefik-to-broker header. Do not expose the
broker port to clients.

## Verify

```sh
# On the DSH host: print its tailnet address.
ip -4 -o addr show dev tailscale0 | awk '{print $4}' | cut -d/ -f1

# On the Traefik host: use the address printed above.
DSH_IP=<dsh-tailnet-ip>
curl -sS -o /dev/null -w '%{http_code}\n' -H 'X-DSH-Token-Broker: <secret>' -H 'Host: dsh.example.test' "http://$DSH_IP:30304/manifest.webmanifest"
curl -sS -o /dev/null -w '%{http_code}\n' -H 'X-DSH-Token-Broker: <secret>' -H 'Host: dsh.example.test' "http://$DSH_IP:30304/"
```

The first is `200` when the request carries the broker secret; without it the
broker returns `403`. A request to `/` with the secret and no cookie is a `303`
with `Set-Cookie` after the broker exchanges the stored launch token; with a
valid DSH cookie it is a `200` index. In a browser, open
`https://dsh.example.test/` without a token and reload once.

For the index token exchange the broker answers `502` when DSH is unreachable
or returns an oversized body, `504` when DSH does not answer within 10 seconds,
and `503` while the token file is missing. Other proxied requests use a 30 s
upstream deadline, a 256 MiB request-body cap, and stream their bodies; the
index body cap (1 MiB by default, up to 256 MiB via `DSH_MAX_BODY_BYTES`)
applies only to the token exchange. `HEAD` on
the index works like `GET` without a body. WebSocket requests to
`/api/remote.mux` are proxied through the broker as well.

After a DSH restart, `~/.dsh/web-token` updates within a few seconds and a
browser without a DSH cookie can enter without copying the journal URL.

A home-manager switch recreates the units, but an explicit restart is the
simple way to apply a changed secret or definition:
`systemctl --user restart dsh-web` also restarts the watcher and broker through
`PartOf`. Restarting `dsh-web` mints a new token; the watcher republishes it
automatically. The token file is removed when `dsh-web` stops, so during the
restart the index answers `503` until the watcher has republished the new
token, usually within a few seconds. The initializer and broker each allow
ten starts in five minutes. If systemd reports `start-limit-hit`, reset the
failed units before starting again:

```sh
systemctl --user reset-failed dsh-web.service dsh-token-watch.service dsh-token-broker-env.service dsh-token-broker.service
systemctl --user restart dsh-web
```

## Profiles and rollback

`profiles.nix` enables `web` and `headless` and disables `sdk`, `sdk-minimal`
and `acp`; with `removeOrphanProfiles = true` the disabled profiles are removed
on activation. Back up `~/.dsh/profiles` before the first switch if those
profiles matter. To roll back, remove the feature from the machine configuration
or set `settings.services.dshWeb.enable = false`, then switch. Remove
`~/.dsh/web-token` and `~/.config/dsh/broker.env` if they should not remain.
