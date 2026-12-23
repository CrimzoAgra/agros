//! System Logs: AgrOS's journal viewer (in GNOME Logs' place) in Caelestia's style. What happened on this PC, newest
//! first: important things (errors and worse), everything, your apps', the system's, the kernel's and hardware's, or
//! security's (logins, sudo, polkit); for this boot or an earlier one; searched. A click on one shows all of it.
//! Read through journalctl (journal.rs): what your account may read (an administrator's: the whole system's).

mod journal;

use gtk::{gdk, gio, glib, prelude::*};
use journal::{Entry, PRIORITIES, SHOWS};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
};

const APP_ID: &str = "org.agros.Logs";
/// How many entries a load shows, and how many more "Show more" adds
const PAGE: usize = 500;

fn main() -> glib::ExitCode {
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

/// journalctl's output and its complaints, or why it couldn't run
async fn journalctl(args: &[String]) -> Result<(String, String), String> {
    let mut argv: Vec<&std::ffi::OsStr> = vec!["journalctl".as_ref()];
    argv.extend(args.iter().map(std::ffi::OsStr::new));
    let p = gio::Subprocess::newv(&argv, gio::SubprocessFlags::STDOUT_PIPE | gio::SubprocessFlags::STDERR_PIPE)
        .map_err(|e| e.message().to_string())?;
    let (out, err) = p.communicate_utf8_future(None).await.map_err(|e| e.message().to_string())?;
    Ok((out.map(|s| s.to_string()).unwrap_or_default(), err.map(|s| s.to_string()).unwrap_or_default()))
}

/// When, as a row says it: the time alone today, the day too before
fn when(usec: i64, full: bool) -> String {
    let Ok(t) = glib::DateTime::from_unix_local(usec / 1_000_000) else { return String::new() };
    let today = glib::DateTime::now_local().map(|n| n.ymd() == t.ymd()).unwrap_or(false);
    let f = if full {
        "%A, %e %B %Y, %H:%M:%S"
    } else if today {
        "%H:%M:%S"
    } else {
        "%e %b, %H:%M"
    };
    t.format(f).map(|s| s.trim().replace("  ", " ")).unwrap_or_default()
}

struct Ui {
    win: gtk::ApplicationWindow,
    list: gtk::ListBox,
    status: gtk::Label,
    more: gtk::Button,
    show: gtk::DropDown,
    boot: gtk::DropDown,
    search: gtk::SearchEntry,
    boot_ids: RefCell<Vec<String>>,
    count: Cell<usize>,
    /// The latest load's number: an older one finishing after it is dropped
    generation: Cell<u64>,
    entries: RefCell<Vec<Entry>>,
}

fn window(app: &gtk::Application) -> gtk::ApplicationWindow {
    let win = gtk::ApplicationWindow::builder().application(app).title("System Logs").default_width(960).default_height(720).build();
    // (no GTK title bar: hyprbars draws the window's)
    win.set_titlebar(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));

    let show = gtk::DropDown::from_strings(&SHOWS.map(|(_, n)| n));
    show.set_tooltip_text(Some("What to show"));
    let boot = gtk::DropDown::from_strings(&["This boot"]);
    boot.set_tooltip_text(Some("Since which start"));
    let search = gtk::SearchEntry::builder().placeholder_text("Search (Ctrl+F)").hexpand(true).search_delay(400).build();
    let refresh = gtk::Button::builder().label("refresh").tooltip_text("Refresh (Ctrl+R)").build();
    refresh.add_css_class("icon");
    let top = gtk::Box::new(gtk::Orientation::Horizontal, 8);
    top.append(&show);
    top.append(&boot);
    top.append(&search);
    top.append(&refresh);

    let status = gtk::Label::builder().wrap(true).xalign(0.0).visible(false).margin_start(8).build();
    status.add_css_class("sub");
    let list = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::None).valign(gtk::Align::Start).build();
    list.add_css_class("group");
    list.add_css_class("log");
    let more = gtk::Button::builder().label("Show more").halign(gtk::Align::Center).margin_top(12).visible(false).build();
    let column = gtk::Box::new(gtk::Orientation::Vertical, 0);
    column.append(&list);
    column.append(&more);
    let scroll = gtk::ScrolledWindow::builder().vexpand(true).hscrollbar_policy(gtk::PolicyType::Never).child(&column).build();

    let root = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(12).margin_top(20).margin_bottom(20)
        .margin_start(20).margin_end(20).build();
    root.append(&top);
    root.append(&status);
    root.append(&scroll);
    let page = gtk::Box::new(gtk::Orientation::Vertical, 0);
    page.add_css_class("page");
    page.append(&root);
    win.set_child(Some(&page));
    style(&win);

    let ui = Rc::new(Ui {
        win: win.clone(),
        list,
        status,
        more,
        show,
        boot,
        search,
        boot_ids: RefCell::new(Vec::new()),
        count: Cell::new(PAGE),
        generation: Cell::new(0),
        entries: RefCell::new(Vec::new()),
    });

    let again = |ui: &Rc<Ui>| {
        ui.count.set(PAGE);
        ui.load();
    };
    ui.show.connect_selected_notify(glib::clone!(#[weak] ui, move |_| again(&ui)));
    ui.boot.connect_selected_notify(glib::clone!(#[weak] ui, move |_| again(&ui)));
    ui.search.connect_search_changed(glib::clone!(#[weak] ui, move |_| again(&ui)));
    refresh.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.load()));
    ui.more.connect_clicked(glib::clone!(#[weak] ui, move |_| {
        ui.count.set(ui.count.get() + PAGE);
        ui.load();
    }));
    ui.list.connect_row_activated(glib::clone!(#[weak] ui, move |_, row| ui.toggle(row)));
    let keys = gtk::EventControllerKey::new();
    keys.connect_key_pressed(glib::clone!(#[weak] ui, #[upgrade_or] glib::Propagation::Proceed, move |_, key, _, mods| {
        if !mods.contains(gdk::ModifierType::CONTROL_MASK) {
            return glib::Propagation::Proceed;
        }
        match key {
            gdk::Key::f => {
                ui.search.grab_focus();
            }
            gdk::Key::r => ui.load(),
            _ => return glib::Propagation::Proceed,
        }
        glib::Propagation::Stop
    }));
    win.add_controller(keys);

    ui.load_boots();
    ui.load();
    // (the handlers above hold `ui` weakly: the window holds it, until it's destroyed)
    win.connect_destroy(glib::clone!(#[strong] ui, move |_| {
        let _ = &ui;
    }));
    win
}

impl Ui {
    /// The boots to pick from: this one, the one before, then each earlier one by when it started
    fn load_boots(self: &Rc<Self>) {
        let ui = self.clone();
        glib::spawn_future_local(async move {
            let Ok((out, _)) = journalctl(&["--list-boots".into(), "--output=json".into(), "--no-pager".into()]).await else { return };
            let boots = journal::parse_boots(&out);
            if boots.len() < 2 {
                return;
            }
            let names: Vec<String> = boots
                .iter()
                .enumerate()
                .map(|(i, (_, first, last))| match i {
                    0 => "This boot".to_string(),
                    1 => "Previous boot".to_string(),
                    _ => format!("{} – {}", when(*first, false), when(*last, false)),
                })
                .collect();
            *ui.boot_ids.borrow_mut() = boots.into_iter().map(|(id, _, _)| id).collect();
            // (the list replaced, this boot still picked: it loads once more, the same boot)
            let model = gtk::StringList::new(&names.iter().map(String::as_str).collect::<Vec<_>>());
            ui.boot.set_model(Some(&model));
            ui.boot.set_selected(0);
        });
    }

    fn load(self: &Rc<Self>) {
        let g = self.generation.get() + 1;
        self.generation.set(g);
        let show = SHOWS[(self.show.selected() as usize).min(SHOWS.len() - 1)].0;
        let i = self.boot.selected() as usize;
        let boot = if i == 0 { None } else { self.boot_ids.borrow().get(i).cloned() };
        let search = self.search.text().to_string();
        let args = journal::args(show, boot.as_deref(), &search, self.count.get());
        let ui = self.clone();
        glib::spawn_future_local(async move {
            let result = journalctl(&args).await;
            if ui.generation.get() != g {
                return;
            }
            match result {
                Ok((out, err)) => {
                    let entries: Vec<Entry> = out.lines().filter_map(journal::parse).collect();
                    let note = if entries.is_empty() {
                        if search.trim().is_empty() { "Nothing here." } else { "Nothing matches." }.to_string()
                    } else if err.contains("not seeing messages from other users and the system") {
                        "Only your own: the system's are for administrators.".to_string()
                    } else {
                        String::new()
                    };
                    ui.status.set_text(&note);
                    ui.status.set_visible(!note.is_empty());
                    ui.more.set_visible(entries.len() >= ui.count.get());
                    *ui.entries.borrow_mut() = entries;
                    ui.render();
                }
                Err(e) => {
                    ui.status.set_text(&format!("Couldn't read the journal: {e}"));
                    ui.status.set_visible(true);
                }
            }
        });
    }

    fn render(&self) {
        while let Some(c) = self.list.first_child() {
            self.list.remove(&c);
        }
        for (i, e) in self.entries.borrow().iter().enumerate() {
            let line = gtk::Box::new(gtk::Orientation::Horizontal, 12);
            // (errors and worse, and warnings, marked: the rest plain)
            let mark = match e.priority {
                0..=3 => Some(("error", "error")),
                4 => Some(("warning", "warn")),
                _ => None,
            };
            let icon = gtk::Label::new(mark.map(|m| m.0));
            icon.add_css_class("icon");
            icon.add_css_class("mark");
            if let Some((_, c)) = mark {
                icon.add_css_class(c);
            }
            let words = gtk::Box::builder().orientation(gtk::Orientation::Vertical).hexpand(true).build();
            let first_line = e.message.lines().next().unwrap_or("");
            let msg = gtk::Label::builder().label(first_line).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build();
            let who = match (e.process.is_empty(), e.unit.is_empty()) {
                (false, false) => format!("{} · {}", e.process, e.unit),
                (false, true) => e.process.clone(),
                _ => e.unit.clone(),
            };
            let sub = gtk::Label::builder().label(&who).xalign(0.0).ellipsize(gtk::pango::EllipsizeMode::End).build();
            sub.add_css_class("sub");
            words.append(&msg);
            words.append(&sub);
            let t = gtk::Label::new(Some(&when(e.time, false)));
            t.add_css_class("sub");
            t.add_css_class("mono");
            t.set_valign(gtk::Align::Start);
            line.append(&icon);
            line.append(&words);
            line.append(&t);
            let b = gtk::Box::new(gtk::Orientation::Vertical, 8);
            b.append(&line);
            let row = gtk::ListBoxRow::builder().child(&b).build();
            row.set_widget_name(&i.to_string());
            row.set_tooltip_text(Some("Show all of it"));
            self.list.append(&row);
        }
    }

    /// A row opened (the whole message, selectable, and where it came from) or closed again; made when first opened
    fn toggle(&self, row: &gtk::ListBoxRow) {
        let Some(b) = row.child().and_downcast::<gtk::Box>() else { return };
        if let Some(detail) = b.first_child().and_then(|l| l.next_sibling()) {
            detail.set_visible(!detail.is_visible());
            return;
        }
        let Some(e) = row.widget_name().parse::<usize>().ok().and_then(|i| self.entries.borrow().get(i).cloned()) else { return };
        let detail = gtk::Box::builder().orientation(gtk::Orientation::Vertical).spacing(8).margin_start(34).build();
        let text = gtk::Label::builder().label(&e.message).xalign(0.0).wrap(true).wrap_mode(gtk::pango::WrapMode::WordChar)
            .selectable(true).build();
        text.add_css_class("mono");
        text.add_css_class("message");
        detail.append(&text);
        let facts = gtk::Grid::builder().column_spacing(16).row_spacing(2).build();
        let pid = if e.pid.is_empty() { String::new() } else { format!(" ({})", e.pid) };
        for (y, (k, v)) in [
            ("When", when(e.time, true)),
            ("Priority", PRIORITIES[e.priority as usize].to_string()),
            ("Process", format!("{}{pid}", e.process)),
            ("Unit", e.unit.clone()),
        ]
        .into_iter()
        .filter(|(_, v)| !v.trim().is_empty())
        .enumerate()
        {
            let kl = gtk::Label::builder().label(k).xalign(0.0).build();
            kl.add_css_class("sub");
            let vl = gtk::Label::builder().label(&v).xalign(0.0).selectable(true).wrap(true).build();
            facts.attach(&kl, 0, y as i32, 1, 1);
            facts.attach(&vl, 1, y as i32, 1, 1);
        }
        detail.append(&facts);
        let copy = gtk::Button::builder().label("Copy").halign(gtk::Align::Start).build();
        let message = e.message.clone();
        copy.connect_clicked(glib::clone!(#[weak(rename_to = win)] self.win, move |_| win.clipboard().set_text(&message)));
        detail.append(&copy);
        b.append(&detail);
    }
}

/// This app's own sizes, on Caelestia's look
fn style(win: &gtk::ApplicationWindow) {
    let css = gtk::CssProvider::new();
    css.load_from_string(
        "list.log > row { padding: 10px 20px; }\n\
         .icon.mark { font-size: 15pt; min-width: 22px; }\n\
         .icon.mark.error { color: @error; }\n\
         .icon.mark.warn { color: @tertiary; }\n\
         label.message { font-size: 11pt; }\n\
         dropdown > button { padding: 0 12px 0 16px; }\n",
    );
    gtk::style_context_add_provider_for_display(&WidgetExt::display(win), &css, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}
