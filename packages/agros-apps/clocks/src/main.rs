//! Clocks: AgrOS's clocks (in GNOME Clocks' place) in Caelestia's style. World: the time here and in the places you
//! add (the system's time zones, no network). Alarms: each a systemd user timer, ringing with the app closed (store.rs,
//! ring.rs). Stopwatch, with laps. Timer: it rings with the app closed too. 12 or 24 hours as Caelestia's clock is set.
//! A portrait window, floating at its own size (apps.lua), as Calculator's.

mod ring;
mod store;

use gtk::{glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
    time::{Duration, Instant},
};
use store::{Alarm, Store, Timer};

const APP_ID: &str = "org.agros.Clocks";
const PAGES: [&str; 4] = ["World", "Alarms", "Stopwatch", "Timer"];

fn main() -> glib::ExitCode {
    // agros-clocks --ring <alarm's id | timer> [--snoozed]: ringing, from its timer (no window)
    let args: Vec<String> = std::env::args().collect();
    if args.get(1).map(String::as_str) == Some("--ring") {
        if let Some(what) = args.get(2) {
            ring::ring(what, args.get(3).map(String::as_str) == Some("--snoozed"));
        }
        return glib::ExitCode::SUCCESS;
    }
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|app| {
        agros_theme::install();
        app.set_accels_for_action("window.close", &["<Control>w", "<Control>q"]);
    });
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => window(app).present(),
    });
    app.run()
}

/// Caelestia's clock: 12 hours where it says so, or where it says Auto and the language's time does
fn twelve_hour() -> bool {
    let shell = std::fs::read_to_string(glib::user_config_dir().join("caelestia/shell.json")).unwrap_or_default();
    let v: serde_json::Value = serde_json::from_str(&shell).unwrap_or_default();
    match v.pointer("/services/clockFormat").and_then(|f| f.as_str()) {
        Some("TwelveHour") => true,
        Some("TwentyFourHour") => false,
        // (Auto: 13:00 in the language's own time, written with 13 or not)
        _ => glib::DateTime::from_local(2000, 1, 1, 13, 0, 0.0)
            .and_then(|t| t.format("%X"))
            .is_ok_and(|s| !s.contains("13")),
    }
}
fn clock(t: &glib::DateTime, twelve: bool, seconds: bool) -> String {
    let f = match (twelve, seconds) {
        (true, true) => "%l:%M:%S %p",
        (true, false) => "%l:%M %p",
        (false, true) => "%H:%M:%S",
        (false, false) => "%H:%M",
    };
    t.format(f).map(|s| s.trim().to_string()).unwrap_or_default()
}
fn alarm_time(a: &Alarm, twelve: bool) -> String {
    glib::DateTime::from_local(2000, 1, 1, a.hour as i32, a.minute as i32, 0.0)
        .map(|t| clock(&t, twelve, false))
        .unwrap_or_default()
}
/// "Today, 8 h ahead": a place's day and how far its clock is from here
fn relation(there: &glib::DateTime, here: &glib::DateTime) -> String {
    let (a, b) = (there.ymd(), here.ymd());
    let day = if a == b {
        "Today"
    } else if a > b {
        "Tomorrow"
    } else {
        "Yesterday"
    };
    let mins = (there.utc_offset().as_seconds() - here.utc_offset().as_seconds()) / 60;
    if mins == 0 {
        return format!("{day}, same time");
    }
    let (h, m) = (mins.abs() / 60, mins.abs() % 60);
    let span = if m == 0 { format!("{h} h") } else { format!("{h} h {m} min") };
    format!("{day}, {span} {}", if mins > 0 { "ahead" } else { "behind" })
}
/// A span as the stopwatch shows it: minutes, seconds and hundredths (hours too past one)
fn stopwatch_text(d: Duration) -> String {
    let cs = d.as_millis() / 10;
    let (h, m, s, c) = (cs / 360_000, cs / 6000 % 60, cs / 100 % 60, cs % 100);
    if h > 0 { format!("{h}:{m:02}:{s:02}.{c:02}") } else { format!("{m:02}:{s:02}.{c:02}") }
}
/// Time left as the timer shows it (rounded up: it says 0:00 only once it's done)
fn timer_text(micros: i64) -> String {
    let s = (micros + 999_999) / 1_000_000;
    let (h, m, s) = (s / 3600, s / 60 % 60, s % 60);
    if h > 0 { format!("{h}:{m:02}:{s:02}") } else { format!("{m:02}:{s:02}") }
}

