//! Maps: AgrOS's map (in GNOME Maps' place), laid out as Google Maps' but all OpenStreetMap's: the map the whole window
//! edge to edge; on it a floating search bar (suggestions as you type, nearest the view first) that becomes a side
//! panel when a place, results, directions or your saved places are open; nearby chips along the top (restaurants,
//! cafés...); map looks bottom left (standard, satellite, terrain, cycling, humanitarian); your location and zoom
//! bottom right. A place's page: what it is, its address, opening hours, phone, website (OpenStreetMap's tags), and
//! Directions, Save, Share and OpenStreetMap. Right-click (or long-press) the map: a pin dropped, what's there looked
//! up. Directions by car, bike or on foot, the alternatives, every turn. It opens where you left it, else at
//! Caelestia's weather place, else the whole world. The services: see geo.rs; where you are: geoclue (locate.rs).

mod geo;
mod locate;

use agros_theme::ui;
use geo::{Place, Travel};
use gtk::{gdk, gio, glib, prelude::*};
use shumate::prelude::*;
use soup::prelude::*;
use std::{
    cell::{Cell, RefCell},
    path::PathBuf,
    rc::Rc,
};

const APP_ID: &str = "org.agros.Maps";
// (the services' rules: an app says who it is)
const AGENT: &str = "agros-maps/0.1 (+https://github.com/CrimzoAgra/agros)";
/// The side panel's width
const SIDE: i32 = 408;
/// A place that's you (its kind), and one dropped on the map (its name)
const ME: &str = "Your location";
const DROPPED: &str = "Dropped pin";

const CSS: &str = r#"
.side { margin: 12px; }
.side.open { margin: 0; padding: 12px; background-color: @surface; box-shadow: 0 0 16px rgba(0,0,0,0.45); }
.searchbar { background-color: @surfaceContainerHigh; border-radius: 9999px; padding: 4px; box-shadow: 0 2px 8px rgba(0,0,0,0.4); }
.side.open .searchbar { box-shadow: none; }
.searchbar entry, .searchbar entry:focus-within { background: transparent; box-shadow: none; min-height: 40px; padding: 0 8px; }
.searchbar button { background: transparent; }
.dropdown { background-color: @surfaceContainer; border-radius: 24px; box-shadow: 0 2px 8px rgba(0,0,0,0.4); padding: 6px; }
.side.open .dropdown { background: transparent; box-shadow: none; padding: 0; }
button.chip { min-height: 34px; padding: 0 14px; font-weight: normal; box-shadow: 0 2px 6px rgba(0,0,0,0.4); }
button.chip .icon { font-size: 14pt; }
button.fab, menubutton.fab > button { background-color: @surfaceContainerHigh; color: @onSurface; box-shadow: 0 2px 6px rgba(0,0,0,0.4); min-height: 44px; min-width: 44px; }
.zoom { background-color: @surfaceContainerHigh; border-radius: 9999px; box-shadow: 0 2px 6px rgba(0,0,0,0.4); }
.zoom > button { background: transparent; color: @onSurface; min-height: 44px; min-width: 44px; }
.layers > button { background: transparent; font-weight: normal; border-radius: 12px; }
.layers > button:checked { background-color: @secondaryContainer; color: @onSecondaryContainer; }
.toast { background-color: @inverseSurface; color: @inverseOnSurface; border-radius: 12px; padding: 12px 20px; }
button.marker { background: transparent; padding: 0; min-width: 0; min-height: 0; box-shadow: none; }
button.marker:active { border-radius: 9999px; }
.pin { font-size: 36pt; color: @error; }
.star { font-size: 20pt; color: @tertiary; }
.start { font-size: 16pt; color: @onSurface; }
.poi { min-width: 30px; min-height: 30px; border-radius: 9999px; background-color: @primary; color: @onPrimary; font-size: 14pt; }
.me { min-width: 16px; min-height: 16px; border-radius: 9999px; background-color: @primary; border: 3px solid white; box-shadow: 0 0 0 10px alpha(@primary, 0.25); }
.placename { font-size: 20pt; font-weight: 500; }
.big { font-size: 15pt; font-weight: 500; }
.actions > box > label { font-size: 10pt; color: @primary; }
button.info { background: transparent; border-radius: 12px; padding: 10px 8px; font-weight: normal; color: @onSurface; }
button.info .icon { color: @primary; }
button.item { background: transparent; border-radius: 12px; padding: 10px 12px; font-weight: normal; color: @onSurface; }
button.item.chosen { background-color: @secondaryContainer; color: @onSecondaryContainer; }
.tint { color: @primary; }
"#;

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|_| agros_theme::install());
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => Ui::new(app).win.present(),
    });
    app.run()
}

fn lang() -> String {
    glib::language_names()
        .first()
        .map(|l| l.chars().take(2).collect::<String>())
        .filter(|l| l.len() == 2 && l.chars().all(|c| c.is_ascii_lowercase()))
        .unwrap_or_else(|| "en".into())
}

fn view_file() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME").map(PathBuf::from).unwrap_or_else(|| glib::home_dir().join(".local/state")).join("agros/maps")
}

fn saved_file() -> PathBuf {
    glib::user_config_dir().join("agros/maps-saved.json")
}

/// Where it opens, and in which look: where you left it, else Caelestia's place (a town's level), else the world
fn start() -> (f64, f64, f64, String) {
    if let Some(v) = std::fs::read_to_string(view_file()).ok().and_then(|s| geo::read_view(&s)) {
        return v;
    }
    let shell = std::fs::read_to_string(glib::user_config_dir().join("caelestia/shell.json")).unwrap_or_default();
    let at = serde_json::from_str::<serde_json::Value>(&shell).ok().and_then(|v| {
        let s = v.pointer("/services/weatherLocation")?.as_str()?.to_string();
        let (a, b) = s.split_once(',')?;
        Some((a.trim().parse::<f64>().ok()?, b.trim().parse::<f64>().ok()?))
    });
    let (lat, lon, z) = at.map(|(a, b)| (a, b, 12.0)).unwrap_or((30.0, 0.0, 2.0));
    (lat, lon, z, "osm-mapnik".into())
}

/// The answer's text (a 400's too: OSRM says why there's no route in it)
async fn get(session: &soup::Session, url: &str) -> Result<String, String> {
    let msg = soup::Message::new("GET", url).map_err(|e| e.to_string())?;
    let bytes = session.send_and_read_future(&msg, glib::Priority::DEFAULT).await.map_err(|e| e.message().to_string())?;
    if !matches!(msg.status(), soup::Status::Ok | soup::Status::BadRequest) {
        return Err(format!("the server said {}", msg.reason_phrase().unwrap_or_default()));
    }
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}

