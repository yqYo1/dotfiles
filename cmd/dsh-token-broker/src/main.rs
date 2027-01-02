//! Mint DSH's browser cookie behind Traefik without exposing the launch token.
//!
//! The broker is the only ingress for DSH Web. It proxies every request to the
//! loopback-bound DSH and owns the index token exchange: when the browser has
//! no DSH cookie, it exchanges the launch token for the cookie and relays the
//! 303 and `Set-Cookie` response. The token never reaches the browser.
//!
//! Safety properties:
//!
//! - requests are handled concurrently on a Tokio runtime, so one slow
//!   upstream call cannot block other browsers;
//! - the index exchange has a connect and a total timeout, and failures map
//!   to 502/504 instead of a dropped connection;
//! - any `Cookie` header is validated as-is; the broker does not depend on
//!   DSH's cookie name;
//! - `Secure` is added by inspecting the `Secure` attribute, not by searching
//!   the whole header value;
//! - the shared secret is compared through SHA-256 digests in constant time.

use std::collections::HashSet;
use std::env;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::Arc;
use std::time::Duration;

use axum::Router;
use axum::body::Body;
use axum::extract::{Request, State};
use axum::http::header::{self, HeaderMap, HeaderName, HeaderValue};
use axum::http::{Response, StatusCode};
use axum::middleware::{self, Next};
use axum::routing::get;
use axum_reverse_proxy::{HostBehaviour, ProxyPolicy, ReverseProxy};
use reqwest::Url;
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use tokio::net::TcpListener;

const DEFAULT_MAX_BODY: usize = 1024 * 1024;
const MAX_INDEX_BODY_BYTES: usize = 256 * 1024 * 1024;
const MAX_PROXY_BODY_BYTES: u64 = 256 * 1024 * 1024;
const CONNECT_TIMEOUT: Duration = Duration::from_secs(5);
const REQUEST_TIMEOUT: Duration = Duration::from_secs(10);
const SECRET_HEADER: &str = "x-dsh-token-broker";

mod broker_env;

struct Config {
    token_file: PathBuf,
    upstream: Url,
    public_host: HeaderValue,
    bind: SocketAddr,
    add_secure: bool,
    secret_digest: [u8; 32],
    max_body: usize,
}

impl Config {
    fn from_env() -> Result<Self, String> {
        let token_file = env::var("DSH_TOKEN_FILE").unwrap_or_else(|_| {
            let home = env::var("HOME").unwrap_or_else(|_| ".".to_string());
            format!("{home}/.dsh/web-token")
        });

        let upstream =
            env::var("DSH_UPSTREAM").unwrap_or_else(|_| "http://127.0.0.1:3080".to_string());
        let upstream =
            Url::parse(&upstream).map_err(|error| format!("DSH_UPSTREAM is not a URL: {error}"))?;
        if upstream.scheme() != "http" {
            return Err("DSH_UPSTREAM must be an http:// URL; the broker does not link TLS".into());
        }
        let upstream_host = upstream
            .host_str()
            .ok_or_else(|| "DSH_UPSTREAM must include a host".to_string())?;
        let upstream_ip: std::net::IpAddr = upstream_host
            .parse()
            .map_err(|_| "DSH_UPSTREAM must use a literal loopback IP address".to_string())?;
        if !upstream_ip.is_loopback() {
            return Err("DSH_UPSTREAM must point at a loopback address".into());
        }

        let public_host = env::var("DSH_PUBLIC_HOST")
            .map_err(|_| "DSH_PUBLIC_HOST is required (the browser authority)".to_string())?;
        if public_host.is_empty() {
            return Err("DSH_PUBLIC_HOST must not be empty".into());
        }
        if public_host.chars().any(char::is_whitespace) {
            return Err("DSH_PUBLIC_HOST must not contain whitespace".into());
        }
        let public_host = HeaderValue::from_str(&public_host)
            .map_err(|_| "DSH_PUBLIC_HOST is not a valid header value".to_string())?;

        let host = env::var("DSH_BROKER_HOST").unwrap_or_else(|_| "127.0.0.1".to_string());
        let host: std::net::IpAddr = host
            .parse()
            .map_err(|_| format!("DSH_BROKER_HOST is not an IP address: {host}"))?;
        let port: u16 = env::var("DSH_BROKER_PORT")
            .unwrap_or_else(|_| "3081".to_string())
            .parse()
            .map_err(|_| "DSH_BROKER_PORT must be a port number".to_string())?;
        if port == 0 {
            return Err("DSH_BROKER_PORT must not be 0".into());
        }

        let add_secure = match env::var("DSH_PUBLIC_HTTPS") {
            Ok(value) => parse_public_https(&value)?,
            Err(env::VarError::NotPresent) => true,
            Err(env::VarError::NotUnicode(_)) => {
                return Err("DSH_PUBLIC_HTTPS must be 1/0, true/false, yes/no or on/off".into());
            }
        };

        let secret = broker_env::secret()?;

        let max_body = match env::var("DSH_MAX_BODY_BYTES") {
            Ok(value) => value
                .parse::<usize>()
                .map_err(|_| "DSH_MAX_BODY_BYTES must be a positive integer".to_string())?,
            Err(_) => DEFAULT_MAX_BODY,
        };
        if max_body == 0 {
            return Err("DSH_MAX_BODY_BYTES must be positive".into());
        }
        if max_body > MAX_INDEX_BODY_BYTES {
            return Err("DSH_MAX_BODY_BYTES must not exceed 256 MiB".into());
        }

        Ok(Self {
            token_file: PathBuf::from(token_file),
            upstream,
            public_host,
            bind: SocketAddr::new(host, port),
            add_secure,
            secret_digest: digest(secret.as_bytes()),
            max_body,
        })
    }
}

