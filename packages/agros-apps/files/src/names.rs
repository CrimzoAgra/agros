//! File Explorer's rules for names and text, apart from GTK (tested alone): a free name as Windows picks one ("New
//! folder (2)", "report - Copy.txt"), a name's extension, the clipboard's copied files as GNOME's apps and Thunar write
//! them, the search box's matching, what the address bar's text means, and the address as breadcrumbs.

/// "photo.jpg" → ("photo", ".jpg"); "a.tar.gz" → ("a", ".tar.gz"); ".bashrc" and "notes" have none
pub fn split_ext(name: &str) -> (&str, &str) {
    let lower = name.to_lowercase();
    for c in [".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst"] {
        if name.len() > c.len() && lower.ends_with(c) {
            let i = name.len() - c.len();
            return (&name[..i], &name[i..]);
        }
    }
    match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    }
}

/// `name` if it's free, else "name (2)", "name (3)"... before the extension (a folder's whole name kept)
pub fn unique(name: &str, dir: bool, taken: impl Fn(&str) -> bool) -> String {
    if !taken(name) {
        return name.to_string();
    }
    let (stem, ext) = if dir { (name, "") } else { split_ext(name) };
    (2..).map(|n| format!("{stem} ({n}){ext}")).find(|c| !taken(c)).unwrap_or_default()
}

/// A copy pasted into its own folder: "name - Copy.ext", then "name - Copy (2).ext"
pub fn copy_name(name: &str, dir: bool, taken: impl Fn(&str) -> bool) -> String {
    let (stem, ext) = if dir { (name, "") } else { split_ext(name) };
    unique(&format!("{stem} - Copy{ext}"), dir, taken)
}

/// A new name that can't be one: empty, "." or "..", or with a slash
pub fn bad_name(name: &str) -> Option<&'static str> {
    match name.trim() {
        "" => Some("A name can't be empty"),
        "." | ".." => Some("That name is reserved"),
        n if n.contains('/') => Some("A name can't contain /"),
        _ => None,
    }
}

/// The clipboard's copied or cut files, as GNOME's apps and Thunar write them (x-special/gnome-copied-files)
pub fn copied_files(cut: bool, uris: &[String]) -> String {
    format!("{}\n{}", if cut { "cut" } else { "copy" }, uris.join("\n"))
}

/// That read back: cut or not, and the URIs
pub fn parse_copied(text: &str) -> Option<(bool, Vec<String>)> {
    let mut lines = text.lines().map(str::trim).filter(|l| !l.is_empty());
    let cut = match lines.next()? {
        "cut" => true,
        "copy" => false,
        _ => return None,
    };
    Some((cut, lines.map(str::to_string).collect()))
}

/// text/uri-list's URIs (comments left out)
pub fn parse_uri_list(text: &str) -> Vec<String> {
    text.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#')).map(str::to_string).collect()
}

/// The search box's words, any case
pub fn words(query: &str) -> Vec<String> {
    query.split_whitespace().map(str::to_lowercase).collect()
}

/// A name found by the search: every word in it, any case; a word with * or ? a pattern of the whole name ("*.pdf")
pub fn matches(words: &[String], name: &str) -> bool {
    let name = name.to_lowercase();
    words.iter().all(|w| if w.contains(['*', '?']) { glob(w.as_bytes(), name.as_bytes()) } else { name.contains(w.as_str()) })
}

fn glob(p: &[u8], t: &[u8]) -> bool {
    let (mut pi, mut ti, mut star, mut mark) = (0, 0, None, 0);
    while ti < t.len() {
        if pi < p.len() && (p[pi] == b'?' || p[pi] == t[ti]) {
            pi += 1;
            ti += 1;
        } else if pi < p.len() && p[pi] == b'*' {
            star = Some(pi);
            mark = ti;
            pi += 1;
        } else if let Some(s) = star {
            pi = s + 1;
            mark += 1;
            ti = mark;
        } else {
            return false;
        }
    }
    p[pi..].iter().all(|&c| c == b'*')
}

/// What the address bar's text is
#[derive(Debug, PartialEq)]
pub enum Typed {
    Home,
    ThisPc,
    /// A path or a URI (trash:///, sftp://...), for GIO
    Place(String),
}

