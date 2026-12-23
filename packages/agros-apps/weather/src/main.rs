//! Weather: AgrOS's weather (in GNOME Weather's place) in Caelestia's style. Now, the next 24 hours and 10 days for
//! Caelestia's own place (its dashboard's: shell.json's weatherLocation, in its units), and any others you add by name.
//! Open-Meteo's forecast, read again every 15 minutes (Ctrl+R: now); Ctrl+L: another place.

mod data;

use data::{Forecast, Home, Place};
use gtk::{gdk, glib, prelude::*};
use soup::prelude::*;
use std::{cell::RefCell, rc::Rc};

const APP_ID: &str = "org.agros.Weather";
/// Who's asking, as Nominatim's rules want (the town's name for Caelestia's coordinates): the app, never the user
const AGENT: &str = "agros-weather/0.1 (+https://github.com/CrimzoAgra/agros)";

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|app| {
        agros_theme::install();
        app.set_accels_for_action("window.close", &["<Control>w", "<Control>q"]);
    });
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => Ui::new(app).win.present(),
    });
    app.run()
}

/// The language's two letters ("pt"), for place names in it
fn lang() -> String {
    glib::language_names()
        .first()
        .map(|l| l.chars().take(2).collect::<String>())
        .filter(|l| l.len() == 2 && l.chars().all(|c| c.is_ascii_lowercase()))
        .unwrap_or_else(|| "en".into())
}

fn shell_json() -> String {
    std::fs::read_to_string(glib::user_config_dir().join("caelestia/shell.json")).unwrap_or_default()
}
fn places_file() -> std::path::PathBuf {
    glib::user_config_dir().join("agros/weather-places.json")
}
/// The places you added, kept (written whole, then moved over the old: never half a file)
fn save_places(places: &[Place]) {
    let f = places_file();
    if let Some(dir) = f.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    let tmp = f.with_extension("json.new");
    if std::fs::write(&tmp, data::places_json(places)).is_ok() {
        let _ = std::fs::rename(&tmp, &f);
    }
}

async fn get(session: &soup::Session, url: &str) -> Result<String, String> {
    let msg = soup::Message::new("GET", url).map_err(|e| e.to_string())?;
    let bytes = session
        .send_and_read_future(&msg, glib::Priority::DEFAULT)
        .await
        .map_err(|e| e.message().to_string())?;
    if msg.status() != soup::Status::Ok {
        return Err(format!("the server said {:?}", msg.status()));
    }
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}

struct Ui {
    win: gtk::ApplicationWindow,
    session: soup::Session,
    /// Caelestia's place (None: it names none, or it's still being looked up)
    home: RefCell<Option<Place>>,
    /// The ones you added
    mine: RefCell<Vec<Place>>,
    /// Which one shows, in all()'s order
    shown: RefCell<usize>,
    title: gtk::Label,
    status: gtk::Label,
    content: gtk::Box,
    places: gtk::ListBox,
    results: gtk::ListBox,
    menu: gtk::MenuButton,
}

impl Ui {
    fn new(app: &gtk::Application) -> Rc<Ui> {
        let win = gtk::ApplicationWindow::builder()
            .application(app)
            .title("Weather")
            .default_width(440)
            .default_height(780)
            .build();
        // (no GTK title bar: hyprbars draws the window's)
        win.set_titlebar(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));
        let session = soup::Session::new();
        session.set_user_agent(AGENT);
        session.set_timeout(20);