/// A list's line: a flat button round `child` (a screen reader can press it, as a list row it can't)
fn item(child: &impl IsA<gtk::Widget>) -> gtk::Button {
    let b = gtk::Button::builder().child(child).build();
    b.add_css_class("item");
    b
}

fn me_place((lat, lon, _): (f64, f64, f64)) -> Place {
    Place { name: ME.into(), sub: String::new(), kind: ME.into(), lat, lon, zoom: 16.0, osm: None }
}

/// The panel's back button: what it goes back to
type Back = Option<Box<dyn Fn(&Rc<Ui>)>>;

/// What the suggestions under a field are for
#[derive(Clone, Copy, PartialEq)]
enum Target {
    Search,
    From,
    To,
}

struct Ui {
    win: gtk::ApplicationWindow,
    session: soup::Session,
    /// Overpass's: it's often busy, so it gets less time before Photon's asked instead
    overpass: soup::Session,
    map: shumate::SimpleMap,
    viewport: shumate::Viewport,
    saved_layer: shumate::MarkerLayer,
    found: shumate::MarkerLayer,
    pins: shumate::MarkerLayer,
    me_layer: shumate::MarkerLayer,
    paths: RefCell<Vec<shumate::PathLayer>>,
    side: gtk::Box,
    head: gtk::Stack,
    search: gtk::SearchEntry,
    from_entry: gtk::Entry,
    to_entry: gtk::Entry,
    sugg: gtk::Box,
    sugg_box: gtk::ScrolledWindow,
    panel: gtk::ScrolledWindow,
    page: gtk::Box,
    layers_btn: gtk::MenuButton,
    toast: gtk::Label,
    /// The theme's primary, read from a label's colour (a route's drawn in it)
    tint: gtk::Label,
    /// Bumped whenever the panel shows something else (an answer for what it showed before is dropped)
    page_n: Cell<u32>,
    sugg_n: Cell<u32>,
    toast_n: Cell<u32>,
    sugg_for: Cell<Target>,
    /// The app setting From or To itself (set_text's changes, the field emptied then filled, aren't typing)
    quiet: Cell<bool>,
    sugg_places: RefCell<Vec<Place>>,
    /// The search's text as the app set it (no suggestions for it)
    settled: RefCell<String>,
    results: RefCell<Vec<Place>>,
    results_head: RefCell<(String, &'static str)>,
    place: RefCell<Option<Place>>,
    from: RefCell<Option<Place>>,
    to: RefCell<Option<Place>>,
    travel: Cell<Travel>,
    routes: RefCell<Vec<geo::Route>>,
    chosen: Cell<usize>,
    saved: RefCell<Vec<Place>>,
    me: Cell<Option<(f64, f64, f64)>>,
    layer: RefCell<String>,
}

impl Ui {
    fn new(app: &gtk::Application) -> Rc<Ui> {
        let map = shumate::SimpleMap::builder().hexpand(true).vexpand(true).show_zoom_buttons(false).build();
        let viewport = map.viewport().expect("a map's viewport");
        if let Some(sc) = map.scale() {
            sc.set_unit(shumate::Unit::Metric);
        }
        let layers: Vec<shumate::MarkerLayer> = (0..4).map(|_| shumate::MarkerLayer::new(&viewport)).collect();
        for l in &layers {
            map.add_overlay_layer(l);
        }

        // The search bar: saved places, the field, directions
        let search = gtk::SearchEntry::builder().placeholder_text("Search OpenStreetMap").hexpand(true).build();
        search.set_search_delay(250);
        let saved_btn = ui::icon_button("bookmarks", "Saved places");
        let dir_btn = ui::icon_button("directions", "Directions");
        let bar = ui::hbox(4);
        bar.add_css_class("searchbar");
        bar.append(&saved_btn);
        bar.append(&search);
        bar.append(&dir_btn);

        // Directions' head: back, how you go, from and to
        let back = ui::icon_button("arrow_back", "Close directions");
        let modes = ui::hbox(4);
        modes.add_css_class("modes");
        modes.set_hexpand(true);
        let travel: Vec<gtk::ToggleButton> = [("directions_car", "Driving"), ("directions_bike", "Cycling"), ("directions_walk", "Walking")]
            .iter()
            .map(|(i, t)| {
                let b = gtk::ToggleButton::builder().label(*i).tooltip_text(*t).hexpand(true).build();
                b.add_css_class("icon");
                modes.append(&b);
                b
            })
            .collect();
        travel[1].set_group(Some(&travel[0]));
        travel[2].set_group(Some(&travel[0]));
        travel[0].set_active(true);
        let top = ui::hbox(8);
        top.append(&back);
        top.append(&modes);
        let from_entry = gtk::Entry::builder().placeholder_text("Choose a starting point").hexpand(true).build();
        let to_entry = gtk::Entry::builder().placeholder_text("Choose a destination").hexpand(true).build();
        let fields = ui::vbox(8);
        for (icon, e) in [("trip_origin", &from_entry), ("location_on", &to_entry)] {
            let r = ui::hbox(12);
            let i = ui::icon(icon);
            i.add_css_class("dim");
            r.append(&i);
            r.append(e);
            fields.append(&r);
        }
        let swap = ui::icon_button("swap_vert", "Swap start and destination");
        let ends = ui::hbox(8);
        ends.append(&fields);
        ends.append(&swap);
        let route_head = ui::vbox(12);
        route_head.append(&top);
        route_head.append(&ends);

        let head = gtk::Stack::builder().vhomogeneous(false).build();
        head.add_named(&bar, Some("search"));
        head.add_named(&route_head, Some("route"));

        let sugg = ui::vbox(0);
        let sugg_box = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .propagate_natural_height(true)
            .max_content_height(520)
            .child(&sugg)
            .visible(false)
            .build();
        sugg_box.add_css_class("dropdown");
        let page = ui::vbox(16);
        page.set_margin_top(8);
        let panel = gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).vexpand(true).child(&page).visible(false).build();
        let side = ui::vbox(8);
        side.add_css_class("side");
        side.set_size_request(SIDE, -1);
        side.set_halign(gtk::Align::Start);
        side.set_valign(gtk::Align::Start);
        side.append(&head);
        side.append(&sugg_box);
        side.append(&panel);

