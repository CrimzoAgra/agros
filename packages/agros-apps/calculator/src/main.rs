//! Calculator: AgrOS's calculator (in GNOME Calculator's place) in Caelestia's style. Type a sum (or tap the keys) and
//! its answer shows as you type; Enter or = keeps it in the history above, where a click puts an answer back in. The
//! maths, units and currencies are libqalculate's, as in Caelestia's launcher. Three modes, the last one kept: Basic,
//! Scientific (trigonometry in degrees or radians, logarithms, powers) and Programmer (hexadecimal, decimal, octal and
//! binary side by side, bitwise operators). Its window is a portrait one, floating (apps.lua), in any mode.

mod qalc;

use gtk::{gdk, glib, prelude::*};
use qalc::Opts;
use std::{cell::Cell, path::PathBuf, rc::Rc};

const APP_ID: &str = "org.agros.Calculator";
/// How long a sum may take while typing (the answer below it) and on Enter, in milliseconds
const LIVE_MS: i32 = 150;
const ENTER_MS: i32 = 5000;

#[derive(Clone, Copy, PartialEq, Debug)]
enum Mode {
    Basic,
    Scientific,
    Programmer,
}
const MODES: [(Mode, &str); 3] = [(Mode::Basic, "Basic"), (Mode::Scientific, "Scientific"), (Mode::Programmer, "Programmer")];
/// The Programmer mode's bases, as its rows show them
const BASES: [(i32, &str); 4] = [(16, "HEX"), (10, "DEC"), (8, "OCT"), (2, "BIN")];

/// What's kept between runs: the mode, degrees or radians, the Programmer mode's base
#[derive(Clone, Copy, PartialEq, Debug)]
struct Kept {
    mode: Mode,
    degrees: bool,
    base: i32,
}
impl Default for Kept {
    fn default() -> Self {
        Kept { mode: Mode::Basic, degrees: true, base: 10 }
    }
}
impl Kept {
    /// "mode degrees base" ("scientific deg 10"); anything else: the default
    fn parse(text: &str) -> Kept {
        let mut w = text.split_whitespace();
        let d = Kept::default();
        let mode = match w.next() {
            Some("scientific") => Mode::Scientific,
            Some("programmer") => Mode::Programmer,
            _ => Mode::Basic,
        };
        let degrees = w.next() != Some("rad");
        let base = w.next().and_then(|b| b.parse().ok()).filter(|b| BASES.iter().any(|(x, _)| x == b)).unwrap_or(d.base);
        Kept { mode, degrees, base }
    }
    fn text(&self) -> String {
        let mode = match self.mode {
            Mode::Basic => "basic",
            Mode::Scientific => "scientific",
            Mode::Programmer => "programmer",
        };
        format!("{mode} {} {}\n", if self.degrees { "deg" } else { "rad" }, self.base)
    }
    /// How sums are read and shown in this mode (Programmer: in its base, both ways)
    fn opts(&self) -> Opts {
        match self.mode {
            Mode::Programmer => Opts { degrees: self.degrees, inbase: self.base, outbase: self.base },
            _ => Opts { degrees: self.degrees, ..qalc::DECIMAL },
        }
    }
}
fn kept_file() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| glib::home_dir().join(".local/state"))
        .join("agros/calculator")
}
fn save(k: Kept) {
    let f = kept_file();
    if let Some(d) = f.parent() {
        let _ = std::fs::create_dir_all(d);
    }
    let _ = std::fs::write(f, k.text());
}

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|_| {
        agros_theme::install();
        qalc::init();
    });
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => window(app).present(),
    });
    app.run()
}