        let title = gtk::Label::builder().xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build();
        title.add_css_class("title");
        let chooser = gtk::Box::new(gtk::Orientation::Horizontal, 4);
        chooser.append(&title);
        chooser.append(&icon("expand_more", ""));
        let places = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).build();
        places.add_css_class("group");
        let search = gtk::SearchEntry::builder().placeholder_text("Add a place…").search_delay(400).build();
        let results = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).build();
        results.add_css_class("group");
        let pop_box = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(12)
            .width_request(320)
            .build();
        pop_box.append(&places);
        pop_box.append(&search);
        pop_box.append(&results);
        let pop = gtk::Popover::builder().child(&pop_box).build();
        let menu = gtk::MenuButton::builder().child(&chooser).popover(&pop).hexpand(true).build();
        menu.add_css_class("flat");
        menu.add_css_class("place");
        let refresh = gtk::Button::builder().label("refresh").tooltip_text("Refresh (Ctrl+R)").valign(gtk::Align::Center).build();
        refresh.add_css_class("icon");
        // (as a Settings page's header: its title large, a round tonal button by it)
        let top = gtk::Box::builder().spacing(12).margin_top(20).margin_start(20).margin_end(20).build();
        top.append(&menu);
        top.append(&refresh);

        let status = gtk::Label::builder().wrap(true).xalign(0.0).margin_start(28).margin_end(28).visible(false).build();
        status.add_css_class("sub");
        let content = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(4)
            .margin_top(8)
            .margin_bottom(20)
            .margin_start(20)
            .margin_end(20)
            .build();
        let scroll = gtk::ScrolledWindow::builder()
            .vexpand(true)
            .hscrollbar_policy(gtk::PolicyType::Never)
            .child(&content)
            .build();
        let root = gtk::Box::new(gtk::Orientation::Vertical, 8);
        root.add_css_class("page");
        root.append(&top);
        root.append(&status);
        root.append(&scroll);
        win.set_child(Some(&root));
        style(&win);

        let ui = Rc::new(Ui {
            win,
            session,
            home: RefCell::new(None),
            mine: RefCell::new(std::fs::read_to_string(places_file()).map(|t| data::parse_places(&t)).unwrap_or_default()),
            shown: RefCell::new(0),
            title,
            status,
            content,
            places,
            results,
            menu,
        });

        refresh.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.load()));
        search.connect_search_changed(glib::clone!(#[weak] ui, move |e| ui.search(e.text().to_string())));
        ui.results.connect_row_activated(glib::clone!(#[weak] ui, #[weak] search, move |_, row| {
            if let Some(p) = place_of(row) {
                ui.mine.borrow_mut().push(p);
                save_places(&ui.mine.borrow());
                *ui.shown.borrow_mut() = ui.all().len() - 1;
                search.set_text("");
                ui.menu.popdown();
                ui.list_places();
                ui.load();
            }
        }));
        ui.places.connect_row_activated(glib::clone!(#[weak] ui, move |_, row| {
            *ui.shown.borrow_mut() = row.index().max(0) as usize;
            ui.menu.popdown();
            ui.load();
        }));
        let keys = gtk::EventControllerKey::new();
        keys.connect_key_pressed(glib::clone!(
            #[weak] ui,
            #[upgrade_or] glib::Propagation::Proceed,
            move |_, key, _, mods| {
                if !mods.contains(gdk::ModifierType::CONTROL_MASK) {
                    return glib::Propagation::Proceed;
                }
                match key {
                    gdk::Key::r => ui.load(),
                    gdk::Key::l | gdk::Key::f => ui.menu.popup(),
                    _ => return glib::Propagation::Proceed,
                }
                glib::Propagation::Stop
            }
        ));
        ui.win.add_controller(keys);
        // (read again every 15 minutes while it's open, as Caelestia's dashboard does)
        glib::timeout_add_seconds_local(
            900,
            glib::clone!(#[weak] ui, #[upgrade_or] glib::ControlFlow::Break, move || {
                ui.load();
                glib::ControlFlow::Continue
            }),
        );
        ui.list_places();
        ui.find_home();
        // (the handlers above hold `ui` weakly: the window holds it, until it's destroyed, else it went once the first
        // forecast was in and no refresh, place or timer did anything)
        ui.win.connect_destroy(glib::clone!(#[strong] ui, move |_| {
            let _ = &ui;
        }));
        ui
    }

    /// Every place, Caelestia's first
    fn all(&self) -> Vec<Place> {
        self.home.borrow().iter().cloned().chain(self.mine.borrow().iter().cloned()).collect()
    }

    /// Caelestia's place: its coordinates (named by the town they're in) or the town it names; then the forecast
    fn find_home(self: &Rc<Self>) {
        let ui = self.clone();
        glib::spawn_future_local(async move {
            let home = match data::caelestia_home(&shell_json()) {
                Home::At(lat, lon) => {
                    let url = format!(
                        "https://nominatim.openstreetmap.org/reverse?lat={lat:.4}&lon={lon:.4}&format=jsonv2&zoom=10&accept-language={}",
                        lang()
                    );
                    let name = get(&ui.session, &url).await.ok().and_then(|t| town(&t)).unwrap_or_else(|| "Here".into());
                    Some(Place { name, lat, lon })
                }
                Home::Named(n) => get(&ui.session, &data::search_url(&n, &lang()))
                    .await
                    .ok()
                    .and_then(|t| data::parse_search(&t).into_iter().next()),
                Home::Unset => None,
            };
            *ui.home.borrow_mut() = home;
            ui.list_places();
            ui.load();
        });
    }

    fn list_places(self: &Rc<Self>) {
        while let Some(c) = self.places.first_child() {
            self.places.remove(&c);
        }
        let has_home = self.home.borrow().is_some();
        let all = self.all();
        for (i, p) in all.iter().enumerate() {
            let row = gtk::Box::new(gtk::Orientation::Horizontal, 12);
            row.append(&icon(if i == 0 && has_home { "home" } else { "location_on" }, "dim"));
            row.append(
                &gtk::Label::builder()
                    .label(&p.name)
                    .xalign(0.0)
                    .hexpand(true)
                    .ellipsize(gtk::pango::EllipsizeMode::End)
                    .build(),
            );
            // (Caelestia's place is its dashboard's: changed there, not removed here)
            if !(i == 0 && has_home) {
                let mine_index = if has_home { i - 1 } else { i };
                let remove = gtk::Button::builder().label("close").tooltip_text("Remove").build();
                remove.add_css_class("flat");
                remove.add_css_class("icon");
                remove.add_css_class("small");
                remove.connect_clicked(glib::clone!(#[weak(rename_to = ui)] self, move |_| {
                    if mine_index < ui.mine.borrow().len() {
                        ui.mine.borrow_mut().remove(mine_index);
                    }
                    save_places(&ui.mine.borrow());
                    let n = ui.all().len();
                    {
                        let mut s = ui.shown.borrow_mut();
                        if *s == i || *s >= n {
                            *s = 0;
                        } else if *s > i {
                            *s -= 1;
                        }
                    }
                    ui.list_places();
                    ui.load();
                }));
                row.append(&remove);
            }
            self.places.append(&row);
        }
        self.places.set_visible(!all.is_empty());
    }

    fn search(self: &Rc<Self>, text: String) {
        while let Some(c) = self.results.first_child() {
            self.results.remove(&c);
        }
        if text.trim().chars().count() < 2 {
            return;
        }
        let ui = self.clone();
        glib::spawn_future_local(async move {
            let found = get(&ui.session, &data::search_url(text.trim(), &lang())).await.map(|t| data::parse_search(&t));
            while let Some(c) = ui.results.first_child() {
                ui.results.remove(&c);
            }
            match found {
                Ok(list) if list.is_empty() => ui.results.append(&dim_label("No place by that name")),
                Ok(list) => {
                    for p in list {
                        let row = gtk::ListBoxRow::builder()
                            .child(&gtk::Label::builder().label(&p.name).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build())
                            .build();
                        row.set_widget_name(&format!("{}|{}|{}", p.lat, p.lon, p.name));
                        ui.results.append(&row);
                    }
                }
                Err(e) => ui.results.append(&dim_label(&format!("Couldn't search: {e}"))),
            }
        });
    }

    /// The shown place's forecast, fetched and shown; the last one stays up if this one fails
    fn load(self: &Rc<Self>) {
        let all = self.all();
        let Some(place) = all.get(*self.shown.borrow()).or(all.first()).cloned() else {
            self.title.set_text("Weather");
            self.show_status("Add a place to see its weather (Ctrl+L), or set one in Caelestia's dashboard.");
            return;
        };
        // (the town alone up here, as a page's title: the list says which one, in full)
        self.title.set_text(place.name.split(", ").next().unwrap_or(&place.name));
        let ui = self.clone();
        glib::spawn_future_local(async move {
            let fahrenheit = data::caelestia_fahrenheit(&shell_json());
            match get(&ui.session, &data::forecast_url(&place, fahrenheit)).await {
                Ok(t) => match data::parse_forecast(&t) {
                    Some(f) => {
                        ui.status.set_visible(false);
                        render(&ui.content, &f);
                    }
                    None => ui.show_status("Open-Meteo's answer wasn't a forecast. Trying again in 15 minutes."),
                },
                Err(e) => ui.show_status(&format!("Couldn't get the forecast ({e}). Trying again in 15 minutes.")),
            }
        });
    }

    fn show_status(&self, text: &str) {
        self.status.set_text(text);
        self.status.set_visible(true);
    }
}