struct Ui {
    store: RefCell<Store>,
    twelve: bool,
    // World
    here_time: gtk::Label,
    here_date: gtk::Label,
    world: gtk::Box,
    world_labels: RefCell<Vec<(glib::TimeZone, gtk::Label, gtk::Label)>>,
    // Alarms
    alarms: gtk::Box,
    editor: Editor,
    // Stopwatch
    sw_label: gtk::Label,
    sw_start: Cell<Option<Instant>>,
    sw_before: Cell<Duration>,
    sw_laps: RefCell<Vec<Duration>>,
    sw_main: gtk::Button,
    sw_side: gtk::Button,
    sw_list: gtk::Box,
    // Timer
    timer_set: gtk::Box,
    timer_run: gtk::Box,
    timer_label: gtk::Label,
    timer_pause: gtk::Button,
    spins: [gtk::SpinButton; 3],
}

/// The alarm editor, a card over the alarms: its time, days, name; which alarm it edits (None: a new one)
struct Editor {
    card: gtk::Box,
    title: gtk::Label,
    hour: gtk::SpinButton,
    minute: gtk::SpinButton,
    days: Vec<gtk::ToggleButton>,
    name: gtk::Entry,
    delete: gtk::Button,
    save: gtk::Button,
    editing: RefCell<Option<String>>,
}

fn label(text: &str, classes: &[&str]) -> gtk::Label {
    let l = gtk::Label::new(Some(text));
    for c in classes {
        l.add_css_class(c);
    }
    l
}
fn button(text: &str, classes: &[&str]) -> gtk::Button {
    let b = gtk::Button::with_label(text);
    for c in classes {
        b.add_css_class(c);
    }
    b
}
fn section(text: &str) -> gtk::Label {
    let l = gtk::Label::builder().label(text).xalign(0.0).margin_top(16).build();
    l.add_css_class("section");
    l
}
fn group() -> gtk::Box {
    let g = gtk::Box::new(gtk::Orientation::Vertical, 4);
    g.add_css_class("group");
    g
}
fn row() -> gtk::Box {
    let r = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    r.add_css_class("row");
    r
}
/// A number box for the alarm's and timer's times: two digits, wrapping
fn spin(max: f64) -> gtk::SpinButton {
    let s = gtk::SpinButton::with_range(0.0, max, 1.0);
    s.set_wrap(true);
    s.set_numeric(true);
    s.set_orientation(gtk::Orientation::Vertical);
    s.add_css_class("time-spin");
    s.connect_output(|s| {
        s.set_text(&format!("{:02}", s.value() as i64));
        glib::Propagation::Stop
    });
    s
}
fn page_box() -> gtk::Box {
    gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(4).build()
}