/// A key: its label, what it types ("" = a key with its own job, by its label: = AC ⌫ DEG), its style classes, and
/// how many columns it takes
type Key = (&'static str, &'static str, &'static str, i32);

/// The keypad for a mode, five columns; ⌫ as a Material icon, the decimal key in the language's sign
fn keys(mode: Mode, point: &'static str) -> Vec<Vec<Key>> {
    let basic: Vec<Vec<Key>> = vec![
        vec![("AC", "", "tonal", 1), ("(", "(", "", 1), (")", ")", "", 1), ("%", "%", "", 1), ("backspace", "", "tonal icon", 1)],
        vec![("√", "√(", "", 1), ("7", "7", "", 1), ("8", "8", "", 1), ("9", "9", "", 1), ("÷", "÷", "tonal", 1)],
        vec![("x²", "^2", "", 1), ("4", "4", "", 1), ("5", "5", "", 1), ("6", "6", "", 1), ("×", "×", "tonal", 1)],
        vec![("π", "π", "", 1), ("1", "1", "", 1), ("2", "2", "", 1), ("3", "3", "", 1), ("−", "−", "tonal", 1)],
        vec![("xʸ", "^", "", 1), ("0", "0", "", 1), (point, point, "", 1), ("=", "", "filled", 1), ("+", "+", "tonal", 1)],
    ];
    match mode {
        Mode::Basic => basic,
        Mode::Scientific => {
            let mut k: Vec<Vec<Key>> = vec![
                vec![("DEG", "", "tonal", 1), ("sin", "sin(", "", 1), ("cos", "cos(", "", 1), ("tan", "tan(", "", 1), ("e", "e", "", 1)],
                vec![("sin⁻¹", "asin(", "", 1), ("cos⁻¹", "acos(", "", 1), ("tan⁻¹", "atan(", "", 1), ("|x|", "abs(", "", 1), ("1/x", "1/", "", 1)],
                vec![("ln", "ln(", "", 1), ("log", "log10(", "", 1), ("eˣ", "e^", "", 1), ("10ˣ", "10^", "", 1), ("n!", "!", "", 1)],
            ];
            k.extend(basic);
            k
        }
        Mode::Programmer => vec![
            vec![("A", "A", "", 1), ("B", "B", "", 1), ("C", "C", "", 1), ("AND", " & ", "", 1), ("OR", " | ", "", 1)],
            vec![("D", "D", "", 1), ("E", "E", "", 1), ("F", "F", "", 1), ("XOR", " xor ", "", 1), ("NOT", "~", "", 1)],
            vec![("AC", "", "tonal", 1), ("(", "(", "", 1), (")", ")", "", 1), ("mod", " mod ", "", 1), ("backspace", "", "tonal icon", 1)],
            vec![("<<", " << ", "", 1), ("7", "7", "", 1), ("8", "8", "", 1), ("9", "9", "", 1), ("÷", "÷", "tonal", 1)],
            vec![(">>", " >> ", "", 1), ("4", "4", "", 1), ("5", "5", "", 1), ("6", "6", "", 1), ("×", "×", "tonal", 1)],
            vec![("xʸ", "^", "", 1), ("1", "1", "", 1), ("2", "2", "", 1), ("3", "3", "", 1), ("−", "−", "tonal", 1)],
            vec![("x²", "^2", "", 1), ("0", "0", "", 2), ("=", "", "filled", 1), ("+", "+", "tonal", 1)],
        ],
    }
}

/// Whether a key's digit (0-9, A-F) can be typed in `base`; every other key can
fn usable(label: &str, base: i32) -> bool {
    let mut c = label.chars();
    match (c.next(), c.next()) {
        (Some(d), None) => d.to_digit(16).is_none_or(|v| (v as i32) < base),
        _ => true,
    }
}

struct Ui {
    kept: Cell<Kept>,
    entry: gtk::Entry,
    answer: gtk::Label,
    history: gtk::ListBox,
    scroll: gtk::ScrolledWindow,
    grid: gtk::Grid,
    bases: gtk::ListBox,
    point: &'static str,
}

fn window(app: &gtk::Application) -> gtk::ApplicationWindow {
    // (portrait in every mode, tall enough for the Programmer mode's keys and bases)
    let win = gtk::ApplicationWindow::builder()
        .application(app)
        .title("Calculator")
        .default_width(400)
        .default_height(800)
        .build();
    // (no GTK title bar: hyprbars draws the window's)
    win.set_titlebar(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));

    let root = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).margin_top(20)
        .margin_bottom(20).margin_start(20).margin_end(20).build();
    // (the page, as the Settings app's: framed by the window, rounded)
    let page = gtk::Box::new(gtk::Orientation::Vertical, 0);
    page.add_css_class("page");
    page.append(&root);

    // The modes, side by side as the Settings app's few-choice rows
    let modes = gtk::Box::builder().spacing(4).homogeneous(true).build();
    modes.add_css_class("group");
    modes.add_css_class("modes");

    // History: each sum and its answer, newest at the bottom, next to where you type
    let history = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).valign(gtk::Align::End).build();
    history.add_css_class("history");
    history.add_css_class("group");
    let scroll = gtk::ScrolledWindow::builder().vexpand(true).hscrollbar_policy(gtk::PolicyType::Never)
        .child(&history).build();

    let entry = gtk::Entry::builder().xalign(1.0).placeholder_text("0").build();
    entry.add_css_class("mono");
    entry.add_css_class("sum");
    let answer = gtk::Label::builder().xalign(1.0).ellipsize(gtk::pango::EllipsizeMode::Start).build();
    answer.add_css_class("dim");
    answer.add_css_class("mono");
    answer.add_css_class("answer");

    // Programmer: the answer in each base, the one you type in selected (a click picks another)
    let bases = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::Single).build();
    bases.add_css_class("group");
    bases.add_css_class("bases");
    for (_, name) in BASES {
        let b = gtk::Box::new(gtk::Orientation::Horizontal, 12);
        let n = gtk::Label::builder().label(name).width_chars(4).xalign(0.0).build();
        n.add_css_class("sub");
        let v = gtk::Label::builder().xalign(1.0).hexpand(true).ellipsize(gtk::pango::EllipsizeMode::Start).build();
        v.add_css_class("mono");
        b.append(&n);
        b.append(&v);
        bases.append(&gtk::ListBoxRow::builder().child(&b).build());
    }

    let grid = gtk::Grid::builder().row_spacing(8).column_spacing(8).row_homogeneous(true)
        .column_homogeneous(true).vexpand(false).build();

    let point: &'static str = if qalc::decimal_point() == "," { "," } else { "." };
    let ui = Rc::new(Ui {
        kept: Cell::new(std::fs::read_to_string(kept_file()).map(|t| Kept::parse(&t)).unwrap_or_default()),
        entry,
        answer,
        history,
        scroll,
        grid,
        bases,
        point,
    });

    let mut first: Option<gtk::ToggleButton> = None;
    for (mode, name) in MODES {
        let b = gtk::ToggleButton::builder().label(name).build();
        b.set_focusable(false);
        if let Some(f) = &first {
            b.set_group(Some(f));
        } else {
            first = Some(b.clone());
        }
        b.set_active(ui.kept.get().mode == mode);
        b.connect_toggled(glib::clone!(#[weak] ui, move |b| {
            if b.is_active() {
                ui.set(Kept { mode, ..ui.kept.get() });
            }
        }));
        modes.append(&b);
    }

    ui.entry.connect_changed(glib::clone!(#[weak] ui, move |_| ui.live()));
    ui.entry.connect_activate(glib::clone!(#[weak] ui, move |_| ui.equals()));
    // A clicked answer goes back in where the cursor is
    ui.history.connect_row_activated(glib::clone!(#[weak] ui, move |_, row| {
        if let Some(r) = row.widget_name().strip_prefix("=") {
            insert(&ui.entry, r);
        }
    }));
    ui.bases.connect_row_activated(glib::clone!(#[weak] ui, move |_, row| {
        let base = BASES[row.index().max(0) as usize].0;
        let k = ui.kept.get();
        if base == k.base {
            return;
        }
        // (what's typed, rewritten in the new base: the same number)
        let sum = ui.entry.text().trim().to_string();
        if let Ok(r) = qalc::eval(&sum, ENTER_MS, Opts { outbase: base, ..k.opts() })
            && !sum.is_empty()
        {
            ui.entry.set_text(&r);
            ui.entry.set_position(-1);
        }
        ui.set(Kept { base, ..k });
    }));

    // = types nothing: it works the sum out, as Enter does; Esc clears it
    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    keys.connect_key_pressed(glib::clone!(#[weak] ui, #[upgrade_or] glib::Propagation::Proceed,
        move |_, key, _, _| match key {
            gdk::Key::equal | gdk::Key::KP_Equal | gdk::Key::KP_Enter => {
                ui.equals();
                glib::Propagation::Stop
            }
            gdk::Key::Escape => {
                ui.entry.set_text("");
                glib::Propagation::Stop
            }
            _ => glib::Propagation::Proceed,
        }));
    win.add_controller(keys);

    root.append(&modes);
    root.append(&ui.scroll);
    root.append(&ui.entry);
    root.append(&ui.answer);
    root.append(&ui.bases);
    root.append(&ui.grid);
    win.set_child(Some(&page));
    // This app's own sizes, on Caelestia's look
    let css = gtk::CssProvider::new();
    css.load_from_string(
        "entry.sum { font-size: 22pt; min-height: 64px; }\n\
         label.answer { font-size: 14pt; min-height: 24px; padding: 0 16px; }\n\
         label.answer.error { color: @error; font-size: 11pt; }\n\
         button.key { font-size: 15pt; padding: 0; }\n\
         button.key.small { font-size: 12pt; }\n\
         button.key.icon { font-size: 18pt; }\n\
         list.bases > row { padding: 6px 20px; }\n\
         list.bases > row:selected { background-color: @secondaryContainer; color: @onSecondaryContainer; }\n\
         list.bases > row:selected label.sub { color: @onSecondaryContainer; }\n\
         .history label.sum { font-size: 11pt; }\n\
         .history label.result { font-size: 16pt; }\n",
    );
    gtk::style_context_add_provider_for_display(&WidgetExt::display(&win), &css, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
    ui.set(ui.kept.get());
    ui.entry.grab_focus();
    // (the handlers above hold `ui` weakly: the window holds it, until it's destroyed, else it went with this function
    // and no key, mode or base did anything)
    win.connect_destroy(move |_| {
        let _ = &ui;
    });
    win
}

impl Ui {
    /// A mode, angle unit or base chosen: kept, and the keypad and bases shown for it
    fn set(self: &Rc<Self>, k: Kept) {
        self.kept.set(k);
        save(k);
        while let Some(c) = self.grid.first_child() {
            self.grid.remove(&c);
        }
        for (y, row) in keys(k.mode, self.point).into_iter().enumerate() {
            let mut x = 0;
            for (label, types, style, span) in row {
                let b = gtk::Button::with_label(if label == "DEG" && !k.degrees { "RAD" } else { label });
                b.set_size_request(44, 44);
                b.add_css_class("key");
                if label.chars().count() > 2 && label != "backspace" {
                    b.add_css_class("small");
                }
                for c in style.split_whitespace() {
                    b.add_css_class(c);
                }
                match label {
                    "backspace" => b.set_tooltip_text(Some("Delete")),
                    "DEG" => b.set_tooltip_text(Some("Angles in degrees or radians")),
                    _ => {}
                }
                b.set_sensitive(k.mode != Mode::Programmer || usable(label, k.base));
                b.set_focusable(false); // (typing stays in the sum)
                b.connect_clicked(glib::clone!(#[weak(rename_to = ui)] self, move |_| match label {
                    "=" => ui.equals(),
                    "AC" => ui.entry.set_text(""),
                    "backspace" => backspace(&ui.entry),
                    "DEG" => ui.set(Kept { degrees: !ui.kept.get().degrees, ..ui.kept.get() }),
                    _ => insert(&ui.entry, types),
                }));
                self.grid.attach(&b, x, y as i32, span, 1);
                x += span;
            }
        }
        self.bases.set_visible(k.mode == Mode::Programmer);
        if let Some(i) = BASES.iter().position(|(b, _)| *b == k.base) {
            self.bases.select_row(self.bases.row_at_index(i as i32).as_ref());
        }
        self.live();
    }

    /// The answer as you type: nothing while it can't be worked out yet, nor when it's just what you typed; in
    /// Programmer, the number in every base too
    fn live(&self) {
        let k = self.kept.get();
        let text = self.entry.text();
        let sum = text.trim();
        self.answer.remove_css_class("error");
        self.answer.set_text(&match qalc::eval(sum, LIVE_MS, k.opts()) {
            Ok(r) if !sum.is_empty() && r != sum => format!("= {r}"),
            _ => String::new(),
        });
        if k.mode != Mode::Programmer {
            return;
        }
        for (i, (base, _)) in BASES.iter().enumerate() {
            let value = if sum.is_empty() {
                "0".to_string()
            } else {
                qalc::eval(sum, LIVE_MS, Opts { outbase: *base, ..k.opts() }).unwrap_or_default()
            };
            let label = self.bases.row_at_index(i as i32).and_then(|r| r.child()).and_then(|b| b.last_child());
            if let Some(l) = label.and_downcast::<gtk::Label>() {
                l.set_text(&value);
            }
        }
    }

    /// = or Enter: the sum worked out, kept in the history, its answer in its place
    fn equals(&self) {
        let sum = self.entry.text().trim().to_string();
        if sum.is_empty() {
            return;
        }
        match qalc::eval(&sum, ENTER_MS, self.kept.get().opts()) {
            Ok(r) => {
                self.history.append(&history_row(&sum, &r));
                self.entry.set_text(&r);
                self.entry.set_position(-1);
                // (scrolled to the newest once it's laid out)
                let scroll = self.scroll.clone();
                glib::idle_add_local_once(move || {
                    let adj = scroll.vadjustment();
                    adj.set_value(adj.upper());
                });
            }
            Err(e) => {
                self.answer.add_css_class("error");
                self.answer.set_text(&e);
            }
        }
    }
}

/// One finished sum in the history: the sum small, its answer large; the answer kept in the row's name for a click
fn history_row(sum: &str, result: &str) -> gtk::ListBoxRow {
    let b = gtk::Box::new(gtk::Orientation::Vertical, 2);
    let s = gtk::Label::builder().label(sum).xalign(1.0).wrap(true).wrap_mode(gtk::pango::WrapMode::WordChar).build();
    s.add_css_class("dim");
    s.add_css_class("mono");
    s.add_css_class("sum");
    let r = gtk::Label::builder().label(format!("= {result}")).xalign(1.0).wrap(true)
        .wrap_mode(gtk::pango::WrapMode::WordChar).build();
    r.add_css_class("mono");
    r.add_css_class("result");
    b.append(&s);
    b.append(&r);
    let row = gtk::ListBoxRow::builder().child(&b).activatable(true).build();
    row.set_widget_name(&format!("={result}"));
    row.set_tooltip_text(Some("Use this answer"));
    row
}

/// Types `text` at the cursor (over the selection), the cursor after it
fn insert(entry: &gtk::Entry, text: &str) {
    if let Some((a, b)) = entry.selection_bounds() {
        entry.delete_text(a, b);
    }
    let mut pos = entry.position();
    entry.insert_text(text, &mut pos);
    entry.set_position(pos);
}

/// The selection, or the character before the cursor
fn backspace(entry: &gtk::Entry) {
    match entry.selection_bounds() {
        Some((a, b)) => entry.delete_text(a, b),
        None => {
            let p = entry.position();
            if p > 0 {
                entry.delete_text(p - 1, p);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kept_settings_read_back_and_bad_ones_default() {
        let k = Kept { mode: Mode::Programmer, degrees: false, base: 16 };
        assert_eq!(Kept::parse(&k.text()), k);
        assert_eq!(Kept::parse("scientific deg 7"), Kept { mode: Mode::Scientific, ..Kept::default() });
        assert_eq!(Kept::parse(""), Kept::default());
    }

    #[test]
    fn every_mode_fills_five_columns_and_digits_follow_the_base() {
        for (m, _) in MODES {
            for row in keys(m, ",") {
                assert_eq!(row.iter().map(|k| k.3).sum::<i32>(), 5, "{m:?}");
            }
        }
        assert!(usable("1", 2) && !usable("2", 2) && !usable("8", 8) && usable("F", 16) && !usable("A", 10));
        assert!(usable("AND", 2) && usable("+", 2));
    }
}