        // Nearby chips along the top
        let chips = ui::hbox(8);
        chips.set_margin_top(4);
        chips.set_margin_bottom(12);
        let chip_btns: Vec<gtk::Button> = geo::NEARBY
            .iter()
            .map(|(name, icon, _)| {
                let c = ui::hbox(6);
                c.append(&ui::icon(icon));
                c.append(&gtk::Label::new(Some(name)));
                let b = gtk::Button::builder().child(&c).tooltip_text(format!("{name} in view")).build();
                b.add_css_class("chip");
                chips.append(&b);
                b
            })
            .collect();
        let chips_scroll = gtk::ScrolledWindow::builder()
            .vscrollbar_policy(gtk::PolicyType::Never)
            .propagate_natural_width(true)
            .propagate_natural_height(true)
            .child(&chips)
            .halign(gtk::Align::Start)
            .valign(gtk::Align::Start)
            .margin_start(SIDE + 36)
            .margin_top(12)
            .margin_end(12)
            .build();

        // Bottom right: your location, zoom
        let me_btn = ui::icon_button("my_location", "Show your location");
        me_btn.add_css_class("fab");
        let zin = ui::icon_button("add", "Zoom in");
        let zout = ui::icon_button("remove", "Zoom out");
        let zoom = ui::vbox(0);
        zoom.add_css_class("zoom");
        zoom.append(&zin);
        zoom.append(&zout);
        let controls = ui::vbox(12);
        controls.set_halign(gtk::Align::End);
        controls.set_valign(gtk::Align::End);
        controls.set_margin_end(12);
        controls.set_margin_bottom(44);
        controls.append(&me_btn);
        controls.append(&zoom);

        // Bottom left: the map's look
        let looks = ui::vbox(4);
        looks.add_css_class("layers");
        let look_btns: Vec<gtk::ToggleButton> = geo::LAYERS
            .iter()
            .map(|l| {
                let b = gtk::ToggleButton::with_label(l.name);
                if let Some(c) = b.child().and_downcast::<gtk::Label>() {
                    c.set_xalign(0.0);
                }
                looks.append(&b);
                b
            })
            .collect();
        for b in &look_btns[1..] {
            b.set_group(Some(&look_btns[0]));
        }
        let lc = ui::hbox(8);
        lc.append(&ui::icon("layers"));
        lc.append(&gtk::Label::new(Some("Layers")));
        let layers_btn = gtk::MenuButton::builder()
            .child(&lc)
            .popover(&gtk::Popover::builder().child(&looks).has_arrow(false).build())
            .direction(gtk::ArrowType::Up)
            .halign(gtk::Align::Start)
            .valign(gtk::Align::End)
            .margin_start(12)
            .margin_bottom(44)
            .tooltip_text("The map's look")
            .build();
        layers_btn.add_css_class("fab");

        let toast = gtk::Label::builder().halign(gtk::Align::Center).valign(gtk::Align::End).margin_bottom(64).visible(false).wrap(true).build();
        toast.add_css_class("toast");
        let tint = ui::label("", &["tint"]);
        tint.set_can_target(false);

        // The map the whole window, the rest on it
        let overlay = gtk::Overlay::new();
        overlay.set_child(Some(&map));
        for w in [side.upcast_ref::<gtk::Widget>(), chips_scroll.upcast_ref(), controls.upcast_ref(), layers_btn.upcast_ref(), toast.upcast_ref(), tint.upcast_ref()] {
            overlay.add_overlay(w);
        }
        let win = gtk::ApplicationWindow::builder().application(app).title("Maps").default_width(1200).default_height(800).child(&overlay).build();
        // (no GTK title bar: hyprbars draws the window's)
        win.set_titlebar(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));
        ui::app_css(&win, CSS);

        let session = soup::Session::new();
        session.set_user_agent(AGENT);
        session.set_timeout(20);
        let overpass = soup::Session::new();
        overpass.set_user_agent(AGENT);
        overpass.set_timeout(10);
        let [saved_layer, found, pins, me_layer]: [shumate::MarkerLayer; 4] = layers.try_into().expect("four layers");
        let u = Rc::new(Ui {
            win,
            session,
            overpass,
            map,
            viewport,
            saved_layer,
            found,
            pins,
            me_layer,
            paths: RefCell::new(Vec::new()),
            side,
            head,
            search: search.clone(),
            from_entry: from_entry.clone(),
            to_entry: to_entry.clone(),
            sugg: sugg.clone(),
            sugg_box,
            panel,
            page,
            layers_btn,
            toast,
            tint,
            page_n: Cell::new(0),
            sugg_n: Cell::new(0),
            toast_n: Cell::new(0),
            sugg_for: Cell::new(Target::Search),
            quiet: Cell::new(false),
            sugg_places: RefCell::new(Vec::new()),
            settled: RefCell::new(String::new()),
            results: RefCell::new(Vec::new()),
            results_head: RefCell::new((String::new(), "location_on")),
            place: RefCell::new(None),
            from: RefCell::new(None),
            to: RefCell::new(None),
            travel: Cell::new(Travel::Car),
            routes: RefCell::new(Vec::new()),
            chosen: Cell::new(0),
            saved: RefCell::new(geo::read_saved(&std::fs::read_to_string(saved_file()).unwrap_or_default())),
            me: Cell::new(None),
            layer: RefCell::new(String::new()),
        });
        ui::keep_alive(&u.win, u.clone());

        let (lat, lon, z, look) = start();
        u.set_layer(&look);
        if let Some(i) = geo::LAYERS.iter().position(|l| l.id == *u.layer.borrow()) {
            look_btns[i].set_active(true);
        }
        if let Some(m) = u.map.map() {
            m.go_to_full_with_duration(lat, lon, z, 0);
        }
        u.draw_saved();

