//! What Clocks keeps: the world clocks' zones and the alarms (~/.config/agros/clocks.json), each alarm as a systemd
//! user timer (so it rings with the app closed, and after a restart), and the timer's state
//! (~/.local/state/agros/clocks-timer). Ringing is `agros-clocks --ring <alarm's id | timer>` (ring.rs).

use gtk::glib;
use std::{path::PathBuf, process::Command};

#[derive(Clone, Debug, PartialEq)]
pub struct Alarm {
    /// Letters and digits only: it names the alarm's unit files and goes on their command line
    pub id: String,
    pub hour: u32,
    pub minute: u32,
    /// The days it rings, 1 (Monday) to 7 (Sunday); none: once, then it turns itself off
    pub days: Vec<u32>,
    pub name: String,
    pub on: bool,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Store {
    /// The world clocks, as time zone ids ("Asia/Tokyo")
    pub zones: Vec<String>,
    pub alarms: Vec<Alarm>,
}

pub const DAYS: [&str; 7] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 32 && id.bytes().all(|b| b.is_ascii_alphanumeric())
}

impl Store {
    /// The file's store; anything it can't read is left out (a broken file: an empty store)
    pub fn parse(text: &str) -> Store {
        let Ok(v) = serde_json::from_str::<serde_json::Value>(text) else { return Store::default() };
        let zones = v["zones"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|z| z.as_str())
            .filter(|z| glib::TimeZone::from_identifier(Some(z)).is_some())
            .map(str::to_string)
            .collect();
        let alarms = v["alarms"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| {
                let id = a["id"].as_str().filter(|id| valid_id(id))?.to_string();
                let hour = a["hour"].as_u64().filter(|h| *h < 24)? as u32;
                let minute = a["minute"].as_u64().filter(|m| *m < 60)? as u32;
                let mut days: Vec<u32> = a["days"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(|d| d.as_u64())
                    .filter(|d| (1..=7).contains(d))
                    .map(|d| d as u32)
                    .collect();
                days.sort();
                days.dedup();
                let name = a["name"].as_str().unwrap_or("").to_string();
                Some(Alarm { id, hour, minute, days, name, on: a["on"].as_bool().unwrap_or(true) })
            })
            .collect();
        Store { zones, alarms }
    }

    pub fn json(&self) -> String {
        let alarms: Vec<_> = self
            .alarms
            .iter()
            .map(|a| {
                serde_json::json!({ "id": a.id, "hour": a.hour, "minute": a.minute, "days": a.days, "name": a.name, "on": a.on })
            })
            .collect();
        serde_json::to_string_pretty(&serde_json::json!({ "zones": self.zones, "alarms": alarms })).unwrap_or_default()
    }

    /// A new alarm's id: unused, from the time (unique enough: two made in the same millisecond get a suffix)
    pub fn new_id(&self) -> String {
        let base = format!("a{}", glib::real_time() / 1000);
        let mut id = base.clone();
        let mut n = 0;
        while self.alarms.iter().any(|a| a.id == id) {
            n += 1;
            id = format!("{base}x{n}");
        }
        id
    }
}

fn config_file() -> PathBuf {
    glib::user_config_dir().join("agros/clocks.json")
}
pub fn load() -> Store {
    std::fs::read_to_string(config_file()).map(|t| Store::parse(&t)).unwrap_or_default()
}
/// Written whole, then moved over the old: never half a file
pub fn save(store: &Store) {
    write_atomic(&config_file(), &store.json());
}
fn write_atomic(f: &std::path::Path, text: &str) {
    if let Some(d) = f.parent() {
        let _ = std::fs::create_dir_all(d);
    }
    let tmp = f.with_extension("new");
    if std::fs::write(&tmp, text).is_ok() {
        let _ = std::fs::rename(&tmp, f);
    }
}

/// "Once", "Every day", "Weekdays", "Weekends" or the days' names
pub fn days_text(days: &[u32]) -> String {
    match days {
        [] => "Once".into(),
        [1, 2, 3, 4, 5, 6, 7] => "Every day".into(),
        [1, 2, 3, 4, 5] => "Weekdays".into(),
        [6, 7] => "Weekends".into(),
        _ => days.iter().map(|d| DAYS[*d as usize - 1]).collect::<Vec<_>>().join(", "),
    }
}

/// When the alarm's timer goes off, as systemd's OnCalendar says it
pub fn on_calendar(a: &Alarm) -> String {
    let days = a.days.iter().map(|d| DAYS[*d as usize - 1]).collect::<Vec<_>>().join(",");
    let time = format!("*-*-* {:02}:{:02}:00", a.hour, a.minute);
    if days.is_empty() { time } else { format!("{days} {time}") }
}

pub fn unit(id: &str) -> String {
    format!("agros-alarm-{id}")
}
/// The alarm's timer and service. AccuracySec: on the minute, not systemd's default minute late. Not WakeSystem: a
/// suspended PC rings as it wakes (systemd fires the timers that came due meanwhile)
pub fn unit_files(a: &Alarm) -> (String, String) {
    let what = if a.name.is_empty() { "Alarm".to_string() } else { a.name.replace(['\n', '\r', '%'], " ") };
    let timer = format!(
        "# Clocks' alarm (agros-clocks): written by the app, from ~/.config/agros/clocks.json\n\
         [Unit]\nDescription={what} at {:02}:{:02} (Clocks)\n\n\
         [Timer]\nOnCalendar={}\nAccuracySec=1s\n\n\
         [Install]\nWantedBy=timers.target\n",
        a.hour,
        a.minute,
        on_calendar(a)
    );
    // (through env: the agros-clocks on PATH, the package's or a local one)
    let service = format!(
        "# Clocks' alarm ringing (agros-clocks): written by the app\n\
         [Unit]\nDescription={what} (Clocks)\n\n\
         [Service]\nType=simple\nExecStart=/usr/bin/env agros-clocks --ring {}\n",
        a.id
    );
    (timer, service)
}

fn unit_dir() -> PathBuf {
    glib::user_config_dir().join("systemd/user")
}

/// The alarms' timers made to match the store: each one on written, enabled and started again (its time may have
/// changed); every other agros-alarm-* unit stopped, disabled and removed
pub fn sync(store: &Store) {
    let dir = unit_dir();
    let _ = std::fs::create_dir_all(&dir);
    let on: Vec<&Alarm> = store.alarms.iter().filter(|a| a.on).collect();
    let keep: Vec<String> = on.iter().map(|a| unit(&a.id)).collect();
    let stale: Vec<String> = std::fs::read_dir(&dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| e.file_name().to_str().map(str::to_string))
        .filter_map(|n| n.strip_prefix("agros-alarm-").and_then(|r| r.strip_suffix(".timer")).map(unit))
        .filter(|u| !keep.contains(u))
        .collect();
    let systemctl = |args: &[&str], units: &[String]| {
        if !units.is_empty() || args == ["daemon-reload"] {
            let _ = Command::new("systemctl").arg("--user").args(args).args(units).status();
        }
    };
    let timers = |units: &[String]| units.iter().map(|u| format!("{u}.timer")).collect::<Vec<_>>();
    systemctl(&["disable", "--now"], &timers(&stale));
    for u in &stale {
        let _ = std::fs::remove_file(dir.join(format!("{u}.timer")));
        let _ = std::fs::remove_file(dir.join(format!("{u}.service")));
    }
    for a in &on {
        let (timer, service) = unit_files(a);
        write_atomic(&dir.join(format!("{}.timer", unit(&a.id))), &timer);
        write_atomic(&dir.join(format!("{}.service", unit(&a.id))), &service);
    }
    systemctl(&["daemon-reload"], &[]);
    systemctl(&["enable"], &timers(&keep));
    systemctl(&["restart"], &timers(&keep));
}

/// The timer: idle, counting down to a moment (microseconds, wall clock), or paused with some left
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Timer {
    Idle,
    Running { end: i64 },
    Paused { left: i64 },
}

fn timer_file() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| glib::home_dir().join(".local/state"))
        .join("agros/clocks-timer")
}
impl Timer {
    pub fn parse(text: &str) -> Timer {
        let mut w = text.split_whitespace();
        match (w.next(), w.next().and_then(|n| n.parse::<i64>().ok())) {
            (Some("running"), Some(end)) => Timer::Running { end },
            (Some("paused"), Some(left)) if left > 0 => Timer::Paused { left },
            _ => Timer::Idle,
        }
    }
    pub fn load() -> Timer {
        std::fs::read_to_string(timer_file()).map(|t| Timer::parse(&t)).unwrap_or(Timer::Idle)
    }
    fn save(self) {
        match self {
            Timer::Idle => {
                let _ = std::fs::remove_file(timer_file());
            }
            Timer::Running { end } => write_atomic(&timer_file(), &format!("running {end}\n")),
            Timer::Paused { left } => write_atomic(&timer_file(), &format!("paused {left}\n")),
        }
    }
    /// Microseconds left now
    pub fn left(self) -> i64 {
        match self {
            Timer::Idle => 0,
            Timer::Running { end } => (end - glib::real_time()).max(0),
            Timer::Paused { left } => left,
        }
    }
}

