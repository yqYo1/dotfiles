# DSH

`programs.dsh` installs dsh; the shipped profile templates are read from the
installed package.

## DSH Web behind Traefik

`services.dshWeb` runs DSH Web as a tailnet-bound systemd user service and puts a
small Rust token broker in front of the index route. Traefik never receives the
DSH launch token: the broker exchanges it for DSH's browser cookie on the DSH
host and returns only the cookie.

## Components

- `dsh-web.service` — `dsh web --no-open --host <address from tailscale0>` with
  `--trusted-host <publicHost>` and `--public-url <scheme>://<publicHost>/`.
- `dsh-token-watch.service` — follows the current systemd invocation's journal
  and writes `$DSH_HOME/web-token` with mode 0600.
- `dsh-token-broker.service` — the Rust broker from `cmd/dsh-token-broker/`.
  It owns only `/` and `/index.html`; Traefik sends every other request
  straight to DSH.
- `cmd/dsh-token-broker/` is an independent flake with its own
  `packages.<system>.default` and `checks.<system>.default`; the dotfiles
  flake consumes the package as a path input and does not define its build,
  dependencies, or tests.

## Enable

```nix
services.dshWeb = {
  enable = true;
  publicHost = "dsh.example.com";   # the browser-facing authority
  # port = 3080;
  # brokerPort = 3081;
  # publicHttps = true;
};
```

The module is disabled by default. The bind address is read from `tailscale0`
(IPv4 `inet` by default) when the service starts, so only `publicHost` is
required.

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
      middlewares: [dsh-auth]
      service: dsh
      tls: { certResolver: le }

  services:
    dsh-token-broker:
      loadBalancer:
        servers: [{ url: "http://100.64.0.10:3081" }]
        passHostHeader: true

    dsh:
      loadBalancer:
        servers: [{ url: "http://100.64.0.10:3080" }]
        passHostHeader: true
        healthCheck:
          path: "/manifest.webmanifest"
          interval: "30s"
          timeout: "5s"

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
    { "src": ["tag:traefik"], "dst": ["tag:dsh"], "ip": ["3080,3081"] }
  ]
}
```

Restrict the DSH host firewall to the Traefik tailnet address on those ports.
`dsh-auth` is the real user gate; the broker secret only protects the
Traefik-to-broker header. Do not expose the broker port to clients.

## Verify

```sh
# On the Traefik host
curl -sS -o /dev/null -w '%{http_code}\n' http://100.64.0.10:3080/manifest.webmanifest
curl -sS -o /dev/null -w '%{http_code}\n' -H 'Host: dsh.example.com' http://100.64.0.10:3080/
```

The first is `200`. The second is `401` because the request carries neither a
token nor a DSH cookie; it also shows that the Host fence accepted the public
authority. A broker request with the secret is a `303` with `Set-Cookie`; with
a valid DSH cookie it is a `200` index. In a browser, open
`https://dsh.example.com/` without a token and reload once.

The broker answers `502` when DSH is unreachable or returns an oversized body,
`504` when DSH does not answer within 10 seconds, and `503` while the token
file is missing. `HEAD` on the index works like `GET` without a body.

After a DSH restart, `~/.dsh/web-token` updates within a few seconds and a
browser without a DSH cookie can enter without copying the journal URL.

A home-manager switch restarts these units when their definitions change, so a
configuration change takes effect on the next switch. Restarting `dsh-web`
mints a new token; the watcher republishes it automatically.
