//! The journal as System Logs reads it: journalctl's arguments for what's shown (a kind, a boot, a search), its JSON
//! lines as entries, and its list of boots.

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Show {
    Important,
    All,
    Apps,
    System,
    Kernel,
    Security,
}
/// The kinds, as the menu names them (GNOME Logs' categories)
pub const SHOWS: [(Show, &str); 6] = [
    (Show::Important, "Important"),
    (Show::All, "All"),
    (Show::Apps, "Apps"),
    (Show::System, "System"),
    (Show::Kernel, "Kernel and hardware"),
    (Show::Security, "Security"),
];

/// journalctl's arguments: the newest `count` entries first, of one boot (None: this one), of a kind, matching `search`
/// (its words as typed, any case)
pub fn args(show: Show, boot: Option<&str>, search: &str, count: usize) -> Vec<String> {
    let mut a: Vec<String> = ["--no-pager", "--output=json", "--reverse"].map(String::from).into();
    a.push(format!("--lines={count}"));
    a.push(format!("--boot={}", boot.unwrap_or("0")));
    match show {
        Show::Important => a.push("--priority=err".into()),
        Show::All => {}
        Show::Apps => a.push("--user".into()),
        Show::System => a.push("--system".into()),
        Show::Kernel => a.push("_TRANSPORT=kernel".into()),
        // (auth and authpriv: logins, sudo, polkit, ssh)
        Show::Security => a.extend(["SYSLOG_FACILITY=4".into(), "SYSLOG_FACILITY=10".into()]),
    }
    let search = search.trim();
    if !search.is_empty() {
        a.push(format!("--grep={}", regex_escape(search)));
        a.push("--case-sensitive=false".into());
    }
    a
}

/// The text as a regular expression that matches it as it is
fn regex_escape(s: &str) -> String {
    let mut out = String::new();
    for c in s.chars() {
        if "\\.^$|?*+()[]{}".contains(c) {
            out.push('\\');
        }
        out.push(c);
    }
    out
}

#[derive(Clone, Debug, PartialEq)]
pub struct Entry {
    /// Microseconds since 1970
    pub time: i64,
    /// 0 (emergency) to 7 (debug)
    pub priority: u8,
    pub message: String,
    pub process: String,
    pub pid: String,
    pub unit: String,
}

pub const PRIORITIES: [&str; 8] = ["Emergency", "Alert", "Critical", "Error", "Warning", "Notice", "Info", "Debug"];

/// A field as text: journalctl writes one that isn't UTF-8 as an array of its bytes
fn text(v: &serde_json::Value) -> Option<String> {
    match v {
        serde_json::Value::String(s) => Some(s.clone()),
        serde_json::Value::Array(b) => {
            Some(String::from_utf8_lossy(&b.iter().filter_map(|x| x.as_u64().map(|x| x as u8)).collect::<Vec<_>>()).into_owned())
        }
        _ => None,
    }
}

/// One of journalctl's JSON lines as an entry (None: not one)
pub fn parse(line: &str) -> Option<Entry> {
    let v: serde_json::Value = serde_json::from_str(line).ok()?;
    let f = |k: &str| v.get(k).and_then(text);
    Some(Entry {
        time: f("__REALTIME_TIMESTAMP")?.parse().ok()?,
        priority: f("PRIORITY").and_then(|p| p.parse().ok()).filter(|p| *p < 8).unwrap_or(6),
        message: f("MESSAGE").unwrap_or_default(),
        process: f("SYSLOG_IDENTIFIER").or_else(|| f("_COMM")).unwrap_or_default(),
        pid: f("_PID").or_else(|| f("SYSLOG_PID")).unwrap_or_default(),
        unit: f("_SYSTEMD_UNIT").or_else(|| f("_SYSTEMD_USER_UNIT")).unwrap_or_default(),
    })
}

/// journalctl --list-boots' JSON: (its id, its first and last entry's time), newest first
pub fn parse_boots(json: &str) -> Vec<(String, i64, i64)> {
    let v: serde_json::Value = serde_json::from_str(json).unwrap_or_default();
    let mut b: Vec<(i64, String, i64, i64)> = v
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|b| {
            Some((
                b["index"].as_i64()?,
                b["boot_id"].as_str().filter(|id| id.len() == 32 && id.bytes().all(|c| c.is_ascii_hexdigit()))?.to_string(),
                b["first_entry"].as_i64().unwrap_or(0),
                b["last_entry"].as_i64().unwrap_or(0),
            ))
        })
        .collect();
    b.sort_by_key(|x| -x.0);
    b.into_iter().map(|(_, id, first, last)| (id, first, last)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_shown_becomes_journalctl_arguments() {
        let a = args(Show::Important, None, "", 500);
        assert_eq!(a, ["--no-pager", "--output=json", "--reverse", "--lines=500", "--boot=0", "--priority=err"]);
        let b = args(Show::Security, Some("abc"), " sudo (x) ", 10);
        assert!(b.contains(&"--boot=abc".into()) && b.contains(&"SYSLOG_FACILITY=10".into()));
        assert!(b.contains(&"--grep=sudo \\(x\\)".into()) && b.contains(&"--case-sensitive=false".into()));
    }

    #[test]
    fn reads_entries_and_boots() {
        let e = parse(r#"{"__REALTIME_TIMESTAMP":"1797944221152936","PRIORITY":"3","MESSAGE":[104,105,255],"_COMM":"x","_PID":"7","_SYSTEMD_USER_UNIT":"a.service"}"#).unwrap();
        assert_eq!((e.time, e.priority, e.message.as_str(), e.process.as_str(), e.unit.as_str()), (1797944221152936, 3, "hi\u{fffd}", "x", "a.service"));
        assert!(parse("{}").is_none() && parse("not json").is_none());
        let boots = parse_boots(r#"[{"index":-1,"boot_id":"a0b6c824788f477a834d67d6afbcec38","first_entry":1,"last_entry":2},
            {"index":0,"boot_id":"90e6fbdcd20343a5831d75ee655a9107","first_entry":3,"last_entry":4},{"index":-2,"boot_id":"bad"}]"#);
        assert_eq!(boots.len(), 2);
        assert_eq!(boots[0], ("90e6fbdcd20343a5831d75ee655a9107".into(), 3, 4));
    }
}
