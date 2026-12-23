//! An alarm or the timer ringing (`agros-clocks --ring <alarm's id | timer>`, from its systemd timer): the alarm
//! sound over and over, and a notification with Stop and Snooze, until one is picked or 5 minutes pass. A
//! notification, not a window: it never takes the focus (a window opening over a fullscreen game knocked it out).

use crate::store;
use std::{
    io::Read,
    process::{Command, Stdio},
    time::{Duration, Instant},
};

const SOUND: &str = "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga";
const RING_FOR: Duration = Duration::from_secs(300);
const SNOOZE_SECS: i64 = 600;

pub fn ring(what: &str, snoozed: bool) {
    let (title, body) = if what == "timer" {
        store::timer_done();
        ("Time's up".to_string(), "Timer".to_string())
    } else {
        let mut s = store::load();
        // (an alarm since deleted or turned off, whose unit was still there: nothing; snoozed, it rings off or on)
        let Some(a) = s.alarms.iter_mut().find(|a| a.id == what && (a.on || snoozed)) else { return };
        let body = format!("{:02}:{:02}", a.hour, a.minute);
        let title = if a.name.is_empty() { "Alarm".to_string() } else { a.name.clone() };
        // (once: off now, as it rings)
        if a.days.is_empty() && a.on {
            a.on = false;
            store::save(&s);
            store::sync(&s);
        }
        (title, body)
    };
    let Ok(mut note) = Command::new("notify-send")
        .args(["--app-name=Clocks", "--icon=org.gnome.clocks", "--urgency=critical"])
        .args(["--action=stop=Stop", &format!("--action=snooze=Snooze {} min", SNOOZE_SECS / 60)])
        .args([&title, &body])
        .stdout(Stdio::piped())
        .spawn()
    else {
        return;
    };
    let start = Instant::now();
    let mut sound: Option<std::process::Child> = None;
    while matches!(note.try_wait(), Ok(None)) && start.elapsed() < RING_FOR {
        if sound.as_mut().is_none_or(|s| !matches!(s.try_wait(), Ok(None))) {
            sound = Command::new("pw-play").arg(SOUND).spawn().ok();
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    if let Some(mut s) = sound {
        let _ = s.kill();
        let _ = s.wait();
    }
    // (5 minutes with no answer: the notification left, the sound stopped)
    if matches!(note.try_wait(), Ok(None)) {
        let _ = note.kill();
    }
    let mut picked = String::new();
    if let Some(mut out) = note.stdout.take() {
        let _ = out.read_to_string(&mut picked);
    }
    let _ = note.wait();
    if picked.trim() == "snooze" {
        // (the timer's snooze is the timer's: Reset stops it too)
        let prefix = if what == "timer" { "agros-clocks-timer" } else { "agros-clocks-snooze" };
        store::ring_in(what, SNOOZE_SECS, prefix, true);
    }
}