        // (the view and look kept for next time)
        u.win.connect_close_request(glib::clone!(#[weak] u, #[upgrade_or] glib::Propagation::Proceed, move |_| {
            let f = view_file();
            let _ = std::fs::create_dir_all(f.parent().unwrap_or(&f));
            let v = &u.viewport;
            let _ = std::fs::write(&f, format!("{:.6} {:.6} {:.2} {}\n", v.latitude(), v.longitude(), v.zoom_level(), u.layer.borrow()));
            glib::Propagation::Proceed
        }));

        search.connect_search_changed(glib::clone!(#[weak] u, move |s| {
            let t = s.text().to_string();
            if *u.settled.borrow() != t {
                u.suggest(Target::Search, t);
            }
        }));
        search.connect_activate(glib::clone!(#[weak] u, move |s| u.submit(s.text().to_string())));
        saved_btn.connect_clicked(glib::clone!(#[weak] u, move |_| u.show_saved()));
        dir_btn.connect_clicked(glib::clone!(#[weak] u, move |_| {
            let p = u.place.borrow().clone();
            u.directions(p);
        }));
        back.connect_clicked(glib::clone!(#[weak] u, move |_| u.close_directions()));
        for (t, e) in [(Target::From, &from_entry), (Target::To, &to_entry)] {
            e.connect_changed(glib::clone!(#[weak] u, move |e| u.typed(t, e.text().to_string())));
            e.connect_activate(glib::clone!(#[weak] u, move |_| {
                // (Enter: the first suggestion)
                let p = u.sugg_places.borrow().iter().find(|p| p.kind != ME).cloned();
                if let Some(p) = p {
                    u.pick(t, p);
                }
            }));
            let focus = gtk::EventControllerFocus::new();
            focus.connect_enter(glib::clone!(#[weak] u, #[weak] e, move |_| {
                if e.text().is_empty() {
                    u.sugg_n.set(u.sugg_n.get() + 1);
                    u.fill_sugg(t, Vec::new());
                }
            }));
            e.add_controller(focus);
        }
        swap.connect_clicked(glib::clone!(#[weak] u, move |_| {
            let (a, b) = (u.from.take(), u.to.take());
            u.set_end(Target::From, b);
            u.set_end(Target::To, a);
            u.route();
        }));
        for (b, t) in travel.iter().zip([Travel::Car, Travel::Bike, Travel::Foot]) {
            b.connect_toggled(glib::clone!(#[weak] u, move |b| {
                if b.is_active() {
                    u.travel.set(t);
                    u.route();
                }
            }));
        }
        for (i, b) in chip_btns.iter().enumerate() {
            b.connect_clicked(glib::clone!(#[weak] u, move |_| u.nearby(i)));
        }
        for (l, b) in geo::LAYERS.iter().zip(&look_btns) {
            b.connect_toggled(glib::clone!(#[weak] u, move |b| {
                if b.is_active() {
                    u.set_layer(l.id);
                    u.layers_btn.popdown();
                }
            }));
        }
        me_btn.connect_clicked(glib::clone!(#[weak] u, move |b| {
            b.set_sensitive(false);
            u.toast("Finding your location…");
            u.locate(glib::clone!(#[weak] b, move |u, at| {
                b.set_sensitive(true);
                if let Some((lat, lon, acc)) = at {
                    u.toast.set_visible(false);
                    u.fly(lat, lon, if acc > 5000.0 { 12.0 } else if acc > 500.0 { 15.0 } else { 17.0 });
                }
            }));
        }));
        zin.connect_clicked(glib::clone!(#[weak] u, move |_| u.map.map().iter().for_each(|m| m.zoom_in())));
        zout.connect_clicked(glib::clone!(#[weak] u, move |_| u.map.map().iter().for_each(|m| m.zoom_out())));

        // The map: right-click or long-press drops a pin; a click elsewhere closes the suggestions
        if let Some(m) = u.map.map() {
            let right = gtk::GestureClick::builder().button(3).build();
            right.connect_pressed(glib::clone!(#[weak] u, move |g, _, x, y| {
                if let Some(w) = g.widget() {
                    let (lat, lon) = u.viewport.widget_coords_to_location(&w, x, y);
                    u.drop_pin(lat, lon);
                }
            }));
            m.add_controller(right);
            let long = gtk::GestureLongPress::builder().touch_only(true).build();
            long.connect_pressed(glib::clone!(#[weak] u, move |g, x, y| {
                if let Some(w) = g.widget() {
                    let (lat, lon) = u.viewport.widget_coords_to_location(&w, x, y);
                    u.drop_pin(lat, lon);
                }
            }));
            m.add_controller(long);
            let left = gtk::GestureClick::new();
            left.connect_released(glib::clone!(#[weak] u, move |_, _, _, _| u.show_sugg(false)));
            m.add_controller(left);
        }

        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(glib::clone!(#[weak] u, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            let ctrl = m.contains(gdk::ModifierType::CONTROL_MASK);
            let typing = gtk::prelude::RootExt::focus(&u.win).is_some_and(|w| w.is::<gtk::Text>());
            match k {
                gdk::Key::f | gdk::Key::l if ctrl => {
                    u.focus_field();
                }
                gdk::Key::slash if !typing && !ctrl => {
                    u.focus_field();
                }
                gdk::Key::Escape if u.escape() => {}
                gdk::Key::plus | gdk::Key::equal | gdk::Key::KP_Add if ctrl => u.map.map().iter().for_each(|m| m.zoom_in()),
                gdk::Key::minus | gdk::Key::KP_Subtract if ctrl => u.map.map().iter().for_each(|m| m.zoom_out()),
                gdk::Key::q | gdk::Key::w if ctrl => u.win.close(),
                _ => return glib::Propagation::Proceed,
            }
            glib::Propagation::Stop
        }));
        u.win.add_controller(keys);
        u
    }

    fn bump(&self) -> u32 {
        self.page_n.set(self.page_n.get() + 1);
        self.page_n.get()
    }

    /// The map to there, it in the middle of the part you see (beside the panel when it's out: a zoom's 256 px tile
    /// spans 360°/2^zoom of longitude)
    fn fly(&self, lat: f64, lon: f64, zoom: f64) {
        let shift = if self.is_open() { f64::from(self.side.width()) / 2.0 } else { 0.0 };
        if let Some(m) = self.map.map() {
            m.go_to_full(lat, lon - shift * 360.0 / (256.0 * zoom.exp2()), zoom);
        }
    }

    fn toast(self: &Rc<Self>, text: &str) {
        self.toast.set_text(text);
        self.toast.set_visible(true);
        let n = self.toast_n.get() + 1;
        self.toast_n.set(n);
        glib::timeout_add_local_once(std::time::Duration::from_secs(4), glib::clone!(#[weak(rename_to = u)] self, move || {
            if u.toast_n.get() == n {
                u.toast.set_visible(false);
            }
        }));
    }

    fn copy(self: &Rc<Self>, s: &str) {
        self.win.clipboard().set_text(s);
        self.toast("Copied");
    }

    fn open_uri(&self, uri: &str) {
        gtk::UriLauncher::new(uri).launch(Some(&self.win), gio::Cancellable::NONE, |_| {});
    }

    fn set_layer(&self, id: &str) {
        let l = geo::LAYERS.iter().find(|l| l.id == id).unwrap_or(&geo::LAYERS[0]);
        let source: Option<shumate::MapSource> = if l.url.is_empty() {
            shumate::MapSourceRegistry::with_defaults().by_id(shumate::MAP_SOURCE_OSM_MAPNIK)
        } else {
            Some(
                shumate::RasterRenderer::new_full_from_url(l.id, l.name, l.license, l.license_uri, 0, l.max, 256, shumate::MapProjection::Mercator, l.url)
                    .upcast(),
            )
        };
        if let Some(s) = source {
            self.map.set_map_source(Some(&s));
            self.layer.replace(l.id.into());
        }
    }

    /// The panel out (full height, flush left) or in (the search bar floating alone)
    fn open(&self, on: bool) {
        if on {
            self.side.add_css_class("open");
        } else {
            self.side.remove_css_class("open");
        }
        self.side.set_valign(if on { gtk::Align::Fill } else { gtk::Align::Start });
        self.panel.set_visible(on && !self.sugg_box.is_visible());
        self.layers_btn.set_margin_start(if on { SIDE + 36 } else { 12 });
    }

    fn is_open(&self) -> bool {
        self.side.has_css_class("open")
    }

    fn show_sugg(&self, on: bool) {
        self.sugg_box.set_visible(on);
        self.panel.set_visible(self.is_open() && !on);
    }

    fn in_directions(&self) -> bool {
        self.head.visible_child_name().as_deref() == Some("route")
    }

    fn focus_field(&self) {
        if !self.in_directions() {
            self.search.grab_focus();
        } else if self.from.borrow().is_none() {
            self.from_entry.grab_focus();
        } else {
            self.to_entry.grab_focus();
        }
    }

    /// Esc: the suggestions closed, else directions, else the panel
    fn escape(self: &Rc<Self>) -> bool {
        if self.sugg_box.is_visible() {
            self.show_sugg(false);
        } else if self.in_directions() {
            self.close_directions();
        } else if self.is_open() || !self.search.text().is_empty() {
            self.close_all();
        } else {
            return false;
        }
        true
    }

    /// Back to the map alone
    fn close_all(self: &Rc<Self>) {
        self.bump();
        self.sugg_n.set(self.sugg_n.get() + 1);
        self.show_sugg(false);
        self.open(false);
        self.head.set_visible_child_name("search");
        self.pins.remove_all();
        self.found.remove_all();
        self.clear_routes();
        self.results.borrow_mut().clear();
        self.place.replace(None);
        self.settled.replace(String::new());
        self.search.set_text("");
    }

    /// The panel's header: a back button (if `back`) and a close button, `title` between
    fn page_head(self: &Rc<Self>, title: &str, back: Back) -> gtk::Label {
        ui::clear(&self.page);
        let top = ui::hbox(8);
        if let Some(back) = back {
            let b = ui::icon_button("arrow_back", "Back");
            b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| back(&u)));
            top.append(&b);
        }
        let t = ui::label(title, &["big"]);
        t.set_hexpand(true);
        t.set_ellipsize(gtk::pango::EllipsizeMode::End);
        top.append(&t);
        let close = ui::icon_button("close", "Close");
        close.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| u.close_all()));
        top.append(&close);
        self.page.append(&top);
        t
    }

    fn say(&self, text: &str) {
        let l = ui::label(text, &["dim"]);
        l.set_wrap(true);
        l.set_margin_start(8);
        self.page.append(&l);
    }

    /// Typing in From or To: suggestions a moment after you stop
    fn typed(self: &Rc<Self>, t: Target, text: String) {
        if self.quiet.get() {
            return;
        }
        let cell = if t == Target::From { &self.from } else { &self.to };
        cell.replace(None);
        let n = self.sugg_n.get() + 1;
        self.sugg_n.set(n);
        glib::timeout_add_local_once(std::time::Duration::from_millis(250), glib::clone!(#[weak(rename_to = u)] self, move || {
            if u.sugg_n.get() == n {
                u.suggest(t, text);
            }
        }));
    }

    /// Places by that name under the field, nearest the map's middle first
    fn suggest(self: &Rc<Self>, t: Target, text: String) {
        let n = self.sugg_n.get() + 1;
        self.sugg_n.set(n);
        if text.trim().is_empty() {
            if t == Target::Search {
                self.show_sugg(false);
            } else {
                self.fill_sugg(t, Vec::new());
            }
            return;
        }
        let url = geo::search_url(text.trim(), &lang(), (self.viewport.latitude(), self.viewport.longitude()));
        let u = self.clone();
        glib::spawn_future_local(async move {
            let r = get(&u.session, &url).await;
            if u.sugg_n.get() != n {
                return;
            }
            match r {
                Ok(text) => u.fill_sugg(t, geo::parse_places(&text)),
                Err(e) => u.toast(&format!("Couldn't search: {e}")),
            }
        });
    }

    fn fill_sugg(self: &Rc<Self>, t: Target, places: Vec<Place>) {
        self.sugg_for.set(t);
        ui::clear(&self.sugg);
        let mut all = Vec::new();
        if t != Target::Search {
            all.push(Place { name: ME.into(), sub: String::new(), kind: ME.into(), lat: 0.0, lon: 0.0, zoom: 16.0, osm: None });
        }
        all.extend(places);
        for (n, p) in all.iter().enumerate() {
            let r = ui::hbox(12);
            let i = ui::icon(if p.kind == ME { "my_location" } else { "location_on" });
            i.add_css_class("dim");
            r.append(&i);
            r.append(&ui::words(&p.name, &[p.kind.as_str(), p.sub.as_str()].iter().filter(|s| !s.is_empty() && **s != ME).cloned().collect::<Vec<_>>().join(" · ")));
            let b = item(&r);
            b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
                let p = u.sugg_places.borrow().get(n).cloned();
                if let Some(p) = p {
                    u.pick(u.sugg_for.get(), p);
                }
            }));
            self.sugg.append(&b);
        }
        self.show_sugg(!all.is_empty());
        self.sugg_places.replace(all);
    }

    fn pick(self: &Rc<Self>, t: Target, p: Place) {
        self.sugg_n.set(self.sugg_n.get() + 1);
        self.show_sugg(false);
        match t {
            Target::Search => {
                self.results.borrow_mut().clear();
                self.show_place(p, true);
            }
            _ if p.kind == ME => self.use_me(t),
            _ => {
                self.set_end(t, Some(p));
                self.route();
            }
        }
    }

    /// Enter in the search: one answer opened, more listed
    fn submit(self: &Rc<Self>, q: String) {
        if q.trim().is_empty() {
            return;
        }
        self.sugg_n.set(self.sugg_n.get() + 1);
        self.show_sugg(false);
        let n = self.bump();
        let url = geo::search_url(q.trim(), &lang(), (self.viewport.latitude(), self.viewport.longitude()));
        let u = self.clone();
        glib::spawn_future_local(async move {
            let r = get(&u.session, &url).await;
            if u.page_n.get() != n {
                return;
            }
            match r.map(|t| geo::parse_places(&t)) {
                Ok(mut ps) if ps.len() == 1 => {
                    u.results.borrow_mut().clear();
                    u.show_place(ps.remove(0), true);
                }
                Ok(ps) if !ps.is_empty() => u.show_results(format!("Results for “{}”", q.trim()), ps, "location_on", true),
                Ok(_) => u.toast(&format!("Nothing found for “{}”", q.trim())),
                Err(e) => u.toast(&format!("Couldn't search: {e}")),
            }
        });
    }

    /// A marker: `icon` in `class`, its place's page on a click
    fn marker(self: &Rc<Self>, p: &Place, icon: &str, class: &str) -> shumate::Marker {
        let i = ui::icon(icon);
        i.add_css_class(class);
        let b = gtk::Button::builder().child(&i).tooltip_text(&p.name).build();
        b.add_css_class("marker");
        let place = p.clone();
        b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| u.show_place(place.clone(), false)));
        let m = shumate::Marker::new();
        m.set_child(Some(&b));
        m.set_location(p.lat, p.lon);
        m
    }

    /// The red pin, its tip on the place (the marker's middle)
    fn pin(self: &Rc<Self>, p: &Place) -> shumate::Marker {
        let m = self.marker(p, "location_on", "pin");
        if let Some(c) = m.child() {
            c.set_margin_bottom(46);
        }
        m
    }

    fn show_results(self: &Rc<Self>, title: String, places: Vec<Place>, icon: &'static str, fit: bool) {
        self.found.remove_all();
        for p in &places {
            self.found.add_marker(&self.marker(p, icon, "poi"));
        }
        let fits = if fit { geo::fit(&places.iter().map(|p| (p.lat, p.lon)).collect::<Vec<_>>()) } else { None };
        self.results.replace(places);
        self.results_head.replace((title, icon));
        self.render_results();
        if let Some((lat, lon, z)) = fits {
            self.fly(lat, lon, z.min(16.0));
        }
    }

    fn render_results(self: &Rc<Self>) {
        self.bump();
        self.open(true);
        self.head.set_visible_child_name("search");
        self.pins.remove_all();
        self.clear_routes();
        let title = self.results_head.borrow().0.clone();
        self.page_head(&title, None);
        let list = ui::vbox(0);
        for (n, p) in self.results.borrow().iter().enumerate() {
            let b = item(&ui::words(&p.name, &[p.kind.as_str(), p.sub.as_str()].iter().filter(|s| !s.is_empty()).cloned().collect::<Vec<_>>().join(" · ")));
            b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
                let p = u.results.borrow().get(n).cloned();
                if let Some(p) = p {
                    u.show_place(p, true);
                }
            }));
            list.append(&b);
        }
        self.page.append(&list);
    }

    /// A place's page
    fn show_place(self: &Rc<Self>, p: Place, fly: bool) {
        let n = self.bump();
        self.open(true);
        self.head.set_visible_child_name("search");
        self.show_sugg(false);
        self.settled.replace(p.name.clone());
        self.search.set_text(&p.name);
        self.pins.remove_all();
        self.pins.add_marker(&self.pin(&p));
        if self.results.borrow().is_empty() {
            self.found.remove_all();
        }
        self.clear_routes();
        if fly {
            self.fly(p.lat, p.lon, p.zoom);
        }
        self.place.replace(Some(p.clone()));

        let back: Back = if self.results.borrow().is_empty() { None } else { Some(Box::new(|u| u.render_results())) };
        let name = self.page_head(&p.name, back);
        name.add_css_class("placename");
        name.set_ellipsize(gtk::pango::EllipsizeMode::None);
        name.set_wrap(true);
        if !p.kind.is_empty() {
            self.page.append(&ui::label(&p.kind, &["dim"]));
        }

        // Directions, Save, Share, OpenStreetMap: round buttons, their names under them
        let actions = ui::hbox(8);
        actions.add_css_class("actions");
        actions.set_homogeneous(true);
        let action = |icon: &str, name: &str, filled: bool| {
            let b = ui::icon_button(icon, name);
            b.set_halign(gtk::Align::Center);
            if filled {
                b.add_css_class("filled");
            }
            let caption = gtk::Label::new(Some(name));
            let v = ui::vbox(6);
            v.append(&b);
            v.append(&caption);
            actions.append(&v);
            (b, caption)
        };
        let (dir, _) = action("directions", "Directions", true);
        let saved = self.is_saved(&p);
        let (save, save_caption) = action(if saved { "bookmark_added" } else { "bookmark_add" }, if saved { "Saved" } else { "Save" }, false);
        let (share, _) = action("share", "Share", false);
        let (osm, _) = action("map", "OSM", false);
        osm.set_tooltip_text(Some("Open on openstreetmap.org"));
        dir.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
            let p = u.place.borrow().clone();
            u.directions(p);
        }));
        save.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, #[weak] save_caption, move |b| {
            let p = u.place.borrow().clone();
            if let Some(p) = p {
                let now = u.toggle_saved(&p);
                b.set_label(if now { "bookmark_added" } else { "bookmark_add" });
                save_caption.set_text(if now { "Saved" } else { "Save" });
            }
        }));
        let link = geo::link(p.lat, p.lon, p.zoom.max(15.0));
        share.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, #[strong] link, move |_| u.copy(&link)));
        let osm_link = match p.osm {
            Some((t, id)) => format!("https://www.openstreetmap.org/{}/{id}", match t {
                'N' => "node",
                'W' => "way",
                _ => "relation",
            }),
            None => link.clone(),
        };
        osm.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| u.open_uri(&osm_link)));
        self.page.append(&actions);

        let info = ui::vbox(0);
        if !p.sub.is_empty() {
            info.append(&self.info("location_on", &p.sub, None));
        }
        info.append(&self.info("pin_drop", &format!("{:.5}, {:.5}", p.lat, p.lon), None));
        self.page.append(&info);

        // What OpenStreetMap knows of it; a dropped pin's address
        let u = self.clone();
        glib::spawn_future_local(async move {
            if let Some(osm) = p.osm {
                let r = get(&u.session, &geo::details_url(osm, &lang())).await;
                if u.page_n.get() != n {
                    return;
                }
                for (icon, text, link) in r.map(|t| geo::parse_details(&t)).unwrap_or_default() {
                    info.append(&u.info(icon, &text, link));
                }
            } else if p.name == DROPPED {
                let r = get(&u.session, &geo::reverse_url(p.lat, p.lon, &lang())).await;
                if u.page_n.get() != n {
                    return;
                }
                if let Some(here) = r.ok().and_then(|t| geo::parse_places(&t).into_iter().next()) {
                    let at = [here.name.as_str(), here.sub.as_str()].iter().filter(|s| !s.is_empty()).cloned().collect::<Vec<_>>().join(", ");
                    info.prepend(&u.info("location_on", &at, None));
                    if let Some(pl) = u.place.borrow_mut().as_mut() {
                        pl.sub = at;
                    }
                }
            }
        });
    }

    /// A line of a place's page: a link opened, else the text copied
    fn info(self: &Rc<Self>, icon: &str, text: &str, link: Option<String>) -> gtk::Button {
        let r = ui::hbox(16);
        r.append(&ui::icon(icon));
        let l = ui::label(text, &[]);
        l.set_wrap(true);
        l.set_hexpand(true);
        r.append(&l);
        let b = gtk::Button::builder().child(&r).tooltip_text(if link.is_some() { "Open" } else { "Copy" }).build();
        b.add_css_class("info");
        let text = text.to_string();
        b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| match &link {
            Some(l) => u.open_uri(l),
            None => u.copy(&text),
        }));
        b
    }

    fn drop_pin(self: &Rc<Self>, lat: f64, lon: f64) {
        if self.in_directions() {
            // (directions open: the pin's where you're going)
            let p = Place { name: format!("{lat:.5}, {lon:.5}"), sub: String::new(), kind: String::new(), lat, lon, zoom: 17.0, osm: None };
            self.set_end(if self.from.borrow().is_none() { Target::From } else { Target::To }, Some(p));
            self.route();
            return;
        }
        self.results.borrow_mut().clear();
        let zoom = self.viewport.zoom_level().max(15.0);
        self.show_place(Place { name: DROPPED.into(), sub: String::new(), kind: String::new(), lat, lon, zoom, osm: None }, false);
    }

    /// Where you are: the blue dot, then `then`
    fn locate(self: &Rc<Self>, then: impl FnOnce(&Rc<Ui>, Option<(f64, f64, f64)>) + 'static) {
        let u = self.clone();
        glib::spawn_future_local(async move {
            let r = locate::locate().await;
            match &r {
                &Ok((lat, lon, acc)) => {
                    u.me.set(Some((lat, lon, acc)));
                    u.me_layer.remove_all();
                    let dot = gtk::Box::new(gtk::Orientation::Horizontal, 0);
                    dot.add_css_class("me");
                    dot.set_tooltip_text(Some(&format!("You're here (within {})", geo::distance(acc))));
                    dot.update_property(&[gtk::accessible::Property::Label("You're here")]);
                    let m = shumate::Marker::new();
                    m.set_child(Some(&dot));
                    m.set_location(lat, lon);
                    u.me_layer.add_marker(&m);
                }
                Err(e) => u.toast(&format!("Your location isn't known: {e}")),
            }
            then(&u, r.ok());
        });
    }

    /// "Your location" as From or To, found first if it isn't yet
    fn use_me(self: &Rc<Self>, t: Target) {
        if let Some(at) = self.me.get() {
            self.set_end(t, Some(me_place(at)));
            self.route();
            return;
        }
        let e = if t == Target::From { self.from_entry.clone() } else { self.to_entry.clone() };
        e.set_placeholder_text(Some("Finding your location…"));
        self.locate(move |u, at| {
            e.set_placeholder_text(Some(if t == Target::From { "Choose a starting point" } else { "Choose a destination" }));
            let empty = if t == Target::From { u.from.borrow().is_none() } else { u.to.borrow().is_none() };
            if let Some(at) = at
                && empty
                && e.text().is_empty()
            {
                u.set_end(t, Some(me_place(at)));
                u.route();
            }
        });
    }

    fn set_end(&self, t: Target, p: Option<Place>) {
        let (cell, e) = if t == Target::From { (&self.from, &self.from_entry) } else { (&self.to, &self.to_entry) };
        let text = p.as_ref().map(|p| p.name.clone()).unwrap_or_default();
        cell.replace(p);
        self.quiet.set(true);
        e.set_text(&text);
        self.quiet.set(false);
    }

    fn directions(self: &Rc<Self>, to: Option<Place>) {
        self.bump();
        self.open(true);
        self.show_sugg(false);
        self.head.set_visible_child_name("route");
        if to.is_some() {
            self.set_end(Target::To, to);
        }
        self.page_head("Directions", None);
        if self.from.borrow().is_none() {
            self.use_me(Target::From);
        }
        if self.from.borrow().is_some() && self.to.borrow().is_some() {
            self.route();
        } else {
            self.say("Choose where from and where to (type a place, or right-click the map)");
            self.focus_field();
        }
    }

    fn close_directions(self: &Rc<Self>) {
        self.clear_routes();
        self.head.set_visible_child_name("search");
        let p = self.place.borrow().clone();
        match p {
            Some(p) => self.show_place(p, false),
            None => self.close_all(),
        }
    }

    fn clear_routes(&self) {
        for l in self.paths.borrow_mut().drain(..) {
            self.map.remove_overlay_layer(&l);
        }
        self.routes.borrow_mut().clear();
    }

    /// The routes from From to To, the quickest drawn and chosen
    fn route(self: &Rc<Self>) {
        let (Some(a), Some(b)) = (self.from.borrow().clone(), self.to.borrow().clone()) else { return };
        if !self.in_directions() {
            return;
        }
        let n = self.bump();
        self.clear_routes();
        self.pins.remove_all();
        self.pins.add_marker(&self.marker(&a, "trip_origin", "start"));
        self.pins.add_marker(&self.pin(&b));
        self.page_head("Directions", None);
        self.say("Finding routes…");
        let url = geo::route_url(self.travel.get(), (a.lat, a.lon), (b.lat, b.lon));
        let u = self.clone();
        glib::spawn_future_local(async move {
            let r = get(&u.session, &url).await.and_then(|t| geo::parse_routes(&t));
            if u.page_n.get() != n {
                return;
            }
            u.page_head("Directions", None);
            match r {
                Ok(rs) if !rs.is_empty() => {
                    u.routes.replace(rs);
                    u.chosen.set(0);
                    u.draw_routes(true);
                }
                Ok(_) => u.say("There's no way there this way"),
                Err(e) => u.say(&format!("Couldn't find a route: {e}")),
            }
        });
    }

    /// The routes on the map (the chosen one on top, in the theme's colour) and in the panel, its turns under them
    fn draw_routes(self: &Rc<Self>, fit: bool) {
        for l in self.paths.borrow_mut().drain(..) {
            self.map.remove_overlay_layer(&l);
        }
        let routes = self.routes.borrow().clone();
        let chosen = self.chosen.get().min(routes.len().saturating_sub(1));
        let grey = gdk::RGBA::new(0.55, 0.57, 0.62, 1.0);
        let edge = gdk::RGBA::new(0.0, 0.0, 0.0, 0.45);
        let order = (0..routes.len()).filter(|&i| i != chosen).chain([chosen]);
        for i in order {
            let l = shumate::PathLayer::new(&self.viewport);
            l.set_stroke_width(if i == chosen { 7.0 } else { 6.0 });
            l.set_stroke_color(Some(&if i == chosen { self.tint.color() } else { grey }));
            l.set_outline_width(1.5);
            l.set_outline_color(Some(&edge));
            for (lat, lon) in &routes[i].line {
                l.add_node(&shumate::Coordinate::new_full(*lat, *lon));
            }
            self.map.insert_overlay_layer_behind(&l, &self.saved_layer);
            self.paths.borrow_mut().push(l);
        }
        if fit && let Some((lat, lon, z)) = geo::fit(&routes[chosen].line) {
            self.fly(lat, lon, z);
        }

        self.page_head("Directions", None);
        let list = ui::vbox(4);
        for (i, r) in routes.iter().enumerate() {
            let v = ui::vbox(2);
            let top = ui::hbox(12);
            let t = ui::label(&geo::duration(r.seconds), &["big"]);
            t.set_hexpand(true);
            top.append(&t);
            top.append(&ui::label(&geo::distance(r.metres), &["dim"]));
            v.append(&top);
            if !r.via.is_empty() {
                v.append(&ui::label(&format!("via {}", r.via), &["sub"]));
            }
            let b = item(&v);
            if i == chosen {
                b.add_css_class("chosen");
            }
            b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
                u.chosen.set(i);
                u.draw_routes(false);
            }));
            list.append(&b);
        }
        self.page.append(&list);
        self.page.append(&ui::section("Steps"));
        let steps = ui::vbox(0);
        for s in &routes[chosen].steps {
            let r = ui::hbox(16);
            r.set_margin_start(8);
            r.set_margin_top(6);
            r.set_margin_bottom(6);
            let i = ui::icon(s.icon);
            i.add_css_class("dim");
            r.append(&i);
            r.append(&ui::words(&s.text, &if s.metres > 0.0 { geo::distance(s.metres) } else { String::new() }));
            steps.append(&r);
        }
        self.page.append(&steps);
    }

    /// Places of a kind in the part of the map you see
    fn nearby(self: &Rc<Self>, i: usize) {
        let (name, icon, tag) = geo::NEARBY[i];
        let Some(m) = self.map.map() else { return };
        let x0 = if self.is_open() { self.side.width() as f64 } else { 0.0 };
        let (north, west) = self.viewport.widget_coords_to_location(&m, x0, 0.0);
        let (south, east) = self.viewport.widget_coords_to_location(&m, m.width() as f64, m.height() as f64);
        let bbox = (south, west, north, east);
        self.results.borrow_mut().clear();
        self.place.replace(None);
        self.head.set_visible_child_name("search");
        let n = self.bump();
        self.open(true);
        self.show_sugg(false);
        self.page_head(name, None);
        self.say(&format!("Looking for {} here…", name.to_lowercase()));
        let u = self.clone();
        glib::spawn_future_local(async move {
            let kind = name.trim_end_matches('s');
            let r = match get(&u.overpass, &geo::nearby_url(tag, bbox)).await {
                Ok(t) => Ok(geo::parse_nearby(&t, name)),
                Err(_) => {
                    let r = get(&u.session, &geo::nearby_fallback_url(tag, bbox)).await;
                    if r.is_ok() && u.page_n.get() == n {
                        u.toast("OpenStreetMap's nearby search is busy: only places with the word in their name shown");
                    }
                    r.map(|t| geo::parse_places(&t).into_iter().map(|p| Place { kind: kind.to_string(), ..p }).collect())
                }
            };
            if u.page_n.get() != n {
                return;
            }
            match r {
                Ok(ps) if !ps.is_empty() => u.show_results(format!("{name} here"), ps, icon, false),
                Ok(_) => {
                    u.page_head(name, None);
                    u.say(&format!("No {} in this part of the map", name.to_lowercase()));
                }
                Err(e) => {
                    u.page_head(name, None);
                    u.say(&format!("Couldn't look: {e}"));
                }
            }
        });
    }

    fn is_saved(&self, p: &Place) -> bool {
        self.saved.borrow().iter().any(|s| (s.lat - p.lat).abs() < 1e-6 && (s.lon - p.lon).abs() < 1e-6)
    }

    /// Saved, or no longer; whether it is now
    fn toggle_saved(self: &Rc<Self>, p: &Place) -> bool {
        let now = !self.is_saved(p);
        if now {
            self.saved.borrow_mut().push(p.clone());
        } else {
            self.saved.borrow_mut().retain(|s| (s.lat - p.lat).abs() >= 1e-6 || (s.lon - p.lon).abs() >= 1e-6);
        }
        self.write_saved();
        now
    }

    fn write_saved(self: &Rc<Self>) {
        let f = saved_file();
        let r = std::fs::create_dir_all(f.parent().unwrap_or(&f)).and_then(|_| std::fs::write(&f, geo::write_saved(&self.saved.borrow())));
        if let Err(e) = r {
            self.toast(&format!("Couldn't keep your saved places: {e}"));
        }
        self.draw_saved();
    }

    fn draw_saved(self: &Rc<Self>) {
        self.saved_layer.remove_all();
        for p in self.saved.borrow().iter() {
            self.saved_layer.add_marker(&self.marker(p, "star", "star"));
        }
    }

    fn show_saved(self: &Rc<Self>) {
        self.bump();
        self.open(true);
        self.show_sugg(false);
        self.head.set_visible_child_name("search");
        self.page_head("Saved", None);
        if self.saved.borrow().is_empty() {
            self.say("Places you save show here, and as stars on the map");
            return;
        }
        let list = ui::vbox(0);
        for (i, p) in self.saved.borrow().iter().enumerate() {
            let line = ui::hbox(12);
            let star = ui::icon("star");
            star.add_css_class("dim");
            line.append(&star);
            line.append(&ui::words(&p.name, &p.sub));
            let open = item(&line);
            open.set_hexpand(true);
            open.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
                let p = u.saved.borrow().get(i).cloned();
                if let Some(p) = p {
                    u.results.borrow_mut().clear();
                    u.show_place(p, true);
                }
            }));
            let r = ui::hbox(4);
            r.append(&open);
            let rm = ui::icon_button("delete", "Remove from saved");
            rm.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
                if i < u.saved.borrow().len() {
                    u.saved.borrow_mut().remove(i);
                    u.write_saved();
                    u.show_saved();
                }
            }));
            r.append(&rm);
            list.append(&r);
        }
        self.page.append(&list);
    }
}
