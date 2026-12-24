//! One file that holds all of Orac, with an Erlang of its own.
//!
//! The first start of a version unpacks it into the folder that this computer has for such things. Each start then runs
//! what is there. `ORAC_CACHE=<folder>` names another folder.

use std::env;
use std::ffi::OsString;
use std::fs::{self, File};
use std::io::{self, Write};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{self, Command, ExitCode, Stdio};

/// The release of Orac, as `bin/devbin build` packed it.
static RELEASE: &[u8] = include_bytes!(env!("ORAC_RELEASE"));

/// The name of the folder of this release: the version, and the start of the checksum. So no two releases share one.
const NAME: &str = env!("ORAC_NAME");

/// How the name of a release starts while it is not whole.
const DRAFT: &str = "draft-";

fn main() -> ExitCode {
    let release = match cache().and_then(|cache| unpacked(&cache)) {
        Ok(release) => release,
        Err(why) => return fail(&format!("Orac cannot unpack itself: {why}")),
    };

    let mut words: Vec<OsString> = env::args_os().skip(1).collect();
    if words.is_empty() {
        words.push("start".into());
    }

    // Orac takes the place of this program, so a signal reaches Orac itself.
    let why = Command::new(release.join("bin/orac")).args(words).exec();
    fail(&format!("Orac cannot start from {}: {why}", release.display()))
}

fn fail(why: &str) -> ExitCode {
    eprintln!("error: {why}");
    ExitCode::FAILURE
}

fn cache() -> io::Result<PathBuf> {
    let set = |name| env::var_os(name).filter(|value| !value.is_empty()).map(PathBuf::from);
    if let Some(folder) = set("ORAC_CACHE") {
        return Ok(folder);
    }

    let home = || set("HOME").ok_or_else(|| io::Error::other("set HOME, or name a folder with ORAC_CACHE"));
    if cfg!(target_os = "macos") {
        return Ok(home()?.join("Library/Caches/orac"));
    }
    match set("XDG_CACHE_HOME") {
        Some(folder) => Ok(folder.join("orac")),
        None => Ok(home()?.join(".cache/orac")),
    }
}

/// The folder of this release. When it is not there yet, this puts it there.
fn unpacked(cache: &Path) -> io::Result<PathBuf> {
    let release = cache.join(NAME);
    if release.is_dir() {
        return Ok(release);
    }

    fs::create_dir_all(cache)?;
    // A second Orac that starts at this moment waits here. The lock ends with the program, also when somebody kills it.
    let lock = File::create(cache.join("lock"))?;
    lock.lock()?;
    if release.is_dir() {
        return Ok(release);
    }

    eprintln!("Orac unpacks itself into {}. Only the first start of a version does that.", release.display());
    clean(cache)?;

    let draft = cache.join(format!("{DRAFT}{}", process::id()));
    fs::create_dir(&draft)?;
    // As root, tar would give each file the owner from the archive. With `o`, the files belong to who runs this.
    let mut tar = Command::new("tar").args(["-xzof", "-", "-C"]).arg(&draft).stdin(Stdio::piped()).spawn()?;
    // When tar ends too early, its own status says more than the pipe that it broke.
    let sent = tar.stdin.take().map_or(Ok(()), |mut input| input.write_all(RELEASE));
    succeeded("tar", tar.wait()?.success())?;
    sent?;

    // All of it is on the disk before it gets its name. So a power cut leaves no half of a release under that name.
    succeeded("sync", Command::new("sync").status()?.success())?;
    fs::rename(&draft, &release)?;
    Ok(release)
}

fn succeeded(tool: &str, yes: bool) -> io::Result<()> {
    if yes { Ok(()) } else { Err(io::Error::other(format!("{tool} did not succeed"))) }
}

/// Takes away each half of a release, and the older releases. The newest of those stays, because it can still run at
/// this moment. Whatever else is in the folder is not Orac's, and stays too.
fn clean(cache: &Path) -> io::Result<()> {
    let mut releases = Vec::new();
    for entry in fs::read_dir(cache)? {
        let path = entry?.path();
        let name = path.file_name().and_then(|name| name.to_str()).unwrap_or_default();
        if name.starts_with(DRAFT) && path.is_dir() {
            remove(&path);
        } else if name.starts_with("orac-") && path.join("bin/orac").is_file() {
            releases.push((path.metadata()?.modified()?, path));
        }
    }
    releases.sort();
    releases.pop();
    for (_, path) in &releases {
        remove(path);
    }
    Ok(())
}

/// Orac can start with an old folder left over, so this only says what went wrong.
fn remove(folder: &Path) {
    if let Err(why) = fs::remove_dir_all(folder) {
        eprintln!("warning: Orac cannot remove {}: {why}", folder.display());
    }
}