fn window(app: &gtk::Application) -> gtk::ApplicationWindow {
    let win = gtk::ApplicationWindow::builder().application(app).title("Clocks").default_width(520).default_height(800).build();
    // (no GTK title bar: hyprbars draws the window's)
    win.set_titlebar(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));

    // The pages, switched as Calculator's modes; each one a column of Settings rows, centred in a wide window
    let stack = gtk::Stack::builder().transition_type(gtk::StackTransitionType::Crossfade).vexpand(true).build();
    let tabs = gtk::Box::builder().spacing(4).homogeneous(true).build();
    tabs.add_css_class("group");
    tabs.add_css_class("modes");

    // World
    let world_page = page_box();
    let here_time = label("", &["here-time", "mono"]);
    here_time.set_xalign(0.0);
    let here_date = label("", &["dim"]);
    here_date.set_xalign(0.0);
    let here = gtk::Box::builder().orientation(gtk::Orientation::Vertical).margin_start(8).margin_top(8).build();
    here.append(&here_time);
    here.append(&here_date);
    world_page.append(&here);
    world_page.append(&section("Other places"));
    let world = group();
    world_page.append(&world);
    let add_place = gtk::MenuButton::builder().label("Add a place").halign(gtk::Align::Start).margin_top(12).build();
    add_place.add_css_class("tonal-menu");
    let search = gtk::SearchEntry::builder().placeholder_text("A city…").build();
    let found = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).build();
    found.add_css_class("group");
    let found_scroll = gtk::ScrolledWindow::builder().child(&found).max_content_height(320).propagate_natural_height(true)
        .hscrollbar_policy(gtk::PolicyType::Never).build();
    let pop_box = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).width_request(320).build();
    pop_box.append(&search);
    pop_box.append(&found_scroll);
    add_place.set_popover(Some(&gtk::Popover::builder().child(&pop_box).build()));
    world_page.append(&add_place);

    // Alarms
    let alarm_page = page_box();
    let editor = editor();
    alarm_page.append(&editor.card);
    let alarms = group();
    alarm_page.append(&alarms);
    let add_alarm = button("Add an alarm", &["filled"]);
    add_alarm.set_halign(gtk::Align::Start);
    add_alarm.set_margin_top(12);
    alarm_page.append(&add_alarm);

    // Stopwatch
    let sw_page = page_box();
    let sw_label = label("00:00.00", &["big-time", "mono"]);
    sw_label.set_margin_top(24);
    sw_label.set_margin_bottom(16);
    let sw_main = button("Start", &["filled", "wide"]);
    let sw_side = button("Lap", &["wide"]);
    sw_side.set_sensitive(false);
    let sw_buttons = gtk::Box::builder().spacing(12).halign(gtk::Align::Center).build();
    sw_buttons.append(&sw_side);
    sw_buttons.append(&sw_main);
    let sw_list = group();
    sw_list.set_margin_top(16);
    sw_page.append(&sw_label);
    sw_page.append(&sw_buttons);
    sw_page.append(&sw_list);

    // Timer: set (hours, minutes, seconds, presets) or running (time left, pause, reset)
    let timer_page = page_box();
    let spins = [spin(23.0), spin(59.0), spin(59.0)];
    spins[1].set_value(5.0);
    let spin_row = gtk::Box::builder().spacing(8).halign(gtk::Align::Center).margin_top(24).build();
    for (i, s) in spins.iter().enumerate() {
        if i > 0 {
            spin_row.append(&label(":", &["big-time", "dim"]));
        }
        spin_row.append(s);
    }
    let presets = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).max_children_per_line(5)
        .column_spacing(8).row_spacing(8).halign(gtk::Align::Center).margin_top(16).build();
    let timer_go = button("Start", &["filled", "wide"]);
    timer_go.set_halign(gtk::Align::Center);
    timer_go.set_margin_top(16);
    let timer_set = page_box();
    timer_set.append(&spin_row);
    timer_set.append(&presets);
    timer_set.append(&timer_go);
    let timer_label = label("", &["big-time", "mono"]);
    timer_label.set_margin_top(24);
    timer_label.set_margin_bottom(16);
    let timer_pause = button("Pause", &["filled", "wide"]);
    let timer_reset = button("Reset", &["wide"]);
    let timer_buttons = gtk::Box::builder().spacing(12).halign(gtk::Align::Center).build();
    timer_buttons.append(&timer_reset);
    timer_buttons.append(&timer_pause);
    let timer_run = page_box();
    timer_run.append(&timer_label);
    timer_run.append(&timer_buttons);
    timer_page.append(&timer_set);
    timer_page.append(&timer_run);

    for (name, page) in PAGES.iter().zip([&world_page, &alarm_page, &sw_page, &timer_page]) {
        let clamp = gtk::Box::builder().orientation(gtk::Orientation::Vertical).halign(gtk::Align::Center)
            .width_request(440).build();
        clamp.append(page);
        let scroll = gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).child(&clamp).build();
        stack.add_named(&scroll, Some(name));
    }

    let ui = Rc::new(Ui {
        store: RefCell::new(store::load()),
        twelve: twelve_hour(),
        here_time,
        here_date,
        world,
        world_labels: RefCell::new(Vec::new()),
        alarms,
        editor,
        sw_label,
        sw_start: Cell::new(None),
        sw_before: Cell::new(Duration::ZERO),
        sw_laps: RefCell::new(Vec::new()),
        sw_main,
        sw_side,
        sw_list,
        timer_set,
        timer_run,
        timer_label,
        timer_pause,
        spins,
    });

    // The tabs
    let mut first: Option<gtk::ToggleButton> = None;
    for name in PAGES {
        let b = gtk::ToggleButton::builder().label(name).focusable(false).build();
        match &first {
            Some(f) => b.set_group(Some(f)),
            None => {
                b.set_active(true);
                first = Some(b.clone());
            }
        }
        b.connect_toggled(glib::clone!(#[weak] stack, move |b| {
            if b.is_active() {
                stack.set_visible_child_name(name);
            }
        }));
        tabs.append(&b);
    }

    // World: a place added from the search, kept
    let zones = Rc::new(store::all_zones());
    search.connect_search_changed(glib::clone!(#[weak] found, #[strong] zones, move |e| {
        while let Some(c) = found.first_child() {
            found.remove(&c);
        }
        let q = e.text().to_lowercase();
        if q.trim().is_empty() {
            return;
        }
        for (id, city) in zones.iter().filter(|(id, city)| city.to_lowercase().contains(q.trim()) || id.to_lowercase().contains(q.trim())).take(30) {
            let b = gtk::Box::new(gtk::Orientation::Vertical, 0);
            let c = label(city, &[]);
            c.set_xalign(0.0);
            let z = label(id, &["sub"]);
            z.set_xalign(0.0);
            b.append(&c);
            b.append(&z);
            let r = gtk::ListBoxRow::builder().child(&b).build();
            r.set_widget_name(id);
            found.append(&r);
        }
    }));
    found.connect_row_activated(glib::clone!(#[weak] ui, #[weak] search, #[weak] add_place, move |_, r| {
        let id = r.widget_name().to_string();
        {
            let mut s = ui.store.borrow_mut();
            if !s.zones.contains(&id) {
                s.zones.push(id);
            }
            store::save(&s);
        }
        search.set_text("");
        add_place.popdown();
        ui.show_world();
    }));

    // Alarms
    add_alarm.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.edit(None)));
    ui.editor.save.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.save_editor()));
    ui.editor.delete.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        if let Some(id) = ui.editor.editing.borrow_mut().take() {
            ui.store.borrow_mut().alarms.retain(|a| a.id != id);
        }
        ui.alarms_changed();
    }));

    // Stopwatch: Start / Pause / Resume; Lap while running, Reset while paused
    ui.sw_main.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        match ui.sw_start.get() {
            Some(t) => {
                ui.sw_before.set(ui.sw_before.get() + t.elapsed());
                ui.sw_start.set(None);
            }
            None => ui.sw_start.set(Some(Instant::now())),
        }
        ui.show_stopwatch();
        if ui.sw_start.get().is_some() {
            // (ticking only while it runs)
            glib::timeout_add_local(Duration::from_millis(30), glib::clone!(#[weak] ui, #[upgrade_or] glib::ControlFlow::Break, move || {
                ui.show_stopwatch();
                if ui.sw_start.get().is_some() { glib::ControlFlow::Continue } else { glib::ControlFlow::Break }
            }));
        }
    }));
    ui.sw_side.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        if ui.sw_start.get().is_some() {
            let total = ui.sw_total();
            ui.sw_laps.borrow_mut().push(total);
        } else {
            ui.sw_before.set(Duration::ZERO);
            ui.sw_laps.borrow_mut().clear();
        }
        ui.show_stopwatch();
        ui.show_laps();
    }));

    // Timer
    for (name, secs) in [("1 min", 60), ("5 min", 300), ("10 min", 600), ("15 min", 900), ("30 min", 1800)] {
        let b = button(name, &["chip"]);
        b.connect_clicked(glib::clone!(#[weak] ui, move |_| {
            ui.spins[0].set_value((secs / 3600) as f64);
            ui.spins[1].set_value((secs / 60 % 60) as f64);
            ui.spins[2].set_value((secs % 60) as f64);
        }));
        presets.insert(&b, -1);
    }
    timer_go.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        let secs: i64 = ui.spins.iter().zip([3600, 60, 1]).map(|(s, k)| s.value() as i64 * k).sum();
        if secs > 0 {
            store::timer_start(secs * 1_000_000);
            ui.show_timer();
        }
    }));
    ui.timer_pause.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        match Timer::load() {
            Timer::Running { .. } => store::timer_pause(),
            Timer::Paused { left } => store::timer_start(left),
            Timer::Idle => {}
        }
        ui.show_timer();
    }));
    timer_reset.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        store::timer_reset();
        ui.show_timer();
    }));

    // Every second: the clocks and the timer (whose ringing, in its own process, sets it back to idle)
    glib::timeout_add_seconds_local(1, glib::clone!(#[weak] ui, #[upgrade_or] glib::ControlFlow::Break, move || {
        ui.tick();
        glib::ControlFlow::Continue
    }));

    let root = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).margin_top(20).margin_bottom(20)
        .margin_start(20).margin_end(20).build();
    tabs.set_halign(gtk::Align::Center);
    tabs.set_width_request(440);
    root.append(&tabs);
    root.append(&stack);
    let page = gtk::Box::new(gtk::Orientation::Vertical, 0);
    page.add_css_class("page");
    page.append(&root);
    win.set_child(Some(&page));
    style(&win);

    ui.show_world();
    ui.show_alarms();
    ui.show_timer();
    ui.tick();
    // (the handlers above hold `ui` weakly: the window holds it, until it's destroyed)
    win.connect_destroy(move |_| {
        let _ = &ui;
    });
    win
}