/// Every timer unit Clocks started (the timer's and snoozes'), as systemctl's patterns
const TIMER_UNITS: &str = "agros-clocks-timer-*.timer";

/// Rings `what` (an alarm's id, or "timer") in `secs` seconds, the app open or not; a snooze rings even an alarm that
/// has turned itself off (a once one, off as it first rang)
pub fn ring_in(what: &str, secs: i64, unit_prefix: &str, snooze: bool) {
    let _ = Command::new("systemd-run")
        .args(["--user", "--collect", "--quiet"])
        .arg(format!("--unit={unit_prefix}-{}", glib::real_time()))
        .arg(format!("--on-active={secs}s"))
        .args(["--timer-property=AccuracySec=100ms", "--description=Clocks", "/usr/bin/env", "agros-clocks", "--ring", what])
        .args(snooze.then_some("--snoozed"))
        .status();
}
pub fn timer_start(micros: i64) {
    timer_stop_units();
    Timer::Running { end: glib::real_time() + micros }.save();
    ring_in("timer", (micros + 999_999) / 1_000_000, "agros-clocks-timer", false);
}
pub fn timer_pause() {
    let left = Timer::load().left();
    timer_stop_units();
    Timer::Paused { left }.save();
}
pub fn timer_reset() {
    timer_stop_units();
    Timer::Idle.save();
}
/// The timer done (it rang): nothing left to show
pub fn timer_done() {
    Timer::Idle.save();
}
fn timer_stop_units() {
    let _ = Command::new("systemctl").args(["--user", "stop", TIMER_UNITS]).status();
}