pub fn typed(text: &str, home: &str, here: Option<&str>) -> Typed {
    let t = text.trim();
    match t.to_lowercase().as_str() {
        "" | "home" => return Typed::Home,
        "this pc" | "computer" => return Typed::ThisPc,
        "recycle bin" | "trash" => return Typed::Place("trash:///".into()),
        _ => {}
    }
    if t == "~" {
        return Typed::Place(home.into());
    }
    if let Some(rest) = t.strip_prefix("~/") {
        return Typed::Place(format!("{home}/{rest}"));
    }
    if t.starts_with('/') || t.contains("://") {
        return Typed::Place(t.into());
    }
    // (a name: in the folder shown, as a terminal's cd)
    match here {
        Some(h) => Typed::Place(format!("{}/{t}", h.trim_end_matches('/'))),
        None => Typed::Place(format!("{home}/{t}")),
    }
}

/// A folder's path as the address bar's buttons: (its name, its path), from home's or the root's
pub fn crumbs(path: &str, home: &str) -> Vec<(String, String)> {
    let (mut out, rest) = match path.strip_prefix(home) {
        Some(r) if r.is_empty() || r.starts_with('/') => (vec![("Home".to_string(), home.to_string())], r),
        _ => (vec![("Computer".to_string(), "/".to_string())], path),
    };
    let mut at = out[0].1.trim_end_matches('/').to_string();
    for part in rest.split('/').filter(|p| !p.is_empty()) {
        at = format!("{at}/{part}");
        out.push((part.to_string(), at.clone()));
    }
    out
}

/// "1 item", "3 items"
pub fn items(n: usize) -> String {
    if n == 1 { "1 item".into() } else { format!("{n} items") }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_as_windows_picks_them() {
        assert_eq!(split_ext("photo.JPG"), ("photo", ".JPG"));
        assert_eq!(split_ext("backup.tar.gz"), ("backup", ".tar.gz"));
        assert_eq!(split_ext(".bashrc"), (".bashrc", ""));
        assert_eq!(split_ext("notes"), ("notes", ""));
        let taken = |n: &str| ["New folder", "New folder (2)", "a.txt", "a - Copy.txt", "v1.0"].contains(&n);
        assert_eq!(unique("New folder", true, taken), "New folder (3)");
        assert_eq!(unique("b.txt", false, taken), "b.txt");
        assert_eq!(copy_name("a.txt", false, taken), "a - Copy (2).txt");
        assert_eq!(copy_name("v1.0", true, taken), "v1.0 - Copy");
        assert_eq!(unique("a.txt", false, taken), "a (2).txt");
        assert!(bad_name(" ").is_some() && bad_name("a/b").is_some() && bad_name("..").is_some() && bad_name("ok").is_none());
    }

    #[test]
    fn the_clipboard_and_search() {
        let uris = vec!["file:///a%20b".to_string(), "file:///c".to_string()];
        assert_eq!(parse_copied(&copied_files(true, &uris)), Some((true, uris.clone())));
        assert_eq!(parse_copied("copy\r\nfile:///x\r\n"), Some((false, vec!["file:///x".into()])));
        assert_eq!(parse_copied("file:///x"), None);
        assert_eq!(parse_uri_list("# c\r\nfile:///a\r\n\r\nfile:///b\r\n"), ["file:///a", "file:///b"]);
        let w = words("Tax  2024");
        assert!(matches(&w, "TAX return 2024.pdf") && !matches(&w, "tax 2023.pdf"));
        assert!(matches(&words("*.pdf"), "Report.PDF") && !matches(&words("*.pdf"), "pdf notes.txt"));
        assert!(matches(&words("img_??.jpg"), "IMG_01.jpg") && !matches(&words("img_??.jpg"), "IMG_001.jpg"));
    }

    #[test]
    fn the_address_bar() {
        let h = "/home/u";
        assert_eq!(typed("", h, None), Typed::Home);
        assert_eq!(typed("This PC", h, None), Typed::ThisPc);
        assert_eq!(typed("Recycle Bin", h, None), Typed::Place("trash:///".into()));
        assert_eq!(typed("~/Music", h, None), Typed::Place("/home/u/Music".into()));
        assert_eq!(typed("sftp://pi@host/", h, None), Typed::Place("sftp://pi@host/".into()));
        assert_eq!(typed("sub dir", h, Some("/tmp/")), Typed::Place("/tmp/sub dir".into()));
        let c = crumbs("/home/u/Documents/Tax", h);
        assert_eq!(c, [("Home".into(), "/home/u".into()), ("Documents".into(), "/home/u/Documents".into()), ("Tax".into(), "/home/u/Documents/Tax".into())]);
        assert_eq!(crumbs("/home/user2", h)[1], ("home".into(), "/home".into()));
        assert_eq!(crumbs("/", h), [("Computer".to_string(), "/".to_string())]);
        assert_eq!((items(1), items(0)), ("1 item".into(), "0 items".into()));
    }
}