struct App {
    config: Config,
    client: reqwest::Client,
}

/// Headers DSH's device-identity code reads on the index exchange and cookie
/// validation: `User-Agent` and the client hints parsed by
/// `dsh-device-hub`'s browser-request reader. Forward only these and nothing
/// else from the browser request.
const DEVICE_HEADERS: [HeaderName; 7] = [
    HeaderName::from_static("user-agent"),
    HeaderName::from_static("sec-ch-ua"),
    HeaderName::from_static("sec-ch-ua-mobile"),
    HeaderName::from_static("sec-ch-ua-platform"),
    HeaderName::from_static("sec-ch-ua-model"),
    HeaderName::from_static("sec-ch-ua-platform-version"),
    HeaderName::from_static("sec-ch-ua-full-version-list"),
];

/// Parse `DSH_PUBLIC_HTTPS`. Unset keeps the secure default; the
/// values Home Manager emits (`0`/`1`) and the existing aliases stay valid;
/// anything else is a startup error rather than silently treated as true.
fn parse_public_https(value: &str) -> Result<bool, String> {
    match value.to_ascii_lowercase().as_str() {
        "1" | "true" | "yes" | "on" => Ok(true),
        "0" | "false" | "no" | "off" => Ok(false),
        _ => Err("DSH_PUBLIC_HTTPS must be 1/0, true/false, yes/no or on/off".into()),
    }
}

/// Drop every query part whose percent-decoded key is exactly `token`,
/// preserving the raw encoding, order and duplicates of all other fields.
/// Decoding the key (via the `percent-encoding` crate, already transitive)
/// is required because e.g. `tok%65n=…` decodes to `token` and must not
/// survive to the exchange.
fn strip_token_query(query: &str) -> String {
    query
        .split('&')
        .filter(|part| {
            let key = part.split('=').next().unwrap_or_default();
            percent_encoding::percent_decode_str(key).decode_utf8_lossy() != "token"
        })
        .filter(|part| !part.is_empty())
        .collect::<Vec<_>>()
        .join("&")
}

struct Upstream {
    status: StatusCode,
    headers: Vec<(HeaderName, HeaderValue)>,
    body: Vec<u8>,
}

enum FetchError {
    Timeout,
    Upstream(String),
    TooLarge,
}

impl FetchError {
    fn response(&self) -> Response<Body> {
        match self {
            FetchError::Timeout => {
                eprintln!("dsh-token-broker: upstream timed out");
                text(StatusCode::GATEWAY_TIMEOUT, "upstream timed out")
            }
            FetchError::Upstream(message) => {
                eprintln!("dsh-token-broker: upstream failed: {message}");
                text(StatusCode::BAD_GATEWAY, "upstream unavailable")
            }
            FetchError::TooLarge => {
                eprintln!("dsh-token-broker: upstream body exceeds the limit");
                text(StatusCode::BAD_GATEWAY, "upstream response too large")
            }
        }
    }
}

impl App {
    async fn fetch(
        &self,
        path: &str,
        cookie: Option<&str>,
        device_headers: &HeaderMap,
    ) -> Result<Upstream, FetchError> {
        let url = format!(
            "{}{}",
            self.config.upstream.as_str().trim_end_matches('/'),
            path
        );
        let mut request = self
            .client
            .get(url)
            .header(header::HOST, self.config.public_host.clone());
        if let Some(cookie) = cookie {
            request = request.header(header::COOKIE, cookie);
        }
        for name in DEVICE_HEADERS {
            if let Some(value) = device_headers.get(&name) {
                request = request.header(name, value.clone());
            }
        }

        let mut response = request.send().await.map_err(|error| {
            if error.is_timeout() {
                FetchError::Timeout
            } else {
                FetchError::Upstream(error.to_string())
            }
        })?;

        let status = response.status();
        let headers = response
            .headers()
            .iter()
            .map(|(name, value)| (name.clone(), value.clone()))
            .collect();

        let mut body = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(|error| {
            if error.is_timeout() {
                FetchError::Timeout
            } else {
                FetchError::Upstream(error.to_string())
            }
        })? {
            if body.len() + chunk.len() > self.config.max_body {
                return Err(FetchError::TooLarge);
            }
            body.extend_from_slice(&chunk);
        }

        Ok(Upstream {
            status,
            headers,
            body,
        })
    }
}

fn http_client() -> Result<reqwest::Client, reqwest::Error> {
    reqwest::Client::builder()
        .connect_timeout(CONNECT_TIMEOUT)
        .timeout(REQUEST_TIMEOUT)
        .redirect(reqwest::redirect::Policy::none())
        .build()
}

