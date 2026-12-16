use crate::service::core::{ensure_core_sha256_configured, release_managed_core_on_shutdown};
use crate::service::hub::serve_incoming;
use crate::service::logs::log_message;

use anyhow::{bail, Context, Result};
use std::ffi::{OsStr, OsString};
use std::fs;
use std::io::{Error, ErrorKind};
use std::os::unix::fs::{symlink, FileTypeExt, MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;
use tokio::net::{UnixListener, UnixStream};
use tokio::runtime::Runtime;
use tokio::signal::unix::{signal, SignalKind};

const UNIT_PATH: &str = env!("HELPER_UNIT_PATH");
const SOCKET_PATH: &str = env!("HELPER_SOCKET_PATH");
const INSTALL_DIR: &str = "/opt/LieNetwork";
const OWNER_UID_ENV: &str = "FLCLASH_HELPER_OWNER_UID";
const OWNER_GID_ENV: &str = "FLCLASH_HELPER_OWNER_GID";
const SOCKET_MODE: u32 = 0o660;
const ACCEPT_RETRY_DELAY: Duration = Duration::from_secs(1);
const LIENET_WRAPPER_PATH: &str = "/usr/local/bin/lienet";
const LIENET_CONFIG_DIR: &str = "/etc/lienet";
const LIENET_TARGET_FILE: &str = "/etc/lienet/appimage_path";
const LIENET_LEGACY_WRAPPER_PATH: &str = "/usr/local/bin/lievpn";
const LIENET_LEGACY_CONFIG_DIR: &str = "/etc/lievpn";
const LEGACY_SETUID_CORE_PATH: &str = "/opt/flclash/FlClashCore";
const LEGACY_SETUID_CORE_DIR: &str = "/opt/flclash";

const LIENET_WRAPPER_SCRIPT: &str = r#"#!/bin/bash
if [ "$1" = "--check" ]; then
    exit 0
fi

CONFIG_DIR="/etc/lienet"
TARGET_FILE="/etc/lienet/appimage_path"

if [ "$1" = "--set-target" ] && [ -n "$2" ]; then
    mkdir -p "$CONFIG_DIR"
    echo "$2" > "$TARGET_FILE"
    chmod 644 "$TARGET_FILE"
    exit 0
fi

APP_PATH=""
if [ -f "$TARGET_FILE" ]; then
    APP_PATH=$(cat "$TARGET_FILE")
fi

if [ -z "$APP_PATH" ] || [ ! -f "$APP_PATH" ]; then
    echo "LieNetwork executable not found at $APP_PATH" >&2
    exit 1
fi

# Ensure GUI runs in user session context so D-Bus and Wayland work properly
if [ "$(id -u)" -eq 0 ] && [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
    exec sudo -u "$SUDO_USER" "$APP_PATH" "$@"
fi

exec "$APP_PATH" "$@"
"#;

#[derive(Debug, PartialEq, Eq)]
enum ServiceCommand {
    Run,
    Install,
    Uninstall,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Owner {
    uid: u32,
    gid: u32,
}

pub fn main() -> Result<()> {
    match service_command(std::env::args_os().skip(1))? {
        ServiceCommand::Run => run_service(),
        ServiceCommand::Install => install_service(),
        ServiceCommand::Uninstall => uninstall_service(),
    }
}

fn service_command(args: impl IntoIterator<Item = OsString>) -> Result<ServiceCommand> {
    let mut args = args.into_iter();
    let command = match args.next().as_deref() {
        None => ServiceCommand::Run,
        Some(value) if value == OsStr::new("install") => ServiceCommand::Install,
        Some(value) if value == OsStr::new("uninstall") => ServiceCommand::Uninstall,
        Some(value) => bail!("unknown helper command: {}", value.to_string_lossy()),
    };
    if args.next().is_some() {
        bail!("helper accepts at most one command");
    }
    Ok(command)
}

pub(super) fn core_owner() -> Result<(u32, u32), Error> {
    let owner = owner_from_env().map_err(Error::other)?;
    Ok((owner.uid, owner.gid))
}

pub(super) fn ensure_owner_socket(address: &str) -> Result<(), Error> {
    let owner = owner_from_env().map_err(Error::other)?;
    let metadata = fs::symlink_metadata(address)?;
    if !metadata.file_type().is_socket() || metadata.uid() != owner.uid {
        return Err(Error::other(
            "Core address is not a socket owned by the Helper owner",
        ));
    }
    let directory = Path::new(address)
        .parent()
        .ok_or_else(|| Error::other("Core address has no directory"))?;
    let directory = fs::symlink_metadata(directory)?;
    if !is_private_directory(
        directory.is_dir(),
        directory.uid(),
        directory.mode(),
        owner.uid,
    ) {
        return Err(Error::other(
            "Core socket directory is not private to the Helper owner",
        ));
    }
    Ok(())
}

fn is_private_directory(is_directory: bool, uid: u32, mode: u32, owner: u32) -> bool {
    is_directory && uid == owner && mode & 0o077 == 0
}

fn owner_from_env() -> Result<Owner> {
    Ok(Owner {
        uid: read_id_env(OWNER_UID_ENV)?,
        gid: read_id_env(OWNER_GID_ENV)?,
    })
}

fn read_id_env(name: &str) -> Result<u32> {
    let value = std::env::var(name).with_context(|| format!("{name} is not set"))?;
    parse_owner_id(&value).with_context(|| format!("{name} is not a usable ID"))
}

/// Root owns the Core already; an owner of 0 would mean the service is running
/// for nobody and would hand the Core the credentials it is trying to avoid.
fn parse_owner_id(value: &str) -> Result<u32> {
    let id: u32 = value.trim().parse().context("expected an unsigned ID")?;
    if id == 0 {
        bail!("expected a non-root ID");
    }
    Ok(id)
}

/// pkexec and sudo both name the user who asked for the elevation; without one
/// there is nobody to grant the socket to, so installation has no owner.
fn invoking_owner() -> Result<Owner> {
    let uid = ["PKEXEC_UID", "SUDO_UID"]
        .into_iter()
        .find_map(|name| std::env::var(name).ok())
        .context("neither PKEXEC_UID nor SUDO_UID is set; run the installer through pkexec")?;
    let uid = parse_owner_id(&uid).context("the invoking user ID is not usable")?;
    let gid = parse_owner_id(&invoking_gid(uid)?).context("the invoking group is not usable")?;
    Ok(Owner { uid, gid })
}

fn invoking_gid(uid: u32) -> Result<String> {
    let output = Command::new("id")
        .args(["-g", &uid.to_string()])
        .output()
        .context("query the invoking user")?;
    if !output.status.success() {
        bail!("id -g {uid} failed with {}", output.status);
    }
    let value = String::from_utf8(output.stdout)
        .context("id returned invalid UTF-8")?
        .trim()
        .to_string();
    if value.is_empty() {
        bail!("id -g {uid} returned nothing");
    }
    Ok(value)
}

/// systemd splits `ExecStart=` on whitespace and expands `%` specifiers, so the
/// path travels double-quoted with its quotes, backslashes and `%` escaped.
fn quoted_unit_argument(path: &Path) -> String {
    let mut quoted = String::from("\"");
    for character in path.to_string_lossy().chars() {
        match character {
            '"' | '\\' => {
                quoted.push('\\');
                quoted.push(character);
            }
            '%' => quoted.push_str("%%"),
            _ => quoted.push(character),
        }
    }
    quoted.push('"');
    quoted
}

fn unit_contents(executable: &Path, owner: Owner) -> String {
    format!(
        "[Unit]\n\
         Description=LieNetwork Helper starts the LieNetwork Core with the privileges TUN mode needs.\n\
         After=nftables.service iptables.service\n\
         StartLimitIntervalSec=60\n\
         StartLimitBurst=5\n\
         \n\
         [Service]\n\
         Type=simple\n\
         ExecStart={executable}\n\
         Group={gid}\n\
         Environment={OWNER_UID_ENV}={uid}\n\
         Environment={OWNER_GID_ENV}={gid}\n\
         RuntimeDirectory={runtime_directory}\n\
         RuntimeDirectoryMode=0755\n\
         Restart=on-failure\n\
         RestartSec=5\n\
         \n\
         [Install]\n\
         WantedBy=multi-user.target\n",
        executable = quoted_unit_argument(executable),
        uid = owner.uid,
        gid = owner.gid,
        runtime_directory = runtime_directory(),
    )
}

fn unit_name() -> &'static str {
    UNIT_PATH.rsplit('/').next().unwrap_or(UNIT_PATH)
}

/// systemd creates `RuntimeDirectory=` under /run, and the socket is bound inside it.
fn runtime_directory() -> &'static str {
    SOCKET_PATH
        .strip_prefix("/run/")
        .and_then(|path| path.rsplit_once('/'))
        .map(|(directory, _)| directory)
        .expect("the Helper socket sits in a directory under /run")
}

/// The unit runs this binary as root at every boot, so one the invoking user
/// could overwrite would turn a single polkit approval into standing root.
fn ensure_root_owned(executable: &Path) -> Result<()> {
    let directory = executable
        .parent()
        .context("helper executable has no parent directory")?;
    for path in [executable, directory] {
        let metadata = fs::metadata(path).with_context(|| format!("inspect {}", path.display()))?;
        if metadata.uid() != 0 || metadata.mode() & 0o022 != 0 {
            bail!(
                "{} must be owned by root and not writable by group or others to run as a service; \
                 install the package instead of running an unpacked bundle",
                path.display()
            );
        }
    }
    Ok(())
}

fn installed_owner_uid(unit: &str) -> Option<u32> {
    let prefix = format!("Environment={OWNER_UID_ENV}=");
    unit.lines()
        .find_map(|line| line.strip_prefix(prefix.as_str()))
        .and_then(|value| value.trim().parse().ok())
}

fn ensure_unit_is_free_for(owner: Owner) -> Result<()> {
    let existing = match fs::read_to_string(UNIT_PATH) {
        Ok(contents) => contents,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(()),
        Err(error) => return Err(error).with_context(|| format!("read {UNIT_PATH}")),
    };
    match installed_owner_uid(&existing) {
        Some(uid) if uid != owner.uid => bail!(
            "the Helper is already installed for UID {uid}; \
             run `{} uninstall` as that user first",
            env!("HELPER_SERVICE_NAME")
        ),
        _ => Ok(()),
    }
}

struct LieNetworkPaths {
    wrapper: PathBuf,
    config_dir: PathBuf,
    target_file: PathBuf,
    legacy_wrapper: PathBuf,
    legacy_config: PathBuf,
    legacy_core: PathBuf,
    legacy_core_dir: PathBuf,
}

impl LieNetworkPaths {
    fn system() -> Self {
        Self {
            wrapper: PathBuf::from(LIENET_WRAPPER_PATH),
            config_dir: PathBuf::from(LIENET_CONFIG_DIR),
            target_file: PathBuf::from(LIENET_TARGET_FILE),
            legacy_wrapper: PathBuf::from(LIENET_LEGACY_WRAPPER_PATH),
            legacy_config: PathBuf::from(LIENET_LEGACY_CONFIG_DIR),
            legacy_core: PathBuf::from(LEGACY_SETUID_CORE_PATH),
            legacy_core_dir: PathBuf::from(LEGACY_SETUID_CORE_DIR),
        }
    }

    #[cfg(test)]
    fn under(root: &Path) -> Self {
        Self {
            wrapper: root.join("usr/local/bin/lienet"),
            config_dir: root.join("etc/lienet"),
            target_file: root.join("etc/lienet/appimage_path"),
            legacy_wrapper: root.join("usr/local/bin/lievpn"),
            legacy_config: root.join("etc/lievpn"),
            legacy_core: root.join("opt/flclash/FlClashCore"),
            legacy_core_dir: root.join("opt/flclash"),
        }
    }
}

/// The wrapper starts the AppImage when one launched the app, otherwise the
/// packaged binary beside the Helper, matching the old Linux launcher.
fn resolve_wrapper_target(executable: &Path, appimage: Option<&str>) -> String {
    if let Some(appimage) = appimage.map(str::trim).filter(|path| !path.is_empty()) {
        return appimage.to_string();
    }
    if let Some(sibling) = executable
        .parent()
        .map(|directory| directory.join("LieNetwork"))
        .filter(|path| path.is_file())
    {
        return sibling.to_string_lossy().into_owned();
    }
    executable.to_string_lossy().into_owned()
}

fn find_appimage_in_environ(data: &[u8]) -> Option<String> {
    data.split(|byte| *byte == 0)
        .filter_map(|entry| entry.strip_prefix(b"APPIMAGE="))
        .filter_map(|value| std::str::from_utf8(value).ok())
        .map(str::trim)
        .find(|value| !value.is_empty())
        .map(str::to_string)
}

fn parent_pid_from_stat(stat: &str) -> Option<u32> {
    let close = stat.rfind(')')?;
    let rest = stat.get(close + 2..)?;
    rest.split_whitespace().nth(1)?.parse().ok()
}

/// pkexec clears the environment for the elevated install, but the app that
/// asked for it is still an ancestor with APPIMAGE in its environment.
fn detect_appimage() -> Option<String> {
    if let Some(appimage) =
        find_appimage_in_environ(&fs::read(format!("/proc/{}/environ", std::process::id())).ok()?)
            .filter(|path| Path::new(path).is_file())
    {
        return Some(appimage);
    }
    let mut pid = std::process::id();
    for _ in 0..16 {
        let stat = fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
        let parent = parent_pid_from_stat(&stat)?;
        if parent <= 1 || parent == pid {
            break;
        }
        if let Some(appimage) = fs::read(format!("/proc/{parent}/environ"))
            .ok()
            .and_then(|bytes| find_appimage_in_environ(&bytes))
            .filter(|path| Path::new(path).is_file())
        {
            return Some(appimage);
        }
        pid = parent;
    }
    None
}

fn prepare_lie_network_paths(paths: &LieNetworkPaths, executable: &Path) -> Result<()> {
    fs::create_dir_all(&paths.config_dir)
        .with_context(|| format!("create {}", paths.config_dir.display()))?;
    let _ = fs::set_permissions(&paths.config_dir, fs::Permissions::from_mode(0o755));

    let existing_target = fs::read_to_string(&paths.target_file).unwrap_or_default();
    if existing_target.trim().is_empty() {
        let legacy_target =
            fs::read_to_string(paths.legacy_config.join("appimage_path")).unwrap_or_default();
        let legacy_target = legacy_target.trim();
        let target = if let Some(appimage) = detect_appimage() {
            resolve_wrapper_target(executable, Some(&appimage))
        } else if !legacy_target.is_empty() && Path::new(legacy_target).is_file() {
            legacy_target.to_string()
        } else {
            resolve_wrapper_target(executable, None)
        };
        fs::write(&paths.target_file, format!("{target}\n"))
            .with_context(|| format!("write {}", paths.target_file.display()))?;
        fs::set_permissions(&paths.target_file, fs::Permissions::from_mode(0o644))
            .with_context(|| format!("secure {}", paths.target_file.display()))?;
    }

    match fs::symlink_metadata(&paths.wrapper) {
        Ok(metadata) => {
            if metadata.is_file() {
                let _ = fs::set_permissions(&paths.wrapper, fs::Permissions::from_mode(0o755));
            }
        }
        Err(error) if error.kind() == ErrorKind::NotFound => {
            if let Some(parent) = paths.wrapper.parent() {
                fs::create_dir_all(parent)
                    .with_context(|| format!("create {}", parent.display()))?;
            }
            fs::write(&paths.wrapper, LIENET_WRAPPER_SCRIPT)
                .with_context(|| format!("write {}", paths.wrapper.display()))?;
            fs::set_permissions(&paths.wrapper, fs::Permissions::from_mode(0o755))
                .with_context(|| format!("secure {}", paths.wrapper.display()))?;
        }
        Err(error) => {
            return Err(error).with_context(|| format!("inspect {}", paths.wrapper.display()));
        }
    }

    ensure_legacy_symlink(&paths.legacy_config, &paths.config_dir, true);
    ensure_legacy_symlink(&paths.legacy_wrapper, &paths.wrapper, false);
    Ok(())
}

fn ensure_legacy_symlink(legacy: &Path, canonical: &Path, clear_target_file: bool) {
    match fs::symlink_metadata(legacy) {
        Ok(metadata) => {
            if metadata.file_type().is_symlink() {
                if fs::read_link(legacy).ok().as_deref() == Some(canonical) {
                    return;
                }
                if fs::remove_file(legacy).is_err() {
                    return;
                }
            } else if metadata.is_dir() {
                if clear_target_file {
                    let _ = fs::remove_file(legacy.join("appimage_path"));
                }
                if fs::remove_dir(legacy).is_err() {
                    return;
                }
            } else if fs::remove_file(legacy).is_err() {
                return;
            }
        }
        Err(error) if error.kind() == ErrorKind::NotFound => {}
        Err(_) => return,
    }
    let _ = symlink(canonical, legacy);
}

fn cleanup_stale_setuid_core(core: &Path, directory: &Path) -> Result<()> {
    match fs::symlink_metadata(core) {
        Ok(metadata) => {
            if metadata.is_dir() {
                fs::remove_dir_all(core).with_context(|| format!("remove {}", core.display()))?;
            } else {
                fs::remove_file(core).with_context(|| format!("remove {}", core.display()))?;
            }
        }
        Err(error) if error.kind() == ErrorKind::NotFound => {}
        Err(error) => {
            return Err(error).with_context(|| format!("inspect {}", core.display()));
        }
    }
    let _ = fs::remove_dir(directory);
    Ok(())
}

fn copy_installed_file(source: &Path, target: &Path) -> Result<()> {
    if source == target {
        return Ok(());
    }
    let temporary = target.with_extension("installing");
    let _ = fs::remove_file(&temporary);
    fs::copy(source, &temporary)
        .with_context(|| format!("copy {} to {}", source.display(), temporary.display()))?;
    fs::set_permissions(&temporary, fs::Permissions::from_mode(0o755))
        .with_context(|| format!("secure {}", temporary.display()))?;
    fs::rename(&temporary, target).with_context(|| format!("install {}", target.display()))?;
    Ok(())
}

/// An AppImage's `/tmp/.mount_*` binaries disappear when the app exits, so the
/// Helper and its Core are copied to the same stable directory the packages
/// use before the systemd unit points at them.
fn install_service_files(executable: &Path, install_dir: &Path) -> Result<PathBuf> {
    fs::create_dir_all(install_dir).with_context(|| format!("create {}", install_dir.display()))?;
    fs::set_permissions(install_dir, fs::Permissions::from_mode(0o755))
        .with_context(|| format!("secure {}", install_dir.display()))?;
    let installed = install_dir.join(env!("HELPER_SERVICE_NAME"));
    copy_installed_file(executable, &installed)?;
    if let Some(source_core) = executable
        .parent()
        .map(|parent| parent.join(env!("CORE_NAME")))
    {
        if source_core.is_file() {
            copy_installed_file(&source_core, &install_dir.join(env!("CORE_NAME")))?;
        }
    }
    Ok(installed)
}

fn install_service_copy(executable: &Path, install_dir: &Path) -> Result<PathBuf> {
    if executable.parent() == Some(install_dir) {
        return Ok(executable.to_path_buf());
    }
    fs::create_dir_all(install_dir).with_context(|| format!("create {}", install_dir.display()))?;
    let directory_metadata =
        fs::metadata(install_dir).with_context(|| format!("inspect {}", install_dir.display()))?;
    if directory_metadata.uid() != 0 || directory_metadata.mode() & 0o022 != 0 {
        bail!(
            "{} must be owned by root and not writable by group or others",
            install_dir.display()
        );
    }
    install_service_files(executable, install_dir)
}

fn install_service() -> Result<()> {
    let bundled = std::env::current_exe().context("resolve helper executable path")?;
    let executable = install_service_copy(&bundled, Path::new(INSTALL_DIR))?;
    ensure_root_owned(&executable)?;
    let owner = invoking_owner()?;
    ensure_unit_is_free_for(owner)?;

    fs::write(UNIT_PATH, unit_contents(&executable, owner))
        .with_context(|| format!("write {UNIT_PATH}"))?;
    fs::set_permissions(UNIT_PATH, fs::Permissions::from_mode(0o644))
        .with_context(|| format!("secure {UNIT_PATH}"))?;

    run_systemctl(&["daemon-reload"])?;
    run_systemctl(&["enable", unit_name()])?;
    run_systemctl(&["restart", unit_name()])?;

    // The 0.9.6 Helper replaces the old setuid Core. Existing LieNetwork
    // AppImage installs launch through /usr/local/bin/lienet and keep their
    // target in /etc/lienet/appimage_path, so preserve that layout and remove
    // the stale setuid binary only after the Helper itself installed.
    let paths = LieNetworkPaths::system();
    if let Err(error) = prepare_lie_network_paths(&paths, &executable) {
        log_message(format!(
            "Helper could not preserve LieNetwork wrapper paths: {error}"
        ));
    }
    if let Err(error) = cleanup_stale_setuid_core(&paths.legacy_core, &paths.legacy_core_dir) {
        log_message(format!(
            "Helper could not remove the legacy setuid Core: {error}"
        ));
    }
    Ok(())
}

fn uninstall_service() -> Result<()> {
    silence_systemctl(&["disable", "--now", unit_name()]);
    match fs::remove_file(UNIT_PATH) {
        Ok(()) => {}
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(()),
        Err(error) => return Err(error).with_context(|| format!("remove {UNIT_PATH}")),
    }
    run_systemctl(&["daemon-reload"])
}

/// A package removal runs this twice, so the second `disable` reporting a unit
/// that is already gone is expected rather than something to print.
fn silence_systemctl(arguments: &[&str]) {
    let _ = Command::new("systemctl")
        .args(arguments)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn run_systemctl(arguments: &[&str]) -> Result<()> {
    let status = Command::new("systemctl")
        .args(arguments)
        .status()
        .with_context(|| format!("run systemctl {}", arguments.join(" ")))?;
    if !status.success() {
        bail!("systemctl {} failed with {status}", arguments.join(" "));
    }
    Ok(())
}

fn run_service() -> Result<()> {
    ensure_core_sha256_configured()?;
    let owner = owner_from_env()?;
    let runtime = Runtime::new().context("create helper runtime")?;
    runtime.block_on(async move {
        let mut terminate = signal(SignalKind::terminate()).context("listen for SIGTERM")?;
        let mut interrupt = signal(SignalKind::interrupt()).context("listen for SIGINT")?;
        let shutdown = async move {
            tokio::select! {
                _ = terminate.recv() => {}
                _ = interrupt.recv() => {}
            }
        };
        let listener = bind_helper_socket()?;
        serve_incoming(|| accept_authorized(&listener, owner), shutdown).await;
        release_managed_core_on_shutdown();
        Ok(())
    })
}

/// Connections are filtered by peer credential rather than by the socket mode
/// alone: a supplementary group membership is enough to reach a `0660` socket,
/// and only the installing user may drive a Core that runs as root.
async fn accept_authorized(listener: &UnixListener, owner: Owner) -> Option<UnixStream> {
    loop {
        match listener.accept().await {
            Ok((stream, _)) => {
                if is_authorized_peer(&stream, owner) {
                    return Some(stream);
                }
            }
            Err(error) => {
                log_message(format!("Helper could not accept a connection: {error}"));
                tokio::time::sleep(ACCEPT_RETRY_DELAY).await;
            }
        }
    }
}

fn bind_helper_socket() -> Result<UnixListener> {
    if Path::new(SOCKET_PATH).exists() {
        fs::remove_file(SOCKET_PATH).with_context(|| format!("remove stale {SOCKET_PATH}"))?;
    }
    let listener =
        UnixListener::bind(SOCKET_PATH).with_context(|| format!("bind {SOCKET_PATH}"))?;
    fs::set_permissions(SOCKET_PATH, fs::Permissions::from_mode(SOCKET_MODE))
        .with_context(|| format!("secure {SOCKET_PATH}"))?;
    Ok(listener)
}

fn is_authorized_peer(stream: &UnixStream, owner: Owner) -> bool {
    matches!(stream.peer_cred(), Ok(credentials) if credentials.uid() == owner.uid)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn installs_and_listens_where_the_app_looks() {
        assert_eq!(UNIT_PATH, env!("HELPER_UNIT_PATH"));
        assert_eq!(SOCKET_PATH, env!("HELPER_SOCKET_PATH"));
    }

    #[test]
    fn a_core_socket_directory_is_the_owners_and_closed_to_others() {
        assert!(is_private_directory(true, 1000, 0o040_700, 1000));
        assert!(!is_private_directory(true, 1000, 0o040_755, 1000));
        assert!(!is_private_directory(true, 1000, 0o041_777, 1000));
        assert!(!is_private_directory(true, 1001, 0o040_700, 1000));
        assert!(!is_private_directory(false, 1000, 0o120_700, 1000));
    }

    #[test]
    fn parses_service_commands() {
        assert_eq!(service_command([]).unwrap(), ServiceCommand::Run);
        assert_eq!(
            service_command([OsString::from("install")]).unwrap(),
            ServiceCommand::Install
        );
        assert_eq!(
            service_command([OsString::from("uninstall")]).unwrap(),
            ServiceCommand::Uninstall
        );
    }

    #[test]
    fn finds_the_launching_appimage() {
        let environ = b"PATH=/usr/bin\0APPIMAGE=/home/u/LieNetwork.AppImage\0HOME=/home/u";
        assert_eq!(
            find_appimage_in_environ(environ).as_deref(),
            Some("/home/u/LieNetwork.AppImage")
        );
        assert_eq!(find_appimage_in_environ(b"APPIMAGE=\0"), None);
        assert_eq!(find_appimage_in_environ(b"PATH=/usr/bin"), None);
        assert_eq!(
            parent_pid_from_stat("1234 (Fl Clash) S 567 1234 0 0"),
            Some(567)
        );
        assert_eq!(parent_pid_from_stat("broken"), None);
    }

    #[test]
    fn installs_the_helper_and_core_beside_it_for_appimage() {
        let root = temp_root("install-copy");
        let mount = root.join("mount");
        let install_dir = root.join("opt/LieNetwork");
        fs::create_dir_all(&mount).unwrap();
        let helper = mount.join(env!("HELPER_SERVICE_NAME"));
        let core = mount.join(env!("CORE_NAME"));
        fs::write(&helper, b"helper-bytes").unwrap();
        fs::write(&core, b"core-bytes").unwrap();

        let installed = install_service_files(&helper, &install_dir).unwrap();

        assert_eq!(installed, install_dir.join(env!("HELPER_SERVICE_NAME")));
        assert_eq!(fs::read(&installed).unwrap(), b"helper-bytes");
        assert_eq!(
            fs::read(install_dir.join(env!("CORE_NAME"))).unwrap(),
            b"core-bytes"
        );
        assert_eq!(fs::metadata(&installed).unwrap().mode() & 0o777, 0o755);
        assert_eq!(
            install_service_copy(&installed, &install_dir).unwrap(),
            installed
        );
        // A directory this account owns cannot host the root service.
        assert!(install_service_copy(&helper, &install_dir).is_err());
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn rejects_unknown_or_extra_service_commands() {
        assert!(service_command([OsString::from("unknown")]).is_err());
        assert!(service_command([OsString::from("install"), OsString::from("extra")]).is_err());
    }

    #[test]
    fn rejects_owner_ids_that_cannot_own_a_core() {
        assert_eq!(parse_owner_id(" 1000\n").unwrap(), 1000);
        assert!(parse_owner_id("0").is_err());
        assert!(parse_owner_id("-1").is_err());
        assert!(parse_owner_id("nobody").is_err());
    }

    #[test]
    fn unit_names_the_owner_and_the_helper_it_starts() {
        let unit = unit_contents(
            Path::new("/opt/LieNetwork/FlClashHelperService"),
            Owner {
                uid: 1000,
                gid: 1001,
            },
        );

        assert!(unit.contains("ExecStart=\"/opt/LieNetwork/FlClashHelperService\"\n"));
        assert!(unit.contains("Description=LieNetwork Helper"));
        assert!(unit.contains("Group=1001\n"));
        assert!(unit.contains("Environment=FLCLASH_HELPER_OWNER_UID=1000\n"));
        assert!(unit.contains("Environment=FLCLASH_HELPER_OWNER_GID=1001\n"));
        let directory = Path::new(SOCKET_PATH).parent().unwrap();
        let directory = directory.strip_prefix("/run").unwrap().display();
        assert!(unit.contains(&format!("RuntimeDirectory={directory}\n")));
        assert!(unit.contains("Restart=on-failure\n"));
        assert!(unit.contains("StartLimitBurst=5\n"));
        assert!(!unit.contains("network-online.target"));
    }

    #[test]
    fn unit_argument_survives_whitespace_and_specifiers() {
        assert_eq!(
            quoted_unit_argument(Path::new("/home/u/My Apps/100%/a\"b\\c")),
            r#""/home/u/My Apps/100%%/a\"b\\c""#
        );
    }

    #[test]
    fn reads_the_owner_back_out_of_an_installed_unit() {
        let unit = unit_contents(
            Path::new("/opt/LieNetwork/FlClashHelperService"),
            Owner {
                uid: 1000,
                gid: 1001,
            },
        );

        assert_eq!(installed_owner_uid(&unit), Some(1000));
        assert_eq!(installed_owner_uid("[Unit]\n"), None);
    }

    fn temp_root(name: &str) -> PathBuf {
        use std::sync::atomic::{AtomicUsize, Ordering};

        static COUNTER: AtomicUsize = AtomicUsize::new(0);
        let root = std::env::temp_dir().join(format!(
            "lienet-helper-{name}-{}-{}",
            std::process::id(),
            COUNTER.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).unwrap();
        root
    }

    #[test]
    fn install_preserves_existing_lie_network_paths_and_legacy_links() {
        let root = temp_root("preserve");
        let paths = LieNetworkPaths::under(&root);
        fs::create_dir_all(&paths.config_dir).unwrap();
        fs::create_dir_all(&paths.legacy_config).unwrap();
        fs::create_dir_all(paths.wrapper.parent().unwrap()).unwrap();
        fs::write(&paths.target_file, "/home/u/LieNetwork.AppImage\n").unwrap();
        fs::write(paths.legacy_config.join("appimage_path"), "/old/AppImage\n").unwrap();
        fs::write(&paths.wrapper, "#!/bin/sh\nold-wrapper\n").unwrap();
        fs::write(&paths.legacy_wrapper, "#!/bin/sh\nold-legacy\n").unwrap();

        prepare_lie_network_paths(&paths, Path::new("/opt/LieNetwork/FlClashHelperService"))
            .unwrap();

        assert_eq!(
            fs::read_to_string(&paths.target_file).unwrap(),
            "/home/u/LieNetwork.AppImage\n"
        );
        assert_eq!(
            fs::read_to_string(&paths.wrapper).unwrap(),
            "#!/bin/sh\nold-wrapper\n"
        );
        assert!(fs::symlink_metadata(&paths.legacy_config)
            .unwrap()
            .file_type()
            .is_symlink());
        assert_eq!(
            fs::read_link(&paths.legacy_config).unwrap(),
            paths.config_dir
        );
        assert!(fs::symlink_metadata(&paths.legacy_wrapper)
            .unwrap()
            .file_type()
            .is_symlink());
        assert_eq!(fs::read_link(&paths.legacy_wrapper).unwrap(), paths.wrapper);
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn install_creates_wrapper_and_target_when_missing() {
        let root = temp_root("create");
        let paths = LieNetworkPaths::under(&root);
        let executable = root.join("opt/LieNetwork/FlClashHelperService");
        let app = root.join("opt/LieNetwork/LieNetwork");
        fs::create_dir_all(app.parent().unwrap()).unwrap();
        fs::write(&app, b"app").unwrap();
        fs::write(&executable, b"helper").unwrap();

        prepare_lie_network_paths(&paths, &executable).unwrap();

        assert_eq!(
            fs::read_to_string(&paths.target_file).unwrap(),
            format!("{}\n", app.display())
        );
        assert_eq!(
            fs::read_to_string(&paths.wrapper).unwrap(),
            LIENET_WRAPPER_SCRIPT
        );
        let mode = fs::metadata(&paths.wrapper).unwrap().mode() & 0o777;
        assert_eq!(mode, 0o755);
        assert_eq!(
            resolve_wrapper_target(&executable, Some("/home/u/LieNetwork.AppImage")),
            "/home/u/LieNetwork.AppImage"
        );
        assert_eq!(
            resolve_wrapper_target(&executable, None),
            app.to_string_lossy()
        );
        let _ = fs::remove_dir_all(root);
    }

    #[test]
    fn removes_only_the_stale_setuid_core_after_install() {
        let root = temp_root("cleanup");
        let paths = LieNetworkPaths::under(&root);
        fs::create_dir_all(&paths.legacy_core_dir).unwrap();
        fs::write(&paths.legacy_core, b"old setuid core").unwrap();

        cleanup_stale_setuid_core(&paths.legacy_core, &paths.legacy_core_dir).unwrap();

        assert!(!paths.legacy_core.exists());
        assert!(!paths.legacy_core_dir.exists());

        fs::create_dir_all(&paths.legacy_core_dir).unwrap();
        fs::write(&paths.legacy_core, b"old setuid core").unwrap();
        let unrelated = paths.legacy_core_dir.join("keep.txt");
        fs::write(&unrelated, b"keep").unwrap();
        cleanup_stale_setuid_core(&paths.legacy_core, &paths.legacy_core_dir).unwrap();
        assert!(!paths.legacy_core.exists());
        assert!(unrelated.exists());
        let _ = fs::remove_dir_all(root);
    }
}
