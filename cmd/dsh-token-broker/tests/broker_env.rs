#![cfg(unix)]

use std::ffi::OsStr;
use std::fs;
use std::net::TcpListener;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::Command;

const KEY: &str = "DSH_BROKER_SECRET";

struct Scratch(PathBuf);

impl Scratch {
    fn new(label: &str) -> Self {
        let path = std::env::temp_dir().join(format!("dsh-env-{}-{label}", std::process::id()));
        fs::create_dir(&path).unwrap();
        Self(path)
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn broker() -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_dsh-token-broker"));
    cmd.env_clear();
    cmd
}

fn init(path: &Path) -> Command {
    let mut cmd = broker();
    cmd.arg("--init-env-file").arg(path);
    cmd
}

fn mode(path: &Path) -> u32 {
    fs::metadata(path).unwrap().permissions().mode() & 0o777
}

fn check_secret(secret: &OsStr) -> std::process::Output {
    broker()
        .arg("--check-secret")
        .env(KEY, secret)
        .output()
        .unwrap()
}

fn serve_with_secret(held: &TcpListener, secret: &OsStr) -> std::process::Output {
    broker()
        .env("DSH_PUBLIC_HOST", "test.invalid")
        .env(
            "DSH_BROKER_PORT",
            held.local_addr().unwrap().port().to_string(),
        )
        .env(KEY, secret)
        .output()
        .unwrap()
}

fn assert_secret_rejected(output: &std::process::Output, secret: &OsStr) {
    assert_eq!(output.status.code(), Some(1));
    assert!(output.stdout.is_empty());
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains(KEY));
    assert!(
        secret.is_empty()
            || !output
                .stderr
                .windows(secret.len())
                .any(|w| w == secret.as_bytes())
    );
}

#[test]
fn creates_private_template_and_rejects_its_value_before_binding() {
    let root = Scratch::new("create");
    let dir = root.0.join("custom path/dsh");
    let file = dir.join("broker.env");
    assert!(init(&file).env(KEY, "ignored").status().unwrap().success());
    assert_eq!(mode(&dir), 0o700);
    assert_eq!(mode(&file), 0o600);
    let template = fs::read_to_string(&file).unwrap();
    assert_eq!(template, include_str!("../broker.env.example"));
    let placeholder = template
        .lines()
        .find_map(|line| line.strip_prefix("DSH_BROKER_SECRET="))
        .unwrap();
    assert_eq!(placeholder, "replace-here");
    let padded = format!("  {placeholder}\t");
    for value in [
        None,
        Some(""),
        Some(" \t"),
        Some(placeholder),
        Some(&padded),
        Some("replace-with-openssl-rand-hex-32"),
    ] {
        let mut check = broker();
        if let Some(value) = value {
            check.env(KEY, value);
        }
        let output = check.arg("--check-secret").output().unwrap();
        assert_secret_rejected(&output, value.unwrap_or_default().as_ref());
    }

    // A regression must fail to bind, not leave the test running a server.
    let held = TcpListener::bind("127.0.0.1:0").unwrap();
    let output = serve_with_secret(&held, placeholder.as_ref());
    assert_secret_rejected(&output, placeholder.as_ref());
}

#[test]
fn rejects_padding_non_ascii_and_control_secrets_in_both_modes() {
    let held = TcpListener::bind("127.0.0.1:0").unwrap();
    for secret in [
        OsStr::new(" padded-test-value"),
        OsStr::new("padded-test-value "),
        OsStr::new("日本語"),
        OsStr::new("inner\ttab"),
        OsStr::new("carriage\rreturn"),
        OsStr::new("new\nline"),
        OsStr::new("line\r\nbreak"),
        OsStr::new("del\x7f"),
        OsStr::from_bytes(b"invalid\xff"),
    ] {
        for output in [check_secret(secret), serve_with_secret(&held, secret)] {
            assert_secret_rejected(&output, secret);
            assert!(String::from_utf8_lossy(&output.stderr).contains("printable ASCII"));
        }
    }
    for secret in ["non-hex.+/:=_~!@#$%^&*", "alpha beta"] {
        let output = check_secret(secret.as_ref());
        assert!(output.status.success());
        assert!(output.stdout.is_empty() && output.stderr.is_empty());
    }
}

#[test]
fn concurrent_initializers_publish_one_complete_template() {
    let root = Scratch::new("concurrent");
    let file = root.0.join("broker.env");
    let children: Vec<_> = (0..8).map(|_| init(&file).spawn().unwrap()).collect();
    for mut child in children {
        assert!(child.wait().unwrap().success());
    }
    assert_eq!(
        fs::read_to_string(file).unwrap(),
        include_str!("../broker.env.example")
    );
    assert_eq!(fs::read_dir(&root.0).unwrap().count(), 1);
}

#[test]
fn creates_template_at_the_filename_length_limit() {
    let root = Scratch::new("long-name");
    let file = root.0.join("e".repeat(255));
    assert!(init(&file).status().unwrap().success());
    assert_eq!(
        fs::read(file).unwrap(),
        include_bytes!("../broker.env.example")
    );
    assert_eq!(fs::read_dir(&root.0).unwrap().count(), 1);
}

#[test]
fn preserves_existing_files_and_symlinks() {
    let root = Scratch::new("existing");
    let file = root.0.join("broker.env");
    let link = root.0.join("link");
    let text = "# custom\nDSH_BROKER_SECRET=local-test-only\nOTHER=value\n";
    fs::write(&file, text).unwrap();
    fs::set_permissions(&root.0, fs::Permissions::from_mode(0o750)).unwrap();
    symlink(&file, &link).unwrap();
    for permissions in [0o600, 0o640, 0o644] {
        fs::set_permissions(&file, fs::Permissions::from_mode(permissions)).unwrap();
        for path in [&file, &link] {
            let output = init(path).output().unwrap();
            assert!(output.status.success());
            assert!(output.stdout.is_empty());
            if permissions == 0o600 {
                assert!(output.stderr.is_empty());
            } else {
                assert!(String::from_utf8_lossy(&output.stderr).contains("0600"));
            }
            assert_eq!(fs::read_to_string(path).unwrap(), text);
            assert_eq!(mode(path), permissions);
        }
    }
    assert_eq!(mode(&root.0), 0o750);
    assert!(link.is_symlink());
}

#[test]
fn never_writes_through_dangling_links_or_invalid_targets() {
    let root = Scratch::new("invalid");
    let file = root.0.join("broker.env");
    let link = root.0.join("link");
    symlink(&file, &link).unwrap();
    for path in [&link, &root.0] {
        assert!(!init(path).output().unwrap().status.success());
    }
    assert!(link.is_symlink());
    assert!(!file.exists());
    assert_eq!(fs::read_dir(&root.0).unwrap().count(), 1);
}