/// The town Nominatim found the coordinates in
fn town(text: &str) -> Option<String> {
    let v: serde_json::Value = serde_json::from_str(text).ok()?;
    let a = v.get("address")?;
    ["city", "town", "village", "municipality", "county"]
        .iter()
        .find_map(|k| a.get(*k).and_then(|s| s.as_str()).map(str::to_string))
}

/// A search result's place, kept in its row's name ("lat|lon|name")
fn place_of(row: &gtk::ListBoxRow) -> Option<Place> {
    let n = row.widget_name();
    let mut parts = n.splitn(3, '|');
    Some(Place { lat: parts.next()?.parse().ok()?, lon: parts.next()?.parse().ok()?, name: parts.next()?.to_string() })
}

fn icon(name: &str, class: &str) -> gtk::Label {
    let l = gtk::Label::new(Some(name));
    l.add_css_class("icon");
    if !class.is_empty() {
        l.add_css_class(class);
    }
    l
}
fn dim_label(text: &str) -> gtk::Label {
    let l = gtk::Label::builder().label(text).xalign(0.0).wrap(true).margin_top(4).margin_bottom(4).build();
    l.add_css_class("dim");
    l
}
fn deg(t: f64) -> String {
    format!("{}°", t.round() as i64)
}
fn small(text: &str, classes: &[&str]) -> gtk::Label {
    let l = gtk::Label::new(Some(text));
    for c in classes {
        l.add_css_class(c);
    }
    l
}