fn digest(value: &[u8]) -> [u8; 32] {
    Sha256::digest(value).into()
}

fn secret_matches(headers: &HeaderMap, expected: &[u8; 32]) -> bool {
    let Some(provided) = headers.get(SECRET_HEADER) else {
        return false;
    };
    let Ok(provided) = provided.to_str() else {
        return false;
    };
    let provided = digest(provided.as_bytes());
    provided.as_slice().ct_eq(expected.as_slice()).into()
}

fn valid_token(token: &str) -> bool {
    !token.is_empty()
        && token
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~'))
}

fn has_secure_attribute(value: &str) -> bool {
    value
        .split(';')
        .any(|part| part.trim().eq_ignore_ascii_case("secure"))
}

fn with_secure(value: HeaderValue, enabled: bool) -> HeaderValue {
    if !enabled {
        return value;
    }
    let Ok(text) = value.to_str() else {
        eprintln!("dsh-token-broker: cannot inspect a Set-Cookie header");
        return value;
    };
    if has_secure_attribute(text) {
        return value;
    }
    HeaderValue::from_str(&format!("{text}; Secure")).unwrap_or_else(|_| {
        eprintln!("dsh-token-broker: cannot append Secure to a Set-Cookie header");
        value
    })
}

/// Relax `SameSite=Strict` to `SameSite=Lax` on a relayed `Set-Cookie`.
///
/// DSH mints its browser cookie with `SameSite=Strict` and answers the index
/// token exchange with a 303 to `./`. A browser that followed a cross-site
/// top-level link keeps that navigation cross-site across the redirect and
/// withholds the Strict cookie, so the broker would exchange the token on
/// every hop. `Lax` is sent on a safe top-level navigation while remaining
/// absent from cross-site POST, fetch, iframe, and WebSocket requests.
fn with_lax_samesite(value: HeaderValue) -> HeaderValue {
    let Ok(text) = value.to_str() else {
        eprintln!("dsh-token-broker: cannot inspect a Set-Cookie header");
        return value;
    };
    let mut changed = false;
    let parts = text
        .split(';')
        .enumerate()
        .map(|(index, part)| {
            if index == 0 {
                return part.to_string();
            }
            let Some((name, attribute)) = part.split_once('=') else {
                return part.to_string();
            };
            if name.trim().eq_ignore_ascii_case("samesite")
                && attribute.trim().trim_matches('"').eq_ignore_ascii_case("strict")
            {
                changed = true;
                " SameSite=Lax".to_string()
            } else {
                part.to_string()
            }
        })
        .collect::<Vec<_>>();
    if !changed {
        return value;
    }
    HeaderValue::from_str(&parts.join(";")).unwrap_or_else(|_| {
        eprintln!("dsh-token-broker: cannot rewrite SameSite on a Set-Cookie header");
        value
    })
}

fn secure_cookies(headers: &mut HeaderMap, enabled: bool) {
    if !enabled || !headers.contains_key(header::SET_COOKIE) {
        return;
    }
    let values: Vec<HeaderValue> = headers
        .get_all(header::SET_COOKIE)
        .iter()
        .cloned()
        .collect();
    headers.remove(header::SET_COOKIE);
    for value in values {
        headers.append(header::SET_COOKIE, with_secure(value, true));
    }
}

fn is_hop_by_hop(name: &HeaderName) -> bool {
    matches!(
        name.as_str(),
        "connection"
            | "proxy-connection"
            | "keep-alive"
            | "proxy-authenticate"
            | "proxy-authorization"
            | "te"
            | "trailer"
            | "transfer-encoding"
            | "upgrade"
            | "content-length"
    )
}

fn text(status: StatusCode, message: &'static str) -> Response<Body> {
    Response::builder()
        .status(status)
        .header(header::CONTENT_TYPE, "text/plain; charset=utf-8")
        .body(Body::from(message))
        .expect("static response is valid")
}

fn relay(upstream: Upstream, add_secure: bool) -> Response<Body> {
    let mut named_by_connection = HashSet::new();
    for (name, value) in &upstream.headers {
        if name != header::CONNECTION {
            continue;
        }
        let Ok(value) = value.to_str() else { continue };
        for token in value.split(',') {
            if let Ok(name) = HeaderName::from_bytes(token.trim().as_bytes()) {
                named_by_connection.insert(name);
            }
        }
    }

    let mut builder = Response::builder().status(upstream.status);
    for (name, value) in upstream.headers {
        if is_hop_by_hop(&name) || named_by_connection.contains(&name) {
            continue;
        }
        let value = if name == header::SET_COOKIE {
            with_secure(with_lax_samesite(value), add_secure)
        } else {
            value
        };
        builder = builder.header(name, value);
    }
    builder
        .body(Body::from(upstream.body))
        .unwrap_or_else(|error| {
            eprintln!("dsh-token-broker: cannot build response: {error}");
            text(
                StatusCode::INTERNAL_SERVER_ERROR,
                "invalid upstream response",
            )
        })
}

