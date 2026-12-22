use std::env;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
#[cfg(unix)]
use std::os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt};
use std::path::Path;

const TEMPLATE: &[u8] = include_bytes!("../broker.env.example");
const PLACEHOLDER: &str = "replace-here";
const LEGACY_PLACEHOLDER: &str = "replace-with-openssl-rand-hex-32";
const UNSET_SECRET_MESSAGE: &str =
    "set DSH_BROKER_SECRET to a strong random secret and use the same value in Traefik";
const MALFORMED_SECRET_MESSAGE: &str = "DSH_BROKER_SECRET must use printable ASCII without \
    leading or trailing spaces for the X-DSH-Token-Broker header";

pub fn secret() -> Result<String, String> {
    let value = match env::var("DSH_BROKER_SECRET") {
        Ok(value) => value,
        Err(env::VarError::NotPresent) => return Err(UNSET_SECRET_MESSAGE.into()),
        Err(env::VarError::NotUnicode(_)) => return Err(MALFORMED_SECRET_MESSAGE.into()),
    };
    let trimmed = value.trim();
    if matches!(trimmed, "" | PLACEHOLDER | LEGACY_PLACEHOLDER) {
        return Err(UNSET_SECRET_MESSAGE.into());
    }
    if value != trimmed || !value.bytes().all(|byte| matches!(byte, b' '..=b'~')) {
        return Err(MALFORMED_SECRET_MESSAGE.into());
    }
    Ok(value)
}

fn existing_file(path: &Path) -> bool {
    let Ok(metadata) = fs::metadata(path) else {
        return false;
    };
    if !metadata.is_file() {
        return false;
    }
    #[cfg(unix)]
    if metadata.mode() & 0o077 != 0 {
        eprintln!(
            "dsh-token-broker: warning: {} grants group or other permissions; use mode 0600",
            path.display()
        );
    }
    true
}

pub fn init(path: &Path) -> io::Result<()> {
    if existing_file(path) {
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

    // A previous process with the same PID may have left a temporary file.
    options.write(true).create_new(true);
    for attempt in 0..32 {
        let tmp = parent.join(format!(".dsh-broker-{}-{attempt}.tmp", std::process::id()));
        if tmp == path {
            continue;
        }
        let mut file = match options.open(&tmp) {
            Ok(file) => file,
            Err(err) if err.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(err) => return Err(err),
        };
        // A partial placeholder could look like a configured secret. Publish
        // only a complete template, and never replace a concurrent writer.
        let result = file
            .write_all(TEMPLATE)
            .and_then(|_| file.sync_all())
            .and_then(|_| fs::hard_link(&tmp, path));
        if let Err(err) = fs::remove_file(&tmp)
            && err.kind() != io::ErrorKind::NotFound
        {
            eprintln!(
                "dsh-token-broker: warning: cannot remove {}: {err}",
                tmp.display()
            );
        }
        return match result {
            Err(err) if err.kind() == io::ErrorKind::AlreadyExists && existing_file(path) => Ok(()),
            _ => result,
        };
    }
    Err(io::ErrorKind::AlreadyExists.into())
}
