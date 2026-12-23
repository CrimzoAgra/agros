//! The places File Explorer lists (the side bar, Home and This PC): your folders (Desktop, Downloads, Documents,
//! Pictures, Music, Videos, XDG's), the folders pinned to Quick access (GTK's bookmarks, ~/.config/gtk-3.0/bookmarks:
//! the same pins Thunar and every file chooser show), and the drives: the system's, then GIO's volumes and mounts
//! (USB drives, other partitions, phones), each with its size and free space once mounted.

use gtk::{gio, glib, prelude::*};
use std::path::PathBuf;

/// Your folders: their name, icon (Material Symbols) and folder
pub fn folders() -> Vec<(String, &'static str, gio::File)> {
    use glib::UserDirectory as U;
    let home = glib::home_dir();
    [(U::Desktop, "desktop_windows"), (U::Downloads, "download"), (U::Documents, "description"), (U::Pictures, "image"), (U::Music, "music_note"), (U::Videos, "movie")]
        .into_iter()
        .filter_map(|(d, icon)| {
            let p = glib::user_special_dir(d).filter(|p| *p != home && p.is_dir())?;
            Some((p.file_name()?.to_string_lossy().into_owned(), icon, gio::File::for_path(p)))
        })
        .collect()
}

fn bookmarks_file() -> PathBuf {
    glib::user_config_dir().join("gtk-3.0/bookmarks")
}

/// GTK's bookmarks: each line a URI, then its label if it has one
pub fn parse_bookmarks(text: &str) -> Vec<(String, Option<String>)> {
    text.lines()
        .filter(|l| !l.trim().is_empty())
        .map(|l| match l.split_once(' ') {
            Some((u, label)) if !label.trim().is_empty() => (u.to_string(), Some(label.trim().to_string())),
            _ => (l.trim().to_string(), None),
        })
        .collect()
}

/// A bookmark's URI and a folder the same place? Compared as files, not text: GTK writes `@` as `%40`, GIO doesn't
fn same(uri: &str, f: &gio::File) -> bool {
    gio::File::for_uri(uri).equal(f)
}

/// The pinned folders: their name and folder (a pin your folders already list left out)
pub fn pinned() -> Vec<(String, gio::File)> {
    let mine: Vec<gio::File> = folders().into_iter().map(|f| f.2).collect();
    parse_bookmarks(&std::fs::read_to_string(bookmarks_file()).unwrap_or_default())
        .into_iter()
        .filter(|(u, _)| !mine.iter().any(|f| same(u, f)))
        .map(|(u, label)| {
            let f = gio::File::for_uri(&u);
            let name = label.unwrap_or_else(|| f.basename().map(|b| b.to_string_lossy().into_owned()).unwrap_or(u));
            (name, f)
        })
        .collect()
}

pub fn is_pinned(f: &gio::File) -> bool {
    parse_bookmarks(&std::fs::read_to_string(bookmarks_file()).unwrap_or_default()).iter().any(|(b, _)| same(b, f))
}

/// Pinned to Quick access, or unpinned (the other bookmarks kept as they were)
pub fn set_pinned(f: &gio::File, pin: bool) -> std::io::Result<()> {
    let path = bookmarks_file();
    let text = std::fs::read_to_string(&path).unwrap_or_default();
    let u = f.uri().to_string();
    let mut lines: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty() && !same(l.split(' ').next().unwrap_or(""), f)).collect();
    if pin {
        lines.push(&u);
    }
    if let Some(d) = path.parent() {
        std::fs::create_dir_all(d)?;
    }
    std::fs::write(&path, lines.iter().map(|l| format!("{l}\n")).collect::<String>())
}

/// A drive: its name, icon, where it's mounted (None: not yet), its volume (to mount it) and mount (to eject it)
pub struct Drive {
    pub name: String,
    pub icon: &'static str,
    pub root: Option<gio::File>,
    pub volume: Option<gio::Volume>,
    pub mount: Option<gio::Mount>,
}

impl Drive {
    pub fn can_eject(&self) -> bool {
        self.mount.as_ref().is_some_and(|m| m.can_eject() || m.can_unmount())
    }
}

fn icon_for(m: Option<&gio::Mount>, v: Option<&gio::Volume>) -> &'static str {
    let uri = m.map(|m| m.root().uri().to_string()).unwrap_or_default();
    let removable = v.and_then(|v| v.drive()).is_some_and(|d| d.is_removable() || d.can_eject());
    if uri.starts_with("mtp://") || uri.starts_with("gphoto2://") {
        "smartphone"
    } else if removable {
        "usb"
    } else {
        "hard_drive"
    }
}

/// The system's drive, then every volume and mount GIO shows
pub fn drives() -> Vec<Drive> {
    let mut out = vec![Drive { name: "Local Disk (/)".into(), icon: "hard_drive", root: Some(gio::File::for_path("/")), volume: None, mount: None }];
    let vm = gio::VolumeMonitor::get();
    for v in vm.volumes() {
        let m = v.get_mount();
        out.push(Drive { name: v.name().to_string(), icon: icon_for(m.as_ref(), Some(&v)), root: m.as_ref().map(|m| m.root()), volume: Some(v), mount: m });
    }
    for m in vm.mounts() {
        if m.volume().is_none() && !m.is_shadowed() {
            out.push(Drive { name: m.name().to_string(), icon: icon_for(Some(&m), None), root: Some(m.root()), volume: None, mount: Some(m) });
        }
    }
    out
}

/// A mounted drive's size and free space (bytes), as GIO reads them
pub async fn usage(root: &gio::File) -> Option<(u64, u64)> {
    let i = root.query_filesystem_info_future("filesystem::size,filesystem::free", glib::Priority::DEFAULT).await.ok()?;
    let size = i.attribute_uint64("filesystem::size");
    (size > 0).then(|| (size, i.attribute_uint64("filesystem::free")))
}

#[cfg(test)]
mod tests {
    #[test]
    fn bookmarks_read_as_gtk_writes_them() {
        let b = super::parse_bookmarks("file:///home/u/Projects\nfile:///mnt/data Data disk\n\nsftp://pi@host/ \n");
        assert_eq!(b[0], ("file:///home/u/Projects".into(), None));
        assert_eq!(b[1], ("file:///mnt/data".into(), Some("Data disk".into())));
        assert_eq!(b[2], ("sftp://pi@host/".into(), None));
    }

    #[test]
    fn a_pin_found_however_its_uri_is_escaped() {
        // (GTK's file chooser writes @ as %40, GIO's uri() doesn't: the same folder, so pinned and unpinnable)
        let f = gtk::gio::File::for_path("/run/media/u/Games/@games/Mods dir");
        assert!(super::same("file:///run/media/u/Games/%40games/Mods%20dir", &f));
        assert!(!super::same("file:///run/media/u/Games/%40games/Other", &f));
    }
}