fn editor() -> Editor {
    let card = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).margin_bottom(12).visible(false).build();
    card.add_css_class("card");
    card.add_css_class("editor");
    let title = label("", &["section"]);
    title.set_xalign(0.0);
    let hour = spin(23.0);
    let minute = spin(59.0);
    let time = gtk::Box::builder().spacing(8).halign(gtk::Align::Center).build();
    time.append(&hour);
    time.append(&label(":", &["big-time", "dim"]));
    time.append(&minute);
    let days_row = gtk::Box::builder().spacing(4).homogeneous(true).build();
    let days: Vec<gtk::ToggleButton> = store::DAYS
        .iter()
        .map(|d| {
            let b = gtk::ToggleButton::builder().label(&d[..1]).tooltip_text(*d).build();
            b.add_css_class("day");
            days_row.append(&b);
            b
        })
        .collect();
    let name = gtk::Entry::builder().placeholder_text("Name (optional)").build();
    let delete = button("Delete", &["flat"]);
    let cancel = button("Cancel", &[]);
    let save = button("Save", &["filled"]);
    let actions = gtk::Box::builder().spacing(8).build();
    actions.append(&delete);
    actions.append(&gtk::Box::builder().hexpand(true).build());
    actions.append(&cancel);
    actions.append(&save);
    card.append(&title);
    card.append(&time);
    card.append(&days_row);
    card.append(&name);
    card.append(&actions);
    cancel.connect_clicked(glib::clone!(#[weak] card, move |_| card.set_visible(false)));
    Editor { card, title, hour, minute, days, name, delete, save, editing: RefCell::new(None) }
}

impl Ui {
    fn tick(self: &Rc<Self>) {
        if let Ok(now) = glib::DateTime::now_local() {
            self.here_time.set_text(&clock(&now, self.twelve, true));
            self.here_date.set_text(&now.format("%A, %e %B").map(|s| s.replace("  ", " ")).unwrap_or_default());
        }
        self.tick_world();
        self.show_timer();
    }

    fn show_world(self: &Rc<Self>) {
        while let Some(c) = self.world.first_child() {
            self.world.remove(&c);
        }
        let mut labels = Vec::new();
        let zones = self.store.borrow().zones.clone();
        for id in zones {
            let Some(tz) = glib::TimeZone::from_identifier(Some(&id)) else { continue };
            let r = row();
            let words = gtk::Box::builder().orientation(gtk::Orientation::Vertical).hexpand(true).build();
            let city = label(&store::city(&id), &[]);
            city.set_xalign(0.0);
            let sub = label("", &["sub"]);
            sub.set_xalign(0.0);
            words.append(&city);
            words.append(&sub);
            let time = label("", &["place-time", "mono"]);
            let remove = button("close", &["flat", "icon", "small"]);
            remove.set_tooltip_text(Some("Remove"));
            remove.set_valign(gtk::Align::Center);
            remove.connect_clicked(glib::clone!(#[weak(rename_to = ui)] self, move |_| {
                ui.store.borrow_mut().zones.retain(|z| *z != id);
                store::save(&ui.store.borrow());
                ui.show_world();
            }));
            r.append(&words);
            r.append(&time);
            r.append(&remove);
            self.world.append(&r);
            labels.push((tz, time, sub));
        }
        if labels.is_empty() {
            let r = row();
            r.append(&label("None yet: add one below", &["sub"]));
            self.world.append(&r);
        }
        *self.world_labels.borrow_mut() = labels;
        self.tick_world();
    }
    /// Each place's time, and its day and distance from here
    fn tick_world(&self) {
        if let Ok(now) = glib::DateTime::now_local() {
            for (tz, time, sub) in self.world_labels.borrow().iter() {
                if let Ok(there) = now.to_timezone(tz) {
                    time.set_text(&clock(&there, self.twelve, false));
                    sub.set_text(&relation(&there, &now));
                }
            }
        }
    }

    fn show_alarms(self: &Rc<Self>) {
        while let Some(c) = self.alarms.first_child() {
            self.alarms.remove(&c);
        }
        let list = self.store.borrow().alarms.clone();
        for a in list {
            let r = row();
            let words = gtk::Box::builder().orientation(gtk::Orientation::Vertical).hexpand(true).build();
            let t = label(&alarm_time(&a, self.twelve), &["alarm-time", "mono"]);
            t.set_xalign(0.0);
            let what = if a.name.is_empty() { store::days_text(&a.days) } else { format!("{} · {}", a.name, store::days_text(&a.days)) };
            let sub = label(&what, &["sub"]);
            sub.set_xalign(0.0);
            words.append(&t);
            words.append(&sub);
            if !a.on {
                words.add_css_class("off");
            }
            let edit = button("edit", &["flat", "icon", "small"]);
            edit.set_tooltip_text(Some("Edit"));
            edit.set_valign(gtk::Align::Center);
            let id = a.id.clone();
            edit.connect_clicked(glib::clone!(#[weak(rename_to = ui)] self, move |_| ui.edit(Some(id.clone()))));
            let on = gtk::Switch::builder().active(a.on).valign(gtk::Align::Center).build();
            let id = a.id.clone();
            on.connect_active_notify(glib::clone!(#[weak(rename_to = ui)] self, move |s| {
                if let Some(x) = ui.store.borrow_mut().alarms.iter_mut().find(|x| x.id == id) {
                    x.on = s.is_active();
                }
                ui.alarms_changed();
            }));
            r.append(&words);
            r.append(&edit);
            r.append(&on);
            self.alarms.append(&r);
        }
        if self.store.borrow().alarms.is_empty() {
            let r = row();
            r.append(&label("No alarms", &["sub"]));
            self.alarms.append(&r);
        }
    }

    /// The store saved, the alarms' timers made to match, the list shown again
    fn alarms_changed(self: &Rc<Self>) {
        self.editor.card.set_visible(false);
        let s = self.store.borrow().clone();
        store::save(&s);
        store::sync(&s);
        self.show_alarms();
    }

    /// The editor opened on an alarm (None: a new one, at the next whole hour, once)
    fn edit(self: &Rc<Self>, id: Option<String>) {
        let e = &self.editor;
        let a = id.as_ref().and_then(|id| self.store.borrow().alarms.iter().find(|a| &a.id == id).cloned());
        let next_hour = glib::DateTime::now_local().map(|t| (t.hour() as u32 + 1) % 24).unwrap_or(7);
        let a = a.unwrap_or(Alarm { id: String::new(), hour: next_hour, minute: 0, days: vec![], name: String::new(), on: true });
        e.title.set_text(if id.is_some() { "Edit alarm" } else { "New alarm" });
        e.hour.set_value(a.hour as f64);
        e.minute.set_value(a.minute as f64);
        for (i, d) in e.days.iter().enumerate() {
            d.set_active(a.days.contains(&(i as u32 + 1)));
        }
        e.name.set_text(&a.name);
        e.delete.set_visible(id.is_some());
        *e.editing.borrow_mut() = id;
        e.card.set_visible(true);
    }

    fn save_editor(self: &Rc<Self>) {
        let e = &self.editor;
        let days: Vec<u32> = e.days.iter().enumerate().filter(|(_, d)| d.is_active()).map(|(i, _)| i as u32 + 1).collect();
        let (hour, minute, name) = (e.hour.value() as u32, e.minute.value() as u32, e.name.text().trim().to_string());
        {
            let mut s = self.store.borrow_mut();
            let editing = e.editing.borrow().clone();
            match editing.and_then(|id| s.alarms.iter().position(|a| a.id == id)) {
                Some(i) => {
                    let a = &mut s.alarms[i];
                    (a.hour, a.minute, a.days, a.name, a.on) = (hour, minute, days, name, true);
                }
                None => {
                    let id = s.new_id();
                    s.alarms.push(Alarm { id, hour, minute, days, name, on: true });
                }
            }
            s.alarms.sort_by_key(|a| (a.hour, a.minute));
        }
        self.alarms_changed();
    }

    fn sw_total(&self) -> Duration {
        self.sw_before.get() + self.sw_start.get().map(|t| t.elapsed()).unwrap_or_default()
    }
    fn show_stopwatch(&self) {
        let running = self.sw_start.get().is_some();
        let total = self.sw_total();
        self.sw_label.set_text(&stopwatch_text(total));
        self.sw_main.set_label(if running { "Pause" } else if total.is_zero() { "Start" } else { "Resume" });
        self.sw_side.set_label(if running || total.is_zero() { "Lap" } else { "Reset" });
        self.sw_side.set_sensitive(!total.is_zero() || running);
    }
    /// The laps, newest first: each one's own time, and the total at it
    fn show_laps(&self) {
        while let Some(c) = self.sw_list.first_child() {
            self.sw_list.remove(&c);
        }
        let laps = self.sw_laps.borrow();
        for (i, total) in laps.iter().enumerate().rev() {
            let own = *total - if i > 0 { laps[i - 1] } else { Duration::ZERO };
            let r = row();
            let n = label(&format!("Lap {}", i + 1), &[]);
            n.set_hexpand(true);
            n.set_xalign(0.0);
            r.append(&n);
            r.append(&label(&stopwatch_text(own), &["mono"]));
            r.append(&label(&stopwatch_text(*total), &["mono", "sub"]));
            self.sw_list.append(&r);
        }
        self.sw_list.set_visible(!laps.is_empty());
    }

    fn show_timer(&self) {
        let t = Timer::load();
        self.timer_set.set_visible(t == Timer::Idle);
        self.timer_run.set_visible(t != Timer::Idle);
        self.timer_label.set_text(&timer_text(t.left()));
        self.timer_pause.set_label(if matches!(t, Timer::Paused { .. }) { "Resume" } else { "Pause" });
    }
}

/// This app's own sizes, on Caelestia's look
fn style(win: &gtk::ApplicationWindow) {
    let css = gtk::CssProvider::new();
    css.load_from_string(
        "label.here-time { font-size: 40pt; font-weight: 300; }\n\
         label.big-time { font-size: 40pt; font-weight: 300; }\n\
         label.place-time { font-size: 16pt; }\n\
         label.alarm-time { font-size: 22pt; }\n\
         .off { opacity: 0.5; }\n\
         button.wide { min-width: 120px; }\n\
         button.icon.small { font-size: 15pt; min-height: 32px; min-width: 32px; padding: 0; background: transparent; }\n\
         .editor { padding: 20px; }\n\
         button.day { padding: 0; min-width: 36px; background-color: @surfaceContainerHigh; }\n\
         button.day:checked { background-color: @secondaryContainer; color: @onSecondaryContainer; }\n\
         spinbutton.time-spin { font-size: 28pt; background: transparent; border: none; box-shadow: none; }\n\
         spinbutton.time-spin > text { min-width: 64px; }\n\
         spinbutton.time-spin > button { background: transparent; min-height: 32px; }\n\
         menubutton.tonal-menu > button { background-color: @secondaryContainer; color: @onSecondaryContainer; }\n",
    );
    gtk::style_context_add_provider_for_display(&WidgetExt::display(win), &css, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn times_as_shown() {
        assert_eq!(stopwatch_text(Duration::from_millis(83_456)), "01:23.45");
        assert_eq!(stopwatch_text(Duration::from_secs(3723)), "1:02:03.00");
        assert_eq!(timer_text(299_000_001), "05:00");
        assert_eq!(timer_text(0), "00:00");
        assert_eq!(timer_text(3_600_000_000), "1:00:00");
    }

    #[test]
    fn a_place_says_its_day_and_how_far_ahead() {
        let here = glib::TimeZone::from_identifier(Some("Europe/Lisbon")).unwrap();
        let tokyo = glib::TimeZone::from_identifier(Some("Asia/Tokyo")).unwrap();
        let india = glib::TimeZone::from_identifier(Some("Asia/Kolkata")).unwrap();
        let t = glib::DateTime::new(&here, 2026, 12, 22, 20, 0, 0.0).unwrap();
        assert_eq!(relation(&t.to_timezone(&tokyo).unwrap(), &t), "Tomorrow, 9 h ahead");
        assert_eq!(relation(&t.to_timezone(&india).unwrap(), &t), "Tomorrow, 5 h 30 min ahead");
        assert_eq!(relation(&t, &t), "Today, same time");
    }
}
