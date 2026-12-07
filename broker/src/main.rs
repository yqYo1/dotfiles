//! Mint DSH's browser cookie behind Traefik without exposing the launch token.
//!
//! The broker owns only the index route. Traefik routes `/` and `/index.html`
//! here; every other request goes straight to DSH. When the browser has no DSH
//! cookie, the broker exchanges the launch token for the cookie and relays the
//! 303 and `Set-Cookie` response. The token never reaches the browser.

use std::collections::HashSet;
use std::env;
use std::fs;
use std::io::Read;
use std::net::{IpAddr, SocketAddr};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use subtle::ConstantTimeEq;
use tiny_http::{Header, Method, Request, Response, Server, StatusCode};

const DEFAULT_MAX_BODY: usize = 16 * 1024 * 1024;

struct Config {
    token_file: PathBuf,
    upstream: String,
    public_host: String,
    bind: SocketAddr,
    add_secure: bool,
    secret: Vec<u8>,
    max_body: usize,
}

impl Config {
    fn from_env() -> Result<Self, String> {
        let token_file = env::var("DSH_TOKEN_FILE").unwrap_or_else(|_| {
            let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
            format!("{home}/.dsh/web-token")
        });
        let upstream = env::var("DSH_UPSTREAM")
            .unwrap_or_else(|_| "http://127.0.0.1:3080".to_string())
            .trim_end_matches('/')
            .to_string();
        if !upstream.starts_with("http://") {
            return Err("DSH_UPSTREAM must be an http:// URL; the broker does not link TLS".into());
        }

        let public_host = env::var("DSH_PUBLIC_HOST")
            .map_err(|_| "DSH_PUBLIC_HOST is required (the browser authority)".to_string())?;
        if public_host.is_empty() {
            return Err("DSH_PUBLIC_HOST must not be empty".into());
        }

        let host = env::var("DSH_BROKER_HOST").unwrap_or_else(|_| "127.0.0.1".to_string());
        let host: IpAddr = host
            .parse()
            .map_err(|_| format!("DSH_BROKER_HOST is not an IP address: {host}"))?;
        let port: u16 = env::var("DSH_BROKER_PORT")
            .unwrap_or_else(|_| "3081".to_string())
            .parse()
            .map_err(|_| "DSH_BROKER_PORT must be a port number".to_string())?;

        let add_secure = match env::var("DSH_PUBLIC_HTTPS").as_deref() {
            Ok("0") | Ok("false") | Ok("no") => false,
            _ => true,
        };

        let secret = env::var("DSH_BROKER_SECRET")
            .map_err(|_| "DSH_BROKER_SECRET is required".to_string())?;
        if secret.is_empty() {
            return Err("DSH_BROKER_SECRET must not be empty".into());
        }

        let max_body = env::var("DSH_MAX_BODY_BYTES")
            .ok()
            .and_then(|value| value.parse().ok())
            .unwrap_or(DEFAULT_MAX_BODY);

        Ok(Self {
            token_file: PathBuf::from(token_file),
            upstream,
            public_host,
            bind: SocketAddr::new(host, port),
            add_secure,
            secret: secret.into_bytes(),
            max_body,
        })
    }
}

struct Upstream {
    status: u16,
    headers: Vec<(String, String)>,
    body: Vec<u8>,
}

fn read_token(path: &Path) -> Result<String, String> {
    let token = fs::read_to_string(path)
        .map_err(|error| format!("cannot read {}: {error}", path.display()))?
        .trim()
        .to_string();
    if token.is_empty() {
        return Err(format!("{} is empty", path.display()));
    }
    if !token
        .bytes()
        .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~'))
    {
        return Err(format!("{} contains an invalid token", path.display()));
    }
    Ok(token)
}

fn fetch(config: &Config, path: &str, cookie: Option<&str>) -> Result<Upstream, String> {
    let agent = ureq::AgentBuilder::new().redirects(0).build();
    let mut request = agent
        .get(&format!("{}{}", config.upstream, path))
        .set("Host", &config.public_host);
    if let Some(cookie) = cookie {
        request = request.set("Cookie", cookie);
    }

    match request.call() {
        Ok(response) => collect(response, config.max_body),
        Err(ureq::Error::Status(status, response)) => {
            collect_with_status(response, status, config.max_body)
        }
        Err(error) => Err(format!("upstream request failed: {error}")),
    }
}

fn collect(response: ureq::Response, max_body: usize) -> Result<Upstream, String> {
    let status = response.status();
    collect_with_status(response, status, max_body)
}

