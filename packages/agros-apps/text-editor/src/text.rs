//! Reading and writing Text Editor's files: what counts as text, and saving without ever leaving half a file.

use std::{io, path::Path};

/// The file's text: UTF-8 as it is, else read as Latin-1 (true: it was); None: not text (a NUL in its start)
pub fn decode(bytes: &[u8]) -> Option<(String, bool)> {
    if bytes[..bytes.len().min(8192)].contains(&0) {
        return None;
    }
    match std::str::from_utf8(bytes) {
        Ok(s) => Some((s.to_string(), false)),
        Err(_) => Some((bytes.iter().map(|b| *b as char).collect(), true)),
    }
}

/// `text` written beside the file, then moved over it: the old one whole until the new one is; its permissions kept
pub fn write(path: &Path, text: &str) -> io::Result<()> {
    let dir = path.parent().filter(|d| !d.as_os_str().is_empty()).unwrap_or(Path::new("."));
    let name = path.file_name().ok_or_else(|| io::Error::other("no file name"))?;
    let tmp = dir.join(format!(".{}.agros-save", name.to_string_lossy()));
    std::fs::write(&tmp, text)?;
    if let Ok(m) = std::fs::metadata(path) {
        let _ = std::fs::set_permissions(&tmp, m.permissions());
    }
    std::fs::rename(&tmp, path).inspect_err(|_| {
        let _ = std::fs::remove_file(&tmp);
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn text_is_told_from_binary_and_latin1_read() {
        assert_eq!(decode("olá".as_bytes()), Some(("olá".into(), false)));
        assert_eq!(decode(&[b'o', b'l', 0xe1]), Some(("olá".into(), true)));
        assert_eq!(decode(&[0x7f, b'E', b'L', b'F', 0, 1]), None);
    }

    #[test]
    fn saving_replaces_the_file_whole_and_keeps_its_permissions() {
        let dir = std::env::temp_dir().join(format!("agros-text-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let f = dir.join("run.sh");
        std::fs::write(&f, "old").unwrap();
        std::fs::set_permissions(&f, std::fs::Permissions::from_mode(0o755)).unwrap();
        write(&f, "#!/bin/sh\necho new\n").unwrap();
        assert_eq!(std::fs::read_to_string(&f).unwrap(), "#!/bin/sh\necho new\n");
        assert_eq!(std::fs::metadata(&f).unwrap().permissions().mode() & 0o777, 0o755);
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1);
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