async fn index(State(app): State<Arc<App>>, request: Request<Body>) -> Response<Body> {
    let uri = request.uri().clone();
    let query = strip_token_query(uri.query().unwrap_or_default());
    let validation_path = if query.is_empty() {
        "/".to_string()
    } else {
        format!("/?{query}")
    };

    let cookie = request
        .headers()
        .get(header::COOKIE)
        .and_then(|value| value.to_str().ok())
        .map(str::to_owned);

    // Any cookie is validated as-is. Depending on a cookie name would turn a
    // rename upstream into an endless 303 loop.
    if let Some(cookie) = cookie.as_deref() {
        match app
            .fetch(&validation_path, Some(cookie), request.headers())
            .await
        {
            Ok(upstream) if upstream.status != StatusCode::UNAUTHORIZED => {
                return relay(upstream, app.config.add_secure);
            }
            Ok(_) => {}
            Err(error) => return error.response(),
        }
    }

    let token = match tokio::fs::read_to_string(&app.config.token_file).await {
        Ok(token) => token.trim().to_string(),
        Err(error) => {
            eprintln!(
                "dsh-token-broker: cannot read {}: {error}",
                app.config.token_file.display()
            );
            return text(StatusCode::SERVICE_UNAVAILABLE, "token unavailable");
        }
    };
    if !valid_token(&token) {
        eprintln!(
            "dsh-token-broker: {} contains an invalid token",
            app.config.token_file.display()
        );
        return text(StatusCode::SERVICE_UNAVAILABLE, "token unavailable");
    }

    let exchange_path = if query.is_empty() {
        format!("/?token={token}")
    } else {
        format!("/?{query}&token={token}")
    };
    match app.fetch(&exchange_path, None, request.headers()).await {
        Ok(upstream) => relay(upstream, app.config.add_secure),
        Err(error) => error.response(),
    }
}

async fn require_secret(
    State(app): State<Arc<App>>,
    request: Request,
    next: Next,
) -> Response<Body> {
    if !secret_matches(request.headers(), &app.config.secret_digest) {
        return text(StatusCode::FORBIDDEN, "forbidden");
    }
    let mut request = request;
    request.headers_mut().remove(SECRET_HEADER);
    let mut response = next.run(request).await;
    secure_cookies(response.headers_mut(), app.config.add_secure);
    response
}

fn router(app: Arc<App>) -> Router {
    let upstream = app.config.upstream.to_string();
    let public_scheme = if app.config.add_secure {
        "https"
    } else {
        "http"
    };
    let policy = ProxyPolicy::new()
        .with_host_behaviour(HostBehaviour::Preserve)
        .with_public_scheme(public_scheme)
        .with_upstream_timeout(Duration::from_secs(30))
        .with_max_request_body_bytes(MAX_PROXY_BODY_BYTES);
    let proxy = ReverseProxy::new("/", &upstream).with_policy(policy);
    Router::new()
        // DSH accepts the launch token only on GET /; other methods must
        // reach DSH unchanged through the proxy.
        .route("/", get(index).fallback_service(proxy.clone()))
        .route("/index.html", get(index).fallback_service(proxy.clone()))
        .fallback_service(proxy)
        .layer(middleware::from_fn_with_state(app.clone(), require_secret))
        .with_state(app)
}

async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };

    #[cfg(unix)]
    let terminate = async {
        match tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()) {
            Ok(mut signal) => {
                signal.recv().await;
            }
            Err(error) => {
                eprintln!("dsh-token-broker: cannot install the SIGTERM handler: {error}");
                std::future::pending::<()>().await;
            }
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }
}

fn main() -> ExitCode {
    let args = env::args_os().skip(1).collect::<Vec<_>>();
    let result = match args.as_slice() {
        [] => return serve(),
        [flag] if flag == "--check-secret" => broker_env::secret().map(drop),
        [flag, path] if flag == "--init-env-file" => {
            let path = std::path::Path::new(path);
            broker_env::init(path)
                .map_err(|err| format!("cannot prepare {}: {err}", path.display()))
        }
        _ => Err("usage: dsh-token-broker [--check-secret | --init-env-file <path>]".into()),
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("dsh-token-broker: {error}");
            ExitCode::FAILURE
        }
    }
}