fn collect_with_status(
    response: ureq::Response,
    status: u16,
    max_body: usize,
) -> Result<Upstream, String> {
    let mut headers = Vec::new();
    let mut seen = HashSet::new();
    for name in response.headers_names() {
        if !seen.insert(name.clone()) {
            continue;
        }
        for value in response.all(&name) {
            headers.push((name.clone(), value.to_string()));
        }
    }
    let mut body = Vec::new();
    response
        .into_reader()
        .take(max_body as u64)
        .read_to_end(&mut body)
        .map_err(|error| format!("cannot read upstream body: {error}"))?;
    Ok(Upstream {
        status,
        headers,
        body,
    })
}

fn header_value(request: &Request, name: &'static str) -> Option<String> {
    request
        .headers()
        .iter()
        .find(|header| header.field.equiv(name))
        .map(|header| header.value.as_str().to_string())
}

fn secret_matches(provided: &str, expected: &[u8]) -> bool {
    provided.as_bytes().ct_eq(expected).into()
}

fn add_secure(value: &str, enabled: bool) -> String {
    if enabled && !value.to_ascii_lowercase().contains("secure") {
        format!("{value}; Secure")
    } else {
        value.to_string()
    }
}

fn route_path(url: &str) -> Option<&str> {
    let path = url.split('?').next().unwrap_or("/");
    matches!(path, "/" | "/index.html").then_some(path)
}

fn handle(request: Request, config: &Config) -> Result<(), String> {
    if *request.method() != Method::Get {
        let _ = request.respond(Response::empty(StatusCode(405)));
        return Ok(());
    }
    if route_path(request.url()).is_none() {
        let _ = request.respond(Response::empty(StatusCode(404)));
        return Ok(());
    }

    let provided = header_value(&request, "X-DSH-Token-Broker").unwrap_or_default();
    if !secret_matches(&provided, &config.secret) {
        let _ = request.respond(Response::empty(StatusCode(403)));
        return Ok(());
    }

    let cookie = header_value(&request, "Cookie");
    if let Some(cookie) = cookie.as_deref() {
        if cookie.contains("dsh-auth-") {
            if let Ok(upstream) = fetch(config, "/", Some(cookie)) {
                if upstream.status != 401 {
                    return relay(request, upstream, config);
                }
            }
        }
    }

    let token = match read_token(&config.token_file) {
        Ok(token) => token,
        Err(error) => {
            eprintln!("token unavailable: {error}");
            let _ = request.respond(Response::empty(StatusCode(503)));
            return Ok(());
        }
    };
    let response = fetch(config, &format!("/?token={token}"), None)
        .map_err(|error| format!("token exchange failed: {error}"))?;
    relay(request, response, config)
}

fn relay(request: Request, upstream: Upstream, config: &Config) -> Result<(), String> {
    let mut response = Response::from_data(upstream.body).with_status_code(StatusCode(upstream.status));

    for (name, value) in upstream.headers {
        let lower = name.to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "content-length" | "transfer-encoding" | "connection"
        ) {
            continue;
        }
        let value = if lower == "set-cookie" {
            add_secure(&value, config.add_secure)
        } else {
            value
        };
        if let Ok(header) = Header::from_bytes(name.as_bytes(), value.as_bytes()) {
            response.add_header(header);
        }
    }

    request
        .respond(response)
        .map_err(|error| format!("cannot send response: {error}"))
}

fn main() -> ExitCode {
    let config = match Config::from_env() {
        Ok(config) => config,
        Err(error) => {
            eprintln!("dsh-token-broker: {error}");
            return ExitCode::FAILURE;
        }
    };

    let server = match Server::http(config.bind) {
        Ok(server) => server,
        Err(error) => {
            eprintln!("dsh-token-broker: cannot bind {}: {error}", config.bind);
            return ExitCode::FAILURE;
        }
    };
    eprintln!(
        "dsh-token-broker: listening on {} (upstream {}, public host {})",
        config.bind, config.upstream, config.public_host
    );

    for request in server.incoming_requests() {
        if let Err(error) = handle(request, &config) {
            eprintln!("dsh-token-broker: {error}");
        }
    }
    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::{add_secure, route_path, secret_matches};

    #[test]
    fn secret_comparison_is_exact() {
        assert!(secret_matches("abc", b"abc"));
        assert!(!secret_matches("abc", b"abd"));
        assert!(!secret_matches("", b"abc"));
        assert!(!secret_matches("abc", b"abc "));
    }

    #[test]
    fn secure_is_added_once() {
        assert_eq!(add_secure("a=1; Path=/", true), "a=1; Path=/; Secure");
        assert_eq!(
            add_secure("a=1; Path=/; Secure", true),
            "a=1; Path=/; Secure"
        );
        assert_eq!(add_secure("a=1; Path=/", false), "a=1; Path=/");
    }

    #[test]
    fn only_index_paths_are_owned() {
        assert_eq!(route_path("/"), Some("/"));
        assert_eq!(route_path("/index.html"), Some("/index.html"));
        assert_eq!(route_path("/index.html?x=1"), Some("/index.html"));
        assert_eq!(route_path("/api/foo"), None);
    }
}