/// The forecast, in place of the one shown
fn render(content: &gtk::Box, f: &Forecast) {
    while let Some(c) = content.first_child() {
        content.remove(&c);
    }
    let today = f.days.first();

    // Now: the sky's icon, the temperature, what it is and feels like, today's highest and lowest
    let hero = gtk::Box::builder().spacing(20).margin_top(8).margin_start(8).build();
    hero.append(&icon(data::icon(f.now.code, f.now.day), "hero"));
    let words = gtk::Box::builder().orientation(gtk::Orientation::Vertical).valign(gtk::Align::Center).build();
    let temp = gtk::Label::builder().label(deg(f.now.temp)).xalign(0.0).build();
    temp.add_css_class("temp");
    let cond = gtk::Label::builder().label(data::condition(f.now.code)).xalign(0.0).build();
    cond.add_css_class("condition");
    let feels = gtk::Label::builder()
        .xalign(0.0)
        .label(match today {
            Some(d) => format!("Feels like {} · ↑{} ↓{}", deg(f.now.feels), deg(d.max), deg(d.min)),
            None => format!("Feels like {}", deg(f.now.feels)),
        })
        .build();
    feels.add_css_class("sub");
    words.append(&temp);
    words.append(&cond);
    words.append(&feels);
    hero.append(&words);
    content.append(&hero);

    // Humidity, wind, sunrise and sunset: a group of rows, as a Settings page's (InfoRow: icon, name, value at the end)
    content.append(&section("Details"));
    let facts = group(gtk::Orientation::Vertical);
    for (ic, name, value) in [
        ("humidity_percentage", "Humidity", format!("{}%", f.now.humidity.round() as i64)),
        ("air", "Wind", format!("{} {}", f.now.wind.round() as i64, f.wind_unit)),
        ("wb_twilight", "Sunrise", today.map(|d| d.sunrise.clone()).unwrap_or_default()),
        ("bedtime", "Sunset", today.map(|d| d.sunset.clone()).unwrap_or_default()),
    ] {
        let row = row();
        row.append(&icon(ic, ""));
        row.append(&gtk::Label::builder().label(name).xalign(0.0).hexpand(true).build());
        row.append(&small(&value, &["dim"]));
        facts.append(&row);
    }
    content.append(&facts);

    // The next 24 hours, side by side in one card (scrolled across inside it)
    content.append(&section("Next 24 hours"));
    let hours = gtk::Box::new(gtk::Orientation::Horizontal, 4);
    for h in &f.hours {
        let card = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(8).build();
        card.add_css_class("hour");
        card.append(&small(&h.time, &["sub"]));
        card.append(&icon(data::icon(h.code, h.day), "dim"));
        card.append(&gtk::Label::new(Some(&deg(h.temp))));
        card.append(&small(&if h.rain >= 10 { format!("{}%", h.rain) } else { String::new() }, &["rain"]));
        hours.append(&card);
    }
    let strip = gtk::ScrolledWindow::builder().vscrollbar_policy(gtk::PolicyType::Never).child(&hours).build();
    strip.add_css_class("card");
    strip.set_overflow(gtk::Overflow::Hidden);
    content.append(&strip);

    // The days: each one's sky, chance of rain, and its lowest to highest on one scale for all of them
    content.append(&section(&format!("{} days", f.days.len())));
    let days = group(gtk::Orientation::Vertical);
    let lo = f.days.iter().map(|d| d.min).fold(f64::INFINITY, f64::min);
    let hi = f.days.iter().map(|d| d.max).fold(f64::NEG_INFINITY, f64::max);
    for (i, d) in f.days.iter().enumerate() {
        let row = row();
        row.append(&gtk::Label::builder().label(day_name(&d.date, i)).xalign(0.0).width_chars(6).build());
        row.append(&icon(data::icon(d.code, true), ""));
        let rain = small(&if d.rain >= 10 { format!("{}%", d.rain) } else { String::new() }, &["rain"]);
        rain.set_width_chars(4);
        rain.set_xalign(0.0);
        row.append(&rain);
        let min = small(&deg(d.min), &["dim"]);
        min.set_width_chars(4);
        min.set_xalign(1.0);
        row.append(&min);
        row.append(&range_bar(lo, hi, d.min, d.max));
        let max = small(&deg(d.max), &[]);
        max.set_width_chars(4);
        max.set_xalign(0.0);
        row.append(&max);
        days.append(&row);
    }
    content.append(&days);
    let credit = small("Forecast by Open-Meteo.com", &["sub"]);
    credit.set_margin_top(16);
    content.append(&credit);
}

