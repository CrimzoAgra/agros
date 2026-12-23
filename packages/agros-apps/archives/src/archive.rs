//! An archive's insides, as the tools say them: bsdtar for a tar (compressed or not: 7-Zip only takes its outer layer
//! off), 7-Zip for every other kind (zip, rar, 7z, iso...). Their listings read into entries, a folder's children
//! worked out from the entries' paths (archives needn't list their folders), and each tool's arguments made.

use std::path::Path;

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Tool {
    Tar,
    SevenZip,
}

/// Which tool reads it, by its name
pub fn tool(path: &Path) -> Tool {
    let n = path.file_name().map(|n| n.to_string_lossy().to_lowercase()).unwrap_or_default();
    let tar = n.contains(".tar.") || [".tar", ".tgz", ".tbz", ".tbz2", ".txz", ".tzst"].iter().any(|e| n.ends_with(e));
    if tar { Tool::Tar } else { Tool::SevenZip }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    /// Its path inside, folders without the trailing /
    pub path: String,
    pub size: u64,
    pub dir: bool,
}

/// The listing's command (`pw`: the password, when one's been given)
pub fn list_args(archive: &Path, pw: &str) -> Vec<String> {
    let a = archive.to_string_lossy().into_owned();
    match tool(archive) {
        Tool::Tar => vec!["bsdtar".into(), "-tvf".into(), a],
        Tool::SevenZip => {
            let mut v = vec!["7z".into(), "l".into(), "-slt".into(), "-ba".into()];
            if !pw.is_empty() {
                v.push(format!("-p{pw}"));
            }
            v.extend(["--".into(), a]);
            v
        }
    }
}

/// 7-Zip's or bsdtar's listing read
pub fn parse(tool: Tool, out: &str) -> Vec<Entry> {
    match tool {
        Tool::SevenZip => parse_7z(out),
        Tool::Tar => out.lines().filter_map(parse_tar_line).collect(),
    }
}

/// `7z l -slt -ba`: "Key = value" lines, a blank line between entries
fn parse_7z(out: &str) -> Vec<Entry> {
    let mut v = Vec::new();
    for block in out.split("\n\n") {
        let (mut path, mut size, mut dir) = (None, 0, false);
        for l in block.lines() {
            if let Some((k, val)) = l.split_once(" = ").or_else(|| l.strip_suffix(" =").map(|k| (k, ""))) {
                match k {
                    "Path" => path = Some(val.to_string()),
                    "Size" => size = val.parse().unwrap_or(0),
                    "Folder" => dir |= val == "+",
                    "Attributes" => dir |= val.starts_with('D'),
                    _ => {}
                }
            }
        }
        if let Some(p) = path.filter(|p| !p.is_empty()) {
            v.push(Entry { path: p.trim_end_matches('/').to_string(), size, dir });
        }
    }
    v
}

/// `bsdtar -tvf` (with LC_ALL=C): mode, links, owner, group, size, month, day, time or year, then its name
fn parse_tar_line(l: &str) -> Option<Entry> {
    let mut rest = l;
    let mut f = Vec::new();
    for _ in 0..8 {
        rest = rest.trim_start();
        let end = rest.find(' ')?;
        f.push(&rest[..end]);
        rest = &rest[end..];
    }
    let mut name = rest.strip_prefix(' ')?;
    let mode = f[0];
    if mode.starts_with('l') {
        name = name.split(" -> ").next()?;
    } else if mode.starts_with('h') {
        name = name.split(" link to ").next()?;
    }
    let dir = mode.starts_with('d') || name.ends_with('/');
    Some(Entry { path: name.trim_end_matches('/').to_string(), size: f[4].parse().unwrap_or(0), dir })
}

/// What's right inside `folder` ("" the top): its own entries, and folders only seen in deeper paths. Folders first,
/// then by name
pub fn children(entries: &[Entry], folder: &str) -> Vec<Entry> {
    let prefix = if folder.is_empty() { String::new() } else { format!("{folder}/") };
    let mut v: Vec<Entry> = Vec::new();
    for e in entries {
        let Some(rest) = e.path.strip_prefix(&prefix) else { continue };
        if rest.is_empty() {
            continue;
        }
        let (name, deeper) = match rest.split_once('/') {
            Some((n, _)) => (n, true),
            None => (rest, false),
        };
        let path = format!("{prefix}{name}");
        let dir = deeper || e.dir;
        match v.iter_mut().find(|c| c.path == path) {
            Some(c) => {
                c.dir |= dir;
                if dir {
                    c.size += if deeper { e.size } else { 0 };
                }
            }
            None => v.push(Entry { path, size: e.size, dir }),
        }
    }
    v.sort_by(|a, b| b.dir.cmp(&a.dir).then_with(|| a.path.to_lowercase().cmp(&b.path.to_lowercase())));
    v
}

/// Its last part: the name shown
pub fn name(path: &str) -> &str {
    path.rsplit('/').next().unwrap_or(path)
}