/// The world clocks' choices: the system's time zones (zone1970.tab), as (id, its city's name)
pub fn all_zones() -> Vec<(String, String)> {
    let text = std::fs::read_to_string("/usr/share/zoneinfo/zone1970.tab").unwrap_or_default();
    let mut z: Vec<(String, String)> = text
        .lines()
        .filter(|l| !l.starts_with('#'))
        .filter_map(|l| l.split('\t').nth(2))
        .map(|id| (id.to_string(), city(id)))
        .collect();
    z.sort_by(|a, b| a.1.cmp(&b.1));
    z
}
/// A zone's city: its last part, spaced ("America/Argentina/Buenos_Aires": "Buenos Aires")
pub fn city(id: &str) -> String {
    id.rsplit('/').next().unwrap_or(id).replace('_', " ")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_store_reads_back_and_drops_what_it_cannot_use() {
        let s = Store {
            zones: vec!["Asia/Tokyo".into()],
            alarms: vec![Alarm { id: "a1".into(), hour: 7, minute: 5, days: vec![1, 2, 3, 4, 5], name: "Work".into(), on: true }],
        };
        assert_eq!(Store::parse(&s.json()), s);
        let bad = r#"{"zones":["Asia/Tokyo","Nowhere/Land"],"alarms":[{"id":"x;rm","hour":7,"minute":0},
            {"id":"b2","hour":25,"minute":0},{"id":"c3","hour":6,"minute":30,"days":[9,2,2]}]}"#;
        let p = Store::parse(bad);
        assert_eq!(p.zones, vec!["Asia/Tokyo"]);
        assert_eq!(p.alarms.len(), 1);
        assert_eq!(p.alarms[0].days, vec![2]);
        assert_eq!(Store::parse("{"), Store::default());
    }

    #[test]
    fn alarms_become_systemd_calendar_times() {
        let mut a = Alarm { id: "a1".into(), hour: 7, minute: 5, days: vec![], name: String::new(), on: true };
        assert_eq!(on_calendar(&a), "*-*-* 07:05:00");
        a.days = vec![1, 3, 5];
        assert_eq!(on_calendar(&a), "Mon,Wed,Fri *-*-* 07:05:00");
        assert_eq!(days_text(&a.days), "Mon, Wed, Fri");
        assert_eq!(days_text(&[1, 2, 3, 4, 5]), "Weekdays");
        assert_eq!(days_text(&[]), "Once");
        a.name = "Gym\n%h".into();
        let (timer, service) = unit_files(&a);
        assert!(timer.contains("OnCalendar=Mon,Wed,Fri *-*-* 07:05:00\n"));
        assert!(timer.contains("Description=Gym  h at 07:05 (Clocks)\n"));
        assert!(service.contains("ExecStart=/usr/bin/env agros-clocks --ring a1\n"));
    }

    #[test]
    fn the_timer_state_reads_back() {
        assert_eq!(Timer::parse("running 123"), Timer::Running { end: 123 });
        assert_eq!(Timer::parse("paused 5000000"), Timer::Paused { left: 5_000_000 });
        assert_eq!(Timer::parse("paused 0"), Timer::Idle);
        assert_eq!(Timer::parse("junk"), Timer::Idle);
        assert_eq!(city("America/Argentina/Buenos_Aires"), "Buenos Aires");
    }
}