#[tokio::main]
async fn serve() -> ExitCode {
    let config = match Config::from_env() {
        Ok(config) => config,
        Err(error) => {
            eprintln!("dsh-token-broker: {error}");
            return ExitCode::FAILURE;
        }
    };

    let client = match http_client() {
        Ok(client) => client,
        Err(error) => {
            eprintln!("dsh-token-broker: cannot build the HTTP client: {error}");
            return ExitCode::FAILURE;
        }
    };

    let bind = config.bind;
    let upstream = config.upstream.clone();
    let public_host = config.public_host.to_str().unwrap_or_default().to_string();
    let app = Arc::new(App { config, client });

    let listener = match TcpListener::bind(bind).await {
        Ok(listener) => listener,
        Err(error) => {
            eprintln!("dsh-token-broker: cannot bind {bind}: {error}");
            return ExitCode::FAILURE;
        }
    };
    eprintln!(
        "dsh-token-broker: listening on {bind} (upstream {upstream}, public host {public_host})"
    );

    if let Err(error) = axum::serve(listener, router(app))
        .with_graceful_shutdown(shutdown_signal())
        .await
    {
        eprintln!("dsh-token-broker: server error: {error}");
        return ExitCode::FAILURE;
    }

    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::routing::any;
    use std::sync::atomic::{AtomicUsize, Ordering};

    #[test]
    fn secure_attribute_is_detected_by_attribute() {
        assert!(has_secure_attribute("a=1; Path=/; Secure"));
        assert!(has_secure_attribute("a=1; secure"));
        assert!(!has_secure_attribute("a=securevalue; Path=/"));
        assert!(!has_secure_attribute("a=1; Path=/secure"));
    }

    #[test]
    fn secure_is_appended_once() {
        let value = HeaderValue::from_static("a=1; Path=/");
        assert_eq!(
            with_secure(value, true).to_str().unwrap(),
            "a=1; Path=/; Secure"
        );

        let value = HeaderValue::from_static("a=securevalue; Path=/");
        assert_eq!(
            with_secure(value, true).to_str().unwrap(),
            "a=securevalue; Path=/; Secure"
        );

        let value = HeaderValue::from_static("a=1; Secure");
        assert_eq!(with_secure(value, true).to_str().unwrap(), "a=1; Secure");

        let value = HeaderValue::from_static("a=1");
        assert_eq!(with_secure(value, false).to_str().unwrap(), "a=1");
    }

    #[test]
    fn strict_samesite_is_relaxed_by_attribute() {
        let value = HeaderValue::from_static("a=1; Path=/; HttpOnly; SameSite=Strict; Secure");
        assert_eq!(
            with_lax_samesite(value).to_str().unwrap(),
            "a=1; Path=/; HttpOnly; SameSite=Lax; Secure"
        );

        let value = HeaderValue::from_static("a=1; Path=/; samesite=strict");
        assert_eq!(
            with_lax_samesite(value).to_str().unwrap(),
            "a=1; Path=/; SameSite=Lax"
        );

        let value = HeaderValue::from_static("a=1; Path=/; SameSite=\"Strict\"");
        assert_eq!(
            with_lax_samesite(value).to_str().unwrap(),
            "a=1; Path=/; SameSite=Lax"
        );

        let value = HeaderValue::from_static("a=SameSite=Strict; Path=/");
        assert_eq!(
            with_lax_samesite(value).to_str().unwrap(),
            "a=SameSite=Strict; Path=/"
        );

        let value = HeaderValue::from_static("a=1; Path=/; SameSite=None");
        assert_eq!(
            with_lax_samesite(value).to_str().unwrap(),
            "a=1; Path=/; SameSite=None"
        );

        let value = HeaderValue::from_static("a=1; Path=/");
        assert_eq!(
            with_lax_samesite(value).to_str().unwrap(),
            "a=1; Path=/"
        );
    }

    #[test]
    fn secret_comparison_is_exact() {
        let expected = digest(b"abc");
        let mut headers = HeaderMap::new();
        headers.insert(SECRET_HEADER, HeaderValue::from_static("abc"));
        assert!(secret_matches(&headers, &expected));

        headers.insert(SECRET_HEADER, HeaderValue::from_static("abd"));
        assert!(!secret_matches(&headers, &expected));

        headers.insert(SECRET_HEADER, HeaderValue::from_static("abcd"));
        assert!(!secret_matches(&headers, &expected));

        assert!(!secret_matches(&HeaderMap::new(), &expected));
    }

    #[test]
    fn hop_by_hop_headers_are_filtered() {
        assert!(is_hop_by_hop(&HeaderName::from_static("connection")));
        assert!(is_hop_by_hop(&HeaderName::from_static("proxy-connection")));
        assert!(is_hop_by_hop(&HeaderName::from_static("content-length")));
        assert!(!is_hop_by_hop(&HeaderName::from_static("set-cookie")));
    }

    fn config(upstream: SocketAddr, token_file: PathBuf, max_body: usize) -> Config {
        Config {
            token_file,
            upstream: Url::parse(&format!("http://{upstream}")).unwrap(),
            public_host: HeaderValue::from_static("dsh.example.com"),
            bind: "127.0.0.1:0".parse().unwrap(),
            add_secure: true,
            secret_digest: digest(b"secret"),
            max_body,
        }
    }

    /// Shared setup: spawn a fake upstream in `mode` behind the broker with
    /// a token file. Returns the broker address and the exchange counter.
    async fn serve_broker(mode: &'static str, max_body: usize) -> (SocketAddr, Arc<AtomicUsize>) {
        let exchanges = Arc::new(AtomicUsize::new(0));
        let upstream = upstream(mode, exchanges.clone()).await;
        let app = Arc::new(App {
            config: config(upstream, token_file(), max_body),
            client: http_client().unwrap(),
        });
        let addr = serve(app).await;
        (addr, exchanges)
    }

    async fn serve(app: Arc<App>) -> SocketAddr {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            axum::serve(listener, router(app)).await.unwrap();
        });
        addr
    }

    fn header_or_missing(request: &Request<Body>, name: &str) -> String {
        request
            .headers()
            .get(name)
            .and_then(|value| value.to_str().ok())
            .unwrap_or("missing")
            .to_string()
    }

    fn with_device_headers(
        builder: axum::http::response::Builder,
        request: &Request<Body>,
    ) -> axum::http::response::Builder {
        builder
            .header("x-echo-user-agent", header_or_missing(request, "user-agent"))
            .header("x-echo-ua", header_or_missing(request, "sec-ch-ua"))
            .header(
                "x-echo-mobile",
                header_or_missing(request, "sec-ch-ua-mobile"),
            )
            .header(
                "x-echo-platform",
                header_or_missing(request, "sec-ch-ua-platform"),
            )
            .header("x-echo-model", header_or_missing(request, "sec-ch-ua-model"))
            .header(
                "x-echo-platform-version",
                header_or_missing(request, "sec-ch-ua-platform-version"),
            )
            .header(
                "x-echo-full-version-list",
                header_or_missing(request, "sec-ch-ua-full-version-list"),
            )
    }

    async fn upstream(mode: &'static str, exchanges: Arc<AtomicUsize>) -> SocketAddr {
        let app = Router::new()
            .route("/asset", get(|| async { "asset" }))
            .route(
                "/secret",
                get(|request: Request<Body>| async move {
                    if request.headers().contains_key(SECRET_HEADER) {
                        "present"
                    } else {
                        "absent"
                    }
                }),
            )
            .route(
                "/connect",
                get(|| async {
                    Response::builder()
                        .status(StatusCode::SEE_OTHER)
                        .header(header::SET_COOKIE, "dsh-auth-x=1; Path=/; HttpOnly")
                        .body(Body::from(""))
                        .unwrap()
                }),
            )
            .route(
                "/host",
                get(|request: Request<Body>| async move {
                    request
                        .headers()
                        .get(header::HOST)
                        .and_then(|value| value.to_str().ok())
                        .unwrap_or("missing")
                        .to_string()
                }),
            )
            .route(
                "/",
                any(move |request: Request<Body>| {
                    let exchanges = exchanges.clone();
                    async move {
                        if request.method() != axum::http::Method::GET
                            && request.method() != axum::http::Method::HEAD
                        {
                            return Response::builder()
                                .status(StatusCode::OK)
                                .header("x-method", request.method().as_str())
                                .body(Body::from("method"))
                                .unwrap();
                        }
                        let has_cookie = request.headers().contains_key(header::COOKIE);
                        let query = request.uri().query().unwrap_or_default();
                        let has_token = query.split('&').any(|part| part.starts_with("token="));
                        if has_token {
                            exchanges.fetch_add(1, Ordering::SeqCst);
                            return with_device_headers(
                                Response::builder()
                                    .status(StatusCode::SEE_OTHER)
                                    .header(header::LOCATION, "/")
                                    .header(
                                        header::SET_COOKIE,
                                        "dsh-auth-x=securevalue; Path=/; HttpOnly; SameSite=Strict",
                                    ),
                                &request,
                            )
                                .header("x-query", query)
                                .body(Body::from(""))
                                .unwrap();
                        }
                        if mode == "oversized" {
                            return Response::builder()
                                .status(StatusCode::OK)
                                .body(Body::from("x".repeat(4096)))
                                .unwrap();
                        }
                        if has_cookie && mode != "reject-cookie" {
                            return with_device_headers(
                                Response::builder().status(StatusCode::OK),
                                &request,
                            )
                                .body(Body::from("index"))
                                .unwrap();
                        }
                        Response::builder()
                            .status(StatusCode::UNAUTHORIZED)
                            .body(Body::from(""))
                            .unwrap()
                    }
                }),
            );
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            axum::serve(listener, app).await.unwrap();
        });
        addr
    }

    fn token_file() -> PathBuf {
        let path = std::env::temp_dir().join(format!(
            "dsh-token-broker-test-{}-{:?}",
            std::process::id(),
            std::thread::current().id()
        ));
        std::fs::write(&path, "tok123\n").unwrap();
        path
    }

    async fn request(
        addr: SocketAddr,
        method: reqwest::Method,
        cookie: Option<&str>,
        secret: &str,
    ) -> reqwest::Response {
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap();
        let mut request = client
            .request(method, format!("http://{addr}/"))
            .header(SECRET_HEADER, secret);
        if let Some(cookie) = cookie {
            request = request.header(header::COOKIE, cookie);
        }
        request.send().await.unwrap()
    }

    #[tokio::test]
    async fn adds_secure_without_matching_the_value() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = request(addr, reqwest::Method::GET, None, "secret").await;
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        let cookie = response
            .headers()
            .get(header::SET_COOKIE)
            .unwrap()
            .to_str()
            .unwrap();
        assert!(cookie.ends_with("; Secure"), "cookie: {cookie}");
    }

    #[tokio::test]
    async fn relaxes_strict_samesite_on_index_exchange() {
        let (addr, exchanges) = serve_broker("ok", 1024).await;

        let response = request(addr, reqwest::Method::GET, None, "secret").await;
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        let cookie = response
            .headers()
            .get(header::SET_COOKIE)
            .unwrap()
            .to_str()
            .unwrap();
        assert!(cookie.contains("SameSite=Lax"), "cookie: {cookie}");
        assert!(!cookie.contains("SameSite=Strict"), "cookie: {cookie}");
        assert!(cookie.ends_with("; Secure"), "cookie: {cookie}");
        assert_eq!(exchanges.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn relays_a_valid_cookie_without_exchanging_the_token() {
        let (addr, exchanges) = serve_broker("ok", 1024).await;

        let response = request(addr, reqwest::Method::GET, Some("dsh-auth-ok=1"), "secret").await;
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.text().await.unwrap(), "index");
        assert_eq!(exchanges.load(Ordering::SeqCst), 0);
    }

    #[tokio::test]
    async fn exchanges_the_token_when_the_cookie_is_rejected() {
        let (addr, exchanges) = serve_broker("reject-cookie", 1024).await;

        let response = request(addr, reqwest::Method::GET, Some("dsh-auth-old=1"), "secret").await;
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        assert_eq!(exchanges.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn reports_upstream_failures_as_bad_gateway() {
        let upstream = {
            let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
            listener.local_addr().unwrap()
        };
        let app = Arc::new(App {
            config: config(upstream, token_file(), 1024),
            client: http_client().unwrap(),
        });
        let addr = serve(app).await;

        let response = request(addr, reqwest::Method::GET, None, "secret").await;
        assert_eq!(response.status(), StatusCode::BAD_GATEWAY);
    }

    #[tokio::test]
    async fn rejects_an_oversized_body() {
        let (addr, _exchanges) = serve_broker("oversized", 128).await;

        let response = request(addr, reqwest::Method::GET, Some("dsh-auth-ok=1"), "secret").await;
        assert_eq!(response.status(), StatusCode::BAD_GATEWAY);
    }

    #[tokio::test]
    async fn answers_head_without_a_body() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = request(addr, reqwest::Method::HEAD, Some("dsh-auth-ok=1"), "secret").await;
        assert_eq!(response.status(), StatusCode::OK);
        assert!(response.bytes().await.unwrap().is_empty());
    }

    #[tokio::test]
    async fn rejects_a_wrong_secret() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = request(addr, reqwest::Method::GET, None, "wrong").await;
        assert_eq!(response.status(), StatusCode::FORBIDDEN);
    }

    #[tokio::test]
    async fn proxies_non_index_requests_to_the_upstream() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::new()
            .get(format!("http://{addr}/asset"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.text().await.unwrap(), "asset");
    }

    #[tokio::test]
    async fn rejects_non_index_requests_without_the_secret() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::new()
            .get(format!("http://{addr}/asset"))
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::FORBIDDEN);
    }

    #[tokio::test]
    async fn preserves_the_client_host_for_the_upstream() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::new()
            .get(format!("http://{addr}/host"))
            .header(SECRET_HEADER, "secret")
            .header(header::HOST, "dsh.yqyoi.dev")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.text().await.unwrap(), "dsh.yqyoi.dev");
    }

    #[tokio::test]
    async fn adds_secure_to_proxied_cookies() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::new()
            .get(format!("http://{addr}/connect"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        let cookie = response
            .headers()
            .get(header::SET_COOKIE)
            .unwrap()
            .to_str()
            .unwrap();
        assert!(cookie.ends_with("; Secure"), "cookie: {cookie}");
    }

    #[tokio::test]
    async fn does_not_forward_the_broker_secret_to_dsh() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::new()
            .get(format!("http://{addr}/secret"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.text().await.unwrap(), "absent");
    }

    #[tokio::test]
    async fn proxies_non_get_index_requests_to_the_upstream() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::new()
            .post(format!("http://{addr}/"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.headers().get("x-method").unwrap(), "POST");
    }

    #[tokio::test]
    async fn strips_bare_and_valued_token_parameters() {
        let (addr, _exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap()
            .get(format!("http://{addr}/?token&app=x&token=bad"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        let query = response.headers().get("x-query").unwrap().to_str().unwrap();
        assert!(query.contains("app=x"));
        assert!(!query.contains("token=bad"));
        assert!(!query.split('&').any(|part| part == "token"));
    }

    #[tokio::test]
    async fn preserves_the_index_query_string() {
        let (addr, exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap()
            .get(format!("http://{addr}/?app=x"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        let query = response.headers().get("x-query").unwrap().to_str().unwrap();
        assert!(query.contains("app=x"), "query: {query}");
        assert_eq!(exchanges.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn proxies_websocket_upgrades() {
        use futures_util::{SinkExt, StreamExt};
        use tokio_tungstenite::tungstenite::Message;
        use tokio_tungstenite::tungstenite::client::IntoClientRequest;

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let upstream_addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            let (stream, _) = listener.accept().await.unwrap();
            let mut socket = tokio_tungstenite::accept_async(stream).await.unwrap();
            while let Some(Ok(message)) = socket.next().await {
                if message.is_text() {
                    socket.send(message).await.unwrap();
                }
            }
        });

        let app = Arc::new(App {
            config: config(upstream_addr, token_file(), 1024),
            client: http_client().unwrap(),
        });
        let addr = serve(app).await;

        let mut request = format!("ws://{addr}/ws").into_client_request().unwrap();
        request
            .headers_mut()
            .insert(SECRET_HEADER, HeaderValue::from_static("secret"));
        let (mut socket, response) = tokio_tungstenite::connect_async(request).await.unwrap();
        assert_eq!(response.status().as_u16(), 101);
        socket.send(Message::Text("hello".into())).await.unwrap();
        let reply = socket.next().await.unwrap().unwrap();
        assert_eq!(reply.to_text().unwrap(), "hello");
    }

    #[test]
    fn public_https_rejects_unrecognized_values() {
        for value in ["1", "true", "TRUE", "yes", "on"] {
            assert_eq!(parse_public_https(value), Ok(true), "{value:?}");
        }
        for value in ["0", "false", "FALSE", "no", "off"] {
            assert_eq!(parse_public_https(value), Ok(false), "{value:?}");
        }
        for value in ["", "2", "tru", "enabled", " 1", "1 ", "y"] {
            let error = parse_public_https(value).unwrap_err();
            assert!(error.contains("DSH_PUBLIC_HTTPS"), "{error}");
        }
    }

    #[test]
    fn strip_token_query_decodes_keys_and_preserves_the_rest() {
        assert_eq!(strip_token_query("tok%65n=bad&app=x"), "app=x");
        assert_eq!(strip_token_query("%74oken=bad"), "");
        assert_eq!(strip_token_query("token&token=&a=1&token=x"), "a=1");
        // Raw encoding, order and duplicates of unrelated fields survive.
        assert_eq!(
            strip_token_query("b=%2F&a=1&a=2&c&d=%26"),
            "b=%2F&a=1&a=2&c&d=%26"
        );
        // Only exact decoded key `token` is dropped.
        assert_eq!(strip_token_query("tokens=1&Token=2"), "tokens=1&Token=2");
        assert_eq!(strip_token_query(""), "");
        assert_eq!(strip_token_query("tok%zz=1"), "tok%zz=1");
    }

    #[tokio::test]
    async fn forwards_device_headers_on_exchange_and_validation() {
        let (addr, exchanges) = serve_broker("ok", 1024).await;
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap();

        // Exchange (no cookie) and validation (valid cookie) share this assert.
        for (cookie, status) in [
            (None, StatusCode::SEE_OTHER),
            (Some("dsh-auth-ok=1"), StatusCode::OK),
        ] {
            let mut request = client
                .get(format!("http://{addr}/"))
                .header(SECRET_HEADER, "secret");
            if let Some(cookie) = cookie {
                request = request.header(header::COOKIE, cookie);
            }
            let response = request
                .header(header::USER_AGENT, "BrokerTest/1.0 Mobile")
                .header("sec-ch-ua-mobile", "?1")
                .header("sec-ch-ua-platform", "\"Android\"")
                .header(
                    "sec-ch-ua",
                    "\"Not-A.Brand\";v=\"99\", \"Chromium\";v=\"123\"",
                )
                .header("sec-ch-ua-model", "\"Pixel 9a\"")
                .header("sec-ch-ua-platform-version", "\"15.0.0\"")
                .header(
                    "sec-ch-ua-full-version-list",
                    "\"Not-A.Brand\";v=\"99.0.0.0\", \"Chromium\";v=\"123.0.0.0\"",
                )
                .send()
                .await
                .unwrap();
            assert_eq!(response.status(), status);
            assert_eq!(
                response.headers().get("x-echo-user-agent").unwrap(),
                "BrokerTest/1.0 Mobile"
            );
            assert_eq!(response.headers().get("x-echo-mobile").unwrap(), "?1");
            assert_eq!(
                response.headers().get("x-echo-platform").unwrap(),
                "\"Android\""
            );
            assert_eq!(
                response.headers().get("x-echo-ua").unwrap(),
                "\"Not-A.Brand\";v=\"99\", \"Chromium\";v=\"123\""
            );
            assert_eq!(
                response.headers().get("x-echo-model").unwrap(),
                "\"Pixel 9a\""
            );
            assert_eq!(
                response.headers().get("x-echo-platform-version").unwrap(),
                "\"15.0.0\""
            );
            assert_eq!(
                response.headers().get("x-echo-full-version-list").unwrap(),
                "\"Not-A.Brand\";v=\"99.0.0.0\", \"Chromium\";v=\"123.0.0.0\""
            );
        }
        assert_eq!(exchanges.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn encoded_token_key_does_not_reach_the_exchange() {
        let (addr, exchanges) = serve_broker("ok", 1024).await;

        let response = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .unwrap()
            .get(format!("http://{addr}/?tok%65n=bad&app=x&z=%2F"))
            .header(SECRET_HEADER, "secret")
            .send()
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::SEE_OTHER);
        let query = response.headers().get("x-query").unwrap().to_str().unwrap();
        assert_eq!(query, "app=x&z=%2F&token=tok123", "query: {query}");
        assert_eq!(exchanges.load(Ordering::SeqCst), 1);
    }
}
