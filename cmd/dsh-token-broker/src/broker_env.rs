use std::env;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
#[cfg(unix)]
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::Path;

const TEMPLATE: &[u8] = include_bytes!("../broker.env.example");
const PLACEHOLDER: &str = "replace-here";
const LEGACY_PLACEHOLDER: &str = "replace-with-openssl-rand-hex-32";

pub fn secret() -> Result<String, String> {
    let value = env::var("DSH_BROKER_SECRET").unwrap_or_default();
    if matches!(value.trim(), "" | PLACEHOLDER | LEGACY_PLACEHOLDER) {
        return Err(
            "set DSH_BROKER_SECRET to a strong random secret and use the same value in Traefik"
                .into(),
        );
    }
    Ok(value)
}

pub fn init(path: &Path) -> io::Result<()> {
    if path.is_file() {
        return Ok(());
    }
    let parent = path.parent().ok_or(io::ErrorKind::InvalidInput)?;
    let mut dirs = DirBuilder::new();
    let mut options = OpenOptions::new();
    #[cfg(unix)]
    {
        dirs.mode(0o700);
        options.mode(0o600);
    }
    dirs.recursive(true).create(parent)?;

    // Publish only a complete template: a partial placeholder could look like
    // a configured secret. Unlike rename, hard_link never replaces a file.
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(format!(".{}.tmp", std::process::id()));
    let mut file = options.write(true).create_new(true).open(&tmp)?;
    let result = file
        .write_all(TEMPLATE)
        .and_then(|_| file.sync_all())
        .and_then(|_| fs::hard_link(&tmp, path));
    let cleanup = fs::remove_file(&tmp);
    match result {
        Err(err) if err.kind() == io::ErrorKind::AlreadyExists && path.is_file() => cleanup,
        _ => result.and(cleanup),
    }
}