/// Some of it (`paths`, folders with all they hold) or all of it (none named) into `to`, with the paths inside kept
pub fn extract_args(archive: &Path, to: &Path, paths: &[String], pw: &str) -> Vec<String> {
    let (a, to) = (archive.to_string_lossy().into_owned(), to.to_string_lossy().into_owned());
    let mut v: Vec<String> = match tool(archive) {
        Tool::Tar => vec!["bsdtar".into(), "-xf".into(), a, "-C".into(), to, "--".into()],
        Tool::SevenZip => {
            // (-spd: names taken as they are, a * or ? in one not a wildcard)
            let mut v = vec!["7z".into(), "x".into(), "-y".into(), "-spd".into(), format!("-o{to}")];
            if !pw.is_empty() {
                v.push(format!("-p{pw}"));
            }
            v.extend(["--".into(), a]);
            v
        }
    };
    v.extend(paths.iter().cloned());
    v
}

/// The kinds an archive can be made as
pub const FORMATS: [&str; 4] = ["zip", "7z", "tar.gz", "tar.xz"];

/// `files` (names in the folder it's run in) packed into `out`, as `format`, locked with `pw` where the kind can be
/// (zip, 7z: a 7z's names hidden too)
pub fn create_args(format: &str, out: &Path, files: &[String], pw: &str) -> Vec<String> {
    let o = out.to_string_lossy().into_owned();
    let mut v: Vec<String> = if format.starts_with("tar.") {
        vec!["bsdtar".into(), "-caf".into(), o, "--".into()]
    } else {
        let mut v = vec!["7z".into(), "a".into(), "-bd".into(), "-spd".into(), format!("-t{format}")];
        if !pw.is_empty() {
            v.push(format!("-p{pw}"));
            if format == "7z" {
                v.push("-mhe=on".into());
            }
        }
        v.extend(["--".into(), o]);
        v
    };
    v.extend(files.iter().cloned());
    v
}

/// The tool asked for a password, or the one given was wrong
pub fn wants_password(out: &str) -> bool {
    let o = out.to_lowercase();
    o.contains("enter password") || o.contains("wrong password")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn listings_are_read_and_folders_worked_out_from_paths() {
        let z = "Path = Mod\nFolder = +\nSize = 0\nAttributes = D drwxr-xr-x\n\nPath = Mod/a.ini\nFolder = -\nSize = 2\n\
                 Attributes =  -rw-r--r--\nComment = \n\nPath = Mod/sub/b c.dds\nSize = 3\nAttributes = A\n\n";
        let e = parse(Tool::SevenZip, z);
        assert_eq!(e.len(), 3);
        assert!(e[0].dir && !e[1].dir && e[2].path == "Mod/sub/b c.dds" && e[2].size == 3);
        let t = "drwxr-xr-x  0 agros  agros       0 Dec 22 13:44 Mod/\n\
                 -rw-r--r--  0 agros  agros       2 Dec 22  2025 Mod/a  b.ini\n\
                 lrwxrwxrwx  0 agros  agros       0 Dec 22 13:44 Mod/l -> a  b.ini\n";
        let e = parse(Tool::Tar, t);
        assert_eq!(e.iter().map(|e| e.path.as_str()).collect::<Vec<_>>(), ["Mod", "Mod/a  b.ini", "Mod/l"]);
        assert!(e[0].dir && e[1].size == 2);
        // (no folder entries: "Mod" and "Mod/sub" still folders, sized by what's in them)
        let flat = [Entry { path: "z.txt".into(), size: 1, dir: false }, Entry { path: "Mod/sub/b".into(), size: 3, dir: false },
            Entry { path: "Mod/a".into(), size: 2, dir: false }];
        let top = children(&flat, "");
        assert_eq!(top, [Entry { path: "Mod".into(), size: 5, dir: true }, Entry { path: "z.txt".into(), size: 1, dir: false }]);
        let m = children(&flat, "Mod");
        assert_eq!(m.iter().map(|e| (name(&e.path), e.dir)).collect::<Vec<_>>(), [("sub", true), ("a", false)]);
        assert!(wants_password("ERROR: l.7z : Cannot open encrypted archive. Wrong password?"));
    }

    #[test]
    fn each_kind_goes_to_its_tool() {
        let p = |s: &str| PathBuf::from(s);
        assert_eq!(tool(&p("/a/b.TAR.GZ")), Tool::Tar);
        assert_eq!(tool(&p("b.tgz")), Tool::Tar);
        assert_eq!(tool(&p("b.rar")), Tool::SevenZip);
        assert_eq!(tool(&p("tar.zip")), Tool::SevenZip);
        assert_eq!(extract_args(&p("x.zip"), &p("/o"), &["a b".into()], "pw"), ["7z", "x", "-y", "-spd", "-o/o", "-ppw", "--", "x.zip", "a b"]);
        assert_eq!(create_args("7z", &p("o.7z"), &["f".into()], "s"), ["7z", "a", "-bd", "-spd", "-t7z", "-ps", "-mhe=on", "--", "o.7z", "f"]);
        assert_eq!(create_args("tar.xz", &p("o.tar.xz"), &["f".into()], "s"), ["bsdtar", "-caf", "o.tar.xz", "--", "f"]);
    }
}