/// A section's heading, as a Settings page's (SectionHeader): 20 px above it
fn section(text: &str) -> gtk::Label {
    let l = gtk::Label::builder().label(text).xalign(0.0).margin_top(16).ellipsize(gtk::pango::EllipsizeMode::End).build();
    l.add_css_class("section");
    l
}
/// Rows that go together, 4 px apart (the theme rounds the group's ends)
fn group(o: gtk::Orientation) -> gtk::Box {
    let g = gtk::Box::new(o, 4);
    g.add_css_class("group");
    g
}
fn row() -> gtk::Box {
    let r = gtk::Box::new(gtk::Orientation::Horizontal, 12);
    r.add_css_class("row");
    r
}

/// "Today", then the weekday's short name in your language
fn day_name(date: &str, i: usize) -> String {
    if i == 0 {
        return "Today".into();
    }
    let mut p = date.split('-').filter_map(|s| s.parse::<i32>().ok());
    match (p.next(), p.next(), p.next()) {
        (Some(y), Some(m), Some(d)) => glib::DateTime::from_local(y, m, d, 12, 0, 0.0)
            .and_then(|t| t.format("%a"))
            .map(|s| s.to_string())
            .unwrap_or_else(|_| date.into()),
        _ => date.into(),
    }
}

/// A day's lowest to highest as a pill on the scale of all the days shown (its colour the CSS's, .range)
fn range_bar(lo: f64, hi: f64, min: f64, max: f64) -> gtk::DrawingArea {
    let bar = gtk::DrawingArea::builder().hexpand(true).content_height(8).valign(gtk::Align::Center).build();
    bar.add_css_class("range");
    bar.set_draw_func(move |a, cr, w, h| {
        let (w, h) = (w as f64, h as f64);
        let c = a.color();
        let pill = |x0: f64, x1: f64, alpha: f64| {
            let r = h / 2.0;
            cr.new_sub_path();
            cr.arc(x0 + r, r, r, std::f64::consts::FRAC_PI_2, 3.0 * std::f64::consts::FRAC_PI_2);
            cr.arc((x1 - r).max(x0 + r), r, r, -std::f64::consts::FRAC_PI_2, std::f64::consts::FRAC_PI_2);
            cr.close_path();
            cr.set_source_rgba(c.red() as f64, c.green() as f64, c.blue() as f64, alpha);
            let _ = cr.fill();
        };
        pill(0.0, w, 0.18);
        let span = (hi - lo).max(1.0);
        let x0 = (min - lo) / span * (w - h);
        let x1 = (max - lo) / span * (w - h) + h;
        pill(x0, x1, 1.0);
    });
    bar
}

/// This app's own sizes and accents, on Caelestia's look
fn style(win: &gtk::ApplicationWindow) {
    let css = gtk::CssProvider::new();
    css.load_from_string(
        "menubutton.place > button { padding: 0 12px 0 8px; min-height: 48px; }\n\
         menubutton.place > button { background: transparent; color: @onSurface; }\n\
         .icon.hero { font-size: 72pt; color: @primary; }\n\
         label.temp { font-size: 48pt; font-weight: 300; }\n\
         label.condition { font-size: 16pt; }\n\
         button.icon.small { font-size: 15pt; min-height: 32px; min-width: 32px; padding: 0; background: transparent; }\n\
         label.rain { color: @primary; font-size: 11pt; min-height: 16px; }\n\
         .hour { padding: 16px 10px; min-width: 44px; }\n\
         .range { color: @primary; }\n",
    );
    gtk::style_context_add_provider_for_display(&WidgetExt::display(win), &css, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}
