//! One file that holds all of Orac, with an Erlang of its own. So a person puts nothing else on the computer.
//!
//! The first start of a version unpacks it into the folder `orac`, in the place that this computer has for such things.
//! Each start then runs what is there. `ORAC_CACHE=<folder>` names another place.
//!
//! `bin/devbin build` makes it. It packs the release of Orac, and says where that is (`ORAC_RELEASE`) and which name its
//! folder gets (`ORAC_NAME`). The words behind the name of this program go to `bin/orac` in the release, eg `version`.
//! With no word, that is `start`.

use std::env;
use std::ffi::OsString;
use std::fs::{self, File};
use std::io::{self, Write};
use std::os::unix::fs::MetadataExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{self, Command, ExitCode, Stdio};

/// The release of Orac, as `bin/devbin build` packed it.
static RELEASE: &[u8] = include_bytes!(env!("ORAC_RELEASE"));

/// The name of the folder of this release: the version, and the start of the checksum. So no two releases share one.
const NAME: &str = env!("ORAC_NAME");

/// How the name of a release starts while it is not whole. The number of the program that unpacks it comes behind it.
const DRAFT: &str = "orac-draft-";

unsafe extern "C" {
    /// The user in whose name this program runs.
    safe fn geteuid() -> u32;
}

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

/// Orac's own folder. It never uses the place itself, because a person can have files there.
fn cache() -> io::Result<PathBuf> {
    let set = |name| env::var_os(name).filter(|value| !value.is_empty()).map(PathBuf::from);
    let home = || set("HOME").ok_or_else(|| io::Error::other("set HOME, or name a folder with ORAC_CACHE"));

    let place = match (set("ORAC_CACHE"), set("XDG_CACHE_HOME")) {
        (Some(place), _) => place,
        (None, _) if cfg!(target_os = "macos") => home()?.join("Library/Caches"),
        (None, Some(place)) => place,
        (None, None) => home()?.join(".cache"),
    };
    Ok(place.join("orac"))
}

/// In a place where each user can write, eg `/tmp`, somebody else can make the folder first, with a program of their own
/// in it. So the folder has to belong to the user of this program, or to root.
fn trusted(cache: &Path) -> io::Result<()> {
    let owners = [fs::symlink_metadata(cache)?.uid(), fs::metadata(cache)?.uid()];
    if owners.iter().all(|owner| [0, geteuid()].contains(owner)) {
        return Ok(());
    }
    let why = "belongs to another user, who can change what Orac runs. Name another place with ORAC_CACHE";
    Err(io::Error::other(format!("{} {why}", cache.display())))
}

/// The folder of this release. When it is not there yet, this puts it there.
fn unpacked(cache: &Path) -> io::Result<PathBuf> {
    fs::create_dir_all(cache)?;
    trusted(cache)?;
    let release = cache.join(NAME);
    if release.is_dir() {
        return Ok(release);
    }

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
        let draft = name.strip_prefix(DRAFT).is_some_and(|number| number.parse::<u32>().is_ok());
        if draft && path.is_dir() {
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
