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
- `dsh-token-broker.service` — the Rust broker from `cmd/dsh-token-broker/`.
  It binds the tailnet address on the same `port` and proxies every request to
  the loopback DSH, handling the index token exchange itself.
- `cmd/dsh-token-broker/` is an independent flake with its own
  `packages.<system>.default` and `checks.<system>.default`; the dotfiles
  flake consumes the package as a path input and does not define its build,
  dependencies, or tests.

## Enable

```nix
services.dshWeb = {
  enable = true;
  publicHost = "dsh.example.com";   # the browser-facing authority
  # port = 30304;  # managed in service.nix
  # publicHttps = true;
};
```

The module is disabled by default. The broker bind address is read from
`tailscale0` (IPv4 `inet` by default) when the service starts; DSH binds a
random `127.0.0.0/8` address chosen on each start. Only `publicHost` is required.

Create the broker environment file with mode 0600. It contains the shared
Traefik-to-broker secret; the module supplies the rest of the broker's
environment.

```sh
install -d -m 700 ~/.config/dsh
umask 077
printf 'DSH_BROKER_SECRET=%s\n' "$(openssl rand -hex 32)" > ~/.config/dsh/broker.env
```

For boot without an interactive login, enable lingering once:

```sh
sudo loginctl enable-linger "$USER"
```

## Traefik

Traefik routes only the index to the broker and everything else to DSH. Keep
`passHostHeader: true`; DSH's Host/Origin fence requires the public authority.

```yaml
http:
  routers:
    dsh-root:
      rule: "Host(`dsh.example.com`) && (Path(`/`) || Path(`/index.html`))"
      priority: 100
      entryPoints: [websecure]
      middlewares: [dsh-auth, dsh-broker-header]
      service: dsh-token-broker
      tls: { certResolver: le }

    dsh:
      rule: "Host(`dsh.example.com`)"
      priority: 10
      entryPoints: [websecure]
      middlewares: [dsh-auth, dsh-broker-header]
      service: dsh-token-broker
      tls: { certResolver: le }

  services:
    dsh-token-broker:
      loadBalancer:
        servers: [{ url: "http://100.64.0.10:30304" }]
        passHostHeader: true

  middlewares:
    dsh-broker-header:
      headers:
        customRequestHeaders:
          X-DSH-Token-Broker: "<same secret as broker.env>"

    dsh-auth:
      basicAuth:
        users:
          - "you:$apr1$..."
```

The Headscale policy must allow Traefik to reach the DSH host on both ports.
This is the grants form (Headscale's current syntax; the legacy `acls` form
needs `"action": "accept"` and ports in `dst` instead):

```json
{
  "grants": [
    { "src": ["tag:traefik"], "dst": ["tag:dsh"], "ip": ["30304"] }
  ]
}
```

Restrict the DSH host firewall to the Traefik tailnet address on those ports.
`dsh-auth` is the real user gate; the broker secret only protects the
Traefik-to-broker header. Do not expose the broker port to clients.

## Verify

```sh
# On the Traefik host
curl -sS -o /dev/null -w '%{http_code}\n' -H 'X-DSH-Token-Broker: <secret>' http://100.64.0.10:30304/manifest.webmanifest
curl -sS -o /dev/null -w '%{http_code}\n' -H 'X-DSH-Token-Broker: <secret>' -H 'Host: dsh.example.com' http://100.64.0.10:30304/
```

The first is `200` when the request carries the broker secret; without it the
broker returns `403`. A request to `/` with the secret and no cookie is a `303`
with `Set-Cookie` after the broker exchanges the stored launch token; with a
valid DSH cookie it is a `200` index. In a browser, open
`https://dsh.example.com/` without a token and reload once.

The broker answers `502` when DSH is unreachable or returns an oversized body,
`504` when DSH does not answer within 10 seconds, and `503` while the token
file is missing. `HEAD` on the index works like `GET` without a body.

After a DSH restart, `~/.dsh/web-token` updates within a few seconds and a
browser without a DSH cookie can enter without copying the journal URL.

A home-manager switch restarts these units when their definitions change, so a
configuration change takes effect on the next switch. Restarting `dsh-web`
mints a new token; the watcher republishes it automatically.
