//! Archives: AgrOS's archive manager (in GNOME's Archives', File Roller's, place) in Caelestia's style. An archive's
//! folders browsed; all of it extracted where you pick (as a double-click does: one folder inside kept as it is, else
//! the files in a folder named after it: agros-extract), or the items picked (Ctrl+click) with their paths; a file in
//! it opened (double-click) in its app; a password asked for when one's needed. And File Roller's arguments, as
//! Thunar's Extract Here, Extract To and Compress give them: Compress packs the files picked as zip, 7z, tar.gz or
//! tar.xz, locked with a password if you like.
//!   agros-archives [<archive>...]
//!   agros-archives --extract-here [--extract-to=<folder>] <archive>...   (no window: beside each, not opened after)
//!   agros-archives --extract [--default-dir=<folder>] <archive>...       (a folder asked for, then as Extract)
//!   agros-archives --add [--default-dir=<folder>] <file>...              (Compress)

mod archive;

use agros_theme::ui;
use archive::Entry;
use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    path::{Path, PathBuf},
    rc::Rc,
};

const APP_ID: &str = "org.agros.Archives";

/// What it was asked to do
enum Job {
    Browse(Vec<PathBuf>),
    ExtractTo(Option<PathBuf>, Vec<PathBuf>),
    Compress(Option<PathBuf>, Vec<PathBuf>),
}

fn main() -> glib::ExitCode {
    let (mut here, mut to, mut add, mut extract, mut dir, mut files) = (false, None, false, false, None, Vec::new());
    for a in std::env::args().skip(1) {
        match a.as_str() {
            "--extract-here" => here = true,
            "--add" => add = true,
            "--extract" => extract = true,
            "--force" | "--notify" => {}
            _ if a.starts_with("--extract-to=") => to = Some(a["--extract-to=".len()..].to_string()),
            _ if a.starts_with("--default-dir=") => dir = Some(PathBuf::from(&a["--default-dir=".len()..])),
            _ if a.starts_with("--") => {
                eprintln!("agros-archives: {a}: not an option");
                return glib::ExitCode::from(2);
            }
            _ => files.push(PathBuf::from(a)),
        }
    }
    if here {
        // (Extract Here: agros-extract does it, as a double-click does, the folder not opened after)
        let mut c = std::process::Command::new("agros-extract");
        c.arg("--no-open");
        if let Some(t) = to {
            c.arg(format!("--to={t}"));
        }
        let ok = c.arg("--").args(&files).status().is_ok_and(|s| s.success());
        return glib::ExitCode::from(if ok { 0 } else { 1 });
    }
    let job = Rc::new(RefCell::new(Some(if add {
        Job::Compress(dir, files)
    } else if extract {
        Job::ExtractTo(dir, files)
    } else {
        Job::Browse(files)
    })));
    // (each run its own: its own window or question, as File Roller is)
    let app = gtk::Application::builder().application_id(APP_ID).flags(gio::ApplicationFlags::NON_UNIQUE).build();
    app.connect_startup(|_| agros_theme::install());
    app.connect_activate(move |app| match job.take() {
        Some(Job::Browse(files)) if !files.is_empty() => files.iter().for_each(|f| Browser::new(app, Some(f)).win.present()),
        Some(Job::ExtractTo(dir, files)) => extract_to(app, dir, files),
        Some(Job::Compress(dir, files)) => compress(app, dir, files),
        _ => Browser::new(app, None).win.present(),
    });
    // (its own arguments read above: GTK given none)
    app.run_with_args(&["agros-archives"])
}

/// A tool run (in the C locale's words, UTF-8 names; a password agros-extract needs passed in)
async fn run(argv: &[String], cwd: Option<&Path>, pw: &str) -> (bool, String) {
    let mut env = vec![("LC_ALL", "C.UTF-8")];
    if !pw.is_empty() {
        env.push(("AGROS_EXTRACT_PASSWORD", pw));
    }
    ui::run(argv, cwd, &env).await
}

/// A folder picked (`then` given it)
fn pick_folder(parent: Option<&gtk::Window>, start: Option<&Path>, then: impl FnOnce(PathBuf) + 'static) {
    let d = gtk::FileDialog::builder().title("Extract to").accept_label("Extract here").modal(true).build();
    if let Some(s) = start {
        d.set_initial_folder(Some(&gio::File::for_path(s)));
    }
    d.select_folder(parent, gio::Cancellable::NONE, move |r| {
        if let Some(p) = r.ok().and_then(|f| f.path()) {
            then(p);
        }
    });
}

/// Thunar's Extract To: a folder asked for, then each archive into it as a double-click does
fn extract_to(app: &gtk::Application, dir: Option<PathBuf>, files: Vec<PathBuf>) {
    let hold = app.hold();
    let start = dir.or_else(|| files.first().and_then(|f| f.parent().map(Path::to_path_buf)));
    pick_folder(None, start.as_deref(), move |to| {
        let _ = std::process::Command::new("agros-extract").arg("--to").arg(&to).arg("--").args(&files).spawn();
        drop(hold);
    });
}

struct Browser {
    win: gtk::ApplicationWindow,
    path: RefCell<Option<PathBuf>>,
    pw: RefCell<String>,
    entries: RefCell<Vec<Entry>>,
    folder: RefCell<String>,
    title: gtk::Label,
    up: gtk::Button,
    extract: gtk::Button,
    list: gtk::ListBox,
    shown: RefCell<Vec<Entry>>,
    note: gtk::Label,
    busy: Cell<bool>,
}

impl Browser {
    fn new(app: &gtk::Application, archive: Option<&Path>) -> Rc<Browser> {
        let up = ui::icon_button("arrow_back", "Up a folder (Backspace)");
        let title = ui::label("", &["title"]);
        title.set_hexpand(true);
        title.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
        let open = ui::icon_button("folder_open", "Open an archive (Ctrl+O)");
        let extract = ui::button("Extract", &["filled"]);
        let top = ui::hbox(12);
        top.append(&up);
        top.append(&title);
        top.append(&open);
        top.append(&extract);

        let list = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::Multiple).activate_on_single_click(false).build();
        list.add_css_class("group");
        let scroll = gtk::ScrolledWindow::builder().child(&list).vexpand(true).hscrollbar_policy(gtk::PolicyType::Never).build();
        let note = ui::label("", &["sub"]);
        let content = ui::vbox(16);
        content.append(&top);
        content.append(&scroll);
        content.append(&note);
        let win = ui::window(app, "Archives", 760, 640, &content);
        let b = Rc::new(Browser {
            win,
            path: RefCell::new(None),
            pw: RefCell::new(String::new()),
            entries: RefCell::new(Vec::new()),
            folder: RefCell::new(String::new()),
            title,
            up: up.clone(),
            extract: extract.clone(),
            list: list.clone(),
            shown: RefCell::new(Vec::new()),
            note,
            busy: Cell::new(false),
        });
        ui::keep_alive(&b.win, b.clone());

        up.connect_clicked(glib::clone!(#[weak] b, move |_| b.go_up()));
        open.connect_clicked(glib::clone!(#[weak] b, move |_| b.choose()));
        extract.connect_clicked(glib::clone!(#[weak] b, move |_| b.extract()));
        list.connect_row_activated(glib::clone!(#[weak] b, move |_, row| {
            let e = b.shown.borrow().get(row.index() as usize).cloned();
            match e {
                Some(e) if e.dir => b.show(&e.path),
                Some(e) => b.open_inside(e.path),
                None => {}
            }
        }));
        list.connect_selected_rows_changed(glib::clone!(#[weak] b, move |l| {
            let n = l.selected_rows().len();
            b.extract.set_label(if n == 0 { "Extract" } else { "Extract selected" });
        }));
        let keys = gtk::EventControllerKey::new();
        keys.connect_key_pressed(glib::clone!(#[weak] b, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            let ctrl = m.contains(gdk::ModifierType::CONTROL_MASK);
            match k {
                gdk::Key::BackSpace => b.go_up(),
                gdk::Key::Left if m.contains(gdk::ModifierType::ALT_MASK) => b.go_up(),
                gdk::Key::o if ctrl => b.choose(),
                gdk::Key::q | gdk::Key::w if ctrl => b.win.close(),
                _ => return glib::Propagation::Proceed,
            }
            glib::Propagation::Stop
        }));
        b.win.add_controller(keys);

        // (an archive dropped on it opened)
        let drop = gtk::DropTarget::new(gio::File::static_type(), gdk::DragAction::COPY);
        drop.connect_drop(glib::clone!(#[weak] b, #[upgrade_or] false, move |_, v, _, _| {
            match v.get::<gio::File>().ok().and_then(|f| f.path()) {
                Some(p) => {
                    b.load(p);
                    true
                }
                None => false,
            }
        }));
        b.win.add_controller(drop);

        ui::app_css(&b.win, "list.group > row { padding: 8px 16px; } list.group > row:selected { background: @secondaryContainer; }");
        match archive {
            Some(a) => b.load(a.to_path_buf()),
            None => b.empty(),
        }
        b
    }

    /// No archive open: what to do said
    fn empty(&self) {
        self.title.set_text("Archives");
        self.up.set_sensitive(false);
        self.extract.set_sensitive(false);
        self.note.set_text("Open an archive (Ctrl+O), or drop one here");
    }

    fn choose(self: &Rc<Self>) {
        let d = gtk::FileDialog::builder().title("Open an archive").modal(true).build();
        if let Some(p) = self.path.borrow().as_ref().and_then(|p| p.parent()) {
            d.set_initial_folder(Some(&gio::File::for_path(p)));
        }
        d.open(Some(&self.win), gio::Cancellable::NONE, glib::clone!(#[weak(rename_to = b)] self, move |r| {
            if let Some(p) = r.ok().and_then(|f| f.path()) {
                b.load(p);
            }
        }));
    }

    /// An archive read (its password asked for if its names are locked)
    fn load(self: &Rc<Self>, path: PathBuf) {
        let path = std::path::absolute(&path).unwrap_or(path);
        let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        self.win.set_title(Some(&format!("{name} - Archives")));
        if self.path.borrow().as_ref() != Some(&path) {
            self.pw.replace(String::new());
        }
        self.path.replace(Some(path.clone()));
        self.entries.borrow_mut().clear();
        self.folder.replace(String::new());
        self.list.remove_all();
        self.title.set_text(&name);
        self.note.set_text("Reading…");
        let b = self.clone();
        glib::spawn_future_local(async move {
            let pw = b.pw.borrow().clone();
            let (ok, out) = run(&archive::list_args(&path, &pw), None, &pw).await;
            if b.path.borrow().as_ref() != Some(&path) {
                return;
            }
            if !ok && archive::wants_password(&out) {
                b.note.set_text("Locked");
                let b2 = b.clone();
                ui::ask_secret(&b.win, &format!("{name} is locked"), if pw.is_empty() { "Its password:" } else { "That password isn't right. Try again:" }, "Unlock", move |pw| {
                    b2.pw.replace(pw);
                    b2.load(path.clone());
                });
                return;
            }
            let entries = archive::parse(archive::tool(&path), &out);
            if !ok && entries.is_empty() {
                b.note.set_text(&format!("Couldn't read it: {}", ui::last_line(&out)));
                b.extract.set_sensitive(false);
                return;
            }
            let (n, total) = (entries.iter().filter(|e| !e.dir).count(), entries.iter().map(|e| e.size).sum::<u64>());
            b.note.set_text(&format!("{n} file{}, {} unpacked", if n == 1 { "" } else { "s" }, ui::size(total)));
            b.entries.replace(entries);
            b.extract.set_sensitive(true);
            b.show("");
        });
    }

    /// A folder inside shown
    fn show(&self, folder: &str) {
        self.folder.replace(folder.to_string());
        let kids = archive::children(&self.entries.borrow(), folder);
        self.list.remove_all();
        let name = self.path.borrow().as_ref().and_then(|p| p.file_name()).map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        self.title.set_text(&if folder.is_empty() { name } else { format!("{name} / {}", folder.replace('/', " / ")) });
        self.up.set_sensitive(!folder.is_empty());
        for e in &kids {
            let r = ui::row();
            r.append(&ui::icon(if e.dir { "folder" } else { "draft" }));
            r.append(&ui::words(archive::name(&e.path), &ui::size(e.size)));
            self.list.append(&r);
        }
        self.shown.replace(kids);
    }

    fn go_up(&self) {
        let f = self.folder.borrow().clone();
        if !f.is_empty() {
            self.show(f.rsplit_once('/').map_or("", |(p, _)| p));
        }
    }

    /// The paths picked (none: all of it)
    fn picked(&self) -> Vec<String> {
        let shown = self.shown.borrow();
        self.list.selected_rows().iter().filter_map(|r| shown.get(r.index() as usize).map(|e| e.path.clone())).collect()
    }

    /// Extract: all of it, as a double-click does, or the items picked with their paths; into a folder picked,
    /// opened in Files after
    fn extract(self: &Rc<Self>) {
        let Some(path) = self.path.borrow().clone() else { return };
        if self.busy.get() {
            return;
        }
        let picked = self.picked();
        let b = self.clone();
        let start = path.parent().map(Path::to_path_buf);
        pick_folder(Some(self.win.upcast_ref()), start.as_deref(), move |to| {
            if picked.is_empty() {
                let pw = b.pw.borrow().clone();
                let argv: Vec<String> = ["agros-extract", "--to"].map(String::from).into_iter()
                    .chain([to.to_string_lossy().into_owned(), "--".into(), path.to_string_lossy().into_owned()])
                    .collect();
                b.working("Extracting…");
                let b2 = b.clone();
                glib::spawn_future_local(async move {
                    let _ = run(&argv, None, &pw).await;
                    b2.working("");
                });
            } else {
                b.unpack(path, to, picked, true);
            }
        });
    }

    fn working(&self, what: &str) {
        self.busy.set(!what.is_empty());
        self.extract.set_sensitive(what.is_empty());
        if !what.is_empty() {
            self.note.set_text(what);
        } else {
            self.note.set_text("Done");
        }
    }

    /// `paths` out of it into `to` (a password asked for if it's locked); then the folder opened, or the one file
    fn unpack(self: &Rc<Self>, archive: PathBuf, to: PathBuf, paths: Vec<String>, folder: bool) {
        self.working("Extracting…");
        let b = self.clone();
        glib::spawn_future_local(async move {
            let pw = b.pw.borrow().clone();
            let (ok, out) = run(&archive::extract_args(&archive, &to, &paths, &pw), None, "").await;
            b.working("");
            if !ok && archive::wants_password(&out) {
                let name = archive.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
                let b2 = b.clone();
                ui::ask_secret(&b.win, &format!("{name} is locked"), if pw.is_empty() { "Its password:" } else { "That password isn't right. Try again:" }, "Unlock", move |pw| {
                    b2.pw.replace(pw);
                    b2.unpack(archive.clone(), to.clone(), paths.clone(), folder);
                });
                return;
            }
            if !ok {
                b.note.set_text("Couldn't extract it");
                ui::tell(&b.win, "Couldn't extract it", &ui::last_line(&out));
                return;
            }
            let target = if folder { to } else { to.join(&paths[0]) };
            let _ = gio::AppInfo::launch_default_for_uri(&gio::File::for_path(&target).uri(), gio::AppLaunchContext::NONE);
        });
    }

    /// A file inside opened in its app (taken out to a folder of its own under the runtime folder, gone at logout)
    fn open_inside(self: &Rc<Self>, inside: String) {
        let Some(path) = self.path.borrow().clone() else { return };
        let to = glib::user_runtime_dir().join("agros-archives").join(format!("{}-{}", std::process::id(), glib::random_int()));
        if std::fs::create_dir_all(&to).is_err() {
            return;
        }
        self.unpack(path, to, vec![inside], false);
    }
}

/// Thunar's Compress: the files packed into an archive beside them (or in `dir`)
fn compress(app: &gtk::Application, dir: Option<PathBuf>, files: Vec<PathBuf>) {
    let files: Vec<PathBuf> = files.into_iter().map(|f| std::path::absolute(&f).unwrap_or(f)).collect();
    let Some(first) = files.first().cloned() else { return };
    let parent = first.parent().map(Path::to_path_buf).unwrap_or_else(|| PathBuf::from("/"));
    let dir = dir.unwrap_or_else(|| parent.clone());
    let stem = |p: &Path| p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let default = if files.len() == 1 {
        let n = stem(&first);
        // (a file's own extension off: "notes.txt" → "notes.zip")
        if first.is_dir() { n } else { n.rsplit_once('.').filter(|(a, _)| !a.is_empty()).map_or(n.clone(), |(a, _)| a.to_string()) }
    } else {
        stem(&parent)
    };

    let name = gtk::Entry::builder().text(&default).hexpand(true).activates_default(true).build();
    let modes = ui::hbox(0);
    modes.add_css_class("group");
    modes.add_css_class("modes");
    let mut first_btn: Option<gtk::ToggleButton> = None;
    let format = Rc::new(RefCell::new(archive::FORMATS[0].to_string()));
    let pw = gtk::PasswordEntry::builder().show_peek_icon(true).placeholder_text("None").hexpand(true).build();
    for f in archive::FORMATS {
        let t = gtk::ToggleButton::builder().label(format!(".{f}")).hexpand(true).build();
        if let Some(g) = &first_btn {
            t.set_group(Some(g));
        } else {
            t.set_active(true);
            first_btn = Some(t.clone());
        }
        t.connect_toggled(glib::clone!(#[strong] format, #[weak] pw, move |t| {
            if t.is_active() {
                format.replace(f.to_string());
                // (tar can't be locked)
                pw.set_sensitive(!f.starts_with("tar."));
            }
        }));
        modes.append(&t);
    }
    let what = if files.len() == 1 { stem(&first) } else { format!("{} items", files.len()) };
    let create = ui::button("Create", &["filled"]);
    let cancel = ui::button("Cancel", &[]);
    let buttons = ui::hbox(8);
    buttons.set_halign(gtk::Align::End);
    buttons.append(&cancel);
    buttons.append(&create);
    let note = ui::label("", &["sub"]);
    note.set_hexpand(true);
    let bottom = ui::hbox(8);
    bottom.append(&note);
    bottom.append(&buttons);

    let c = ui::vbox(12);
    c.append(&ui::label("Compress", &["title"]));
    c.append(&ui::label(&what, &["sub"]));
    c.append(&ui::section("Name"));
    c.append(&name);
    c.append(&ui::section("Kind"));
    c.append(&modes);
    c.append(&ui::section("Password"));
    c.append(&pw);
    c.append(&bottom);
    let win = ui::window(app, "Compress", 520, -1, &c);
    win.set_default_widget(Some(&create));
    cancel.connect_clicked(glib::clone!(#[weak] win, move |_| win.close()));
    create.connect_clicked(glib::clone!(#[weak] win, #[weak] name, #[weak] pw, #[weak] note, move |create| {
        let n = name.text().trim().to_string();
        if n.is_empty() || n.contains('/') {
            note.set_text("Give it a name (no /)");
            return;
        }
        let ext = format.borrow().clone();
        let mut out = dir.join(format!("{n}.{ext}"));
        let mut i = 2;
        while out.exists() {
            out = dir.join(format!("{n} ({i}).{ext}"));
            i += 1;
        }
        // (run in their folder, by name: the archive holds "photos/", not "/home/you/photos/"; else by full path)
        let same = files.iter().all(|f| f.parent() == Some(parent.as_path()));
        let names: Vec<String> =
            files.iter().map(|f| if same { stem(f) } else { f.to_string_lossy().into_owned() }).collect();
        let pass = if ext.starts_with("tar.") { String::new() } else { pw.text().to_string() };
        let argv = archive::create_args(&ext, &out, &names, &pass);
        create.set_sensitive(false);
        note.set_text("Compressing…");
        let cwd = parent.clone();
        glib::spawn_future_local(glib::clone!(#[weak] win, #[weak] create, #[weak] note, async move {
            let (ok, o) = run(&argv, Some(&cwd), "").await;
            if ok {
                win.close();
            } else {
                // (a half-made archive not left behind)
                let _ = std::fs::remove_file(&out);
                create.set_sensitive(true);
                note.set_text("");
                ui::tell(&win, "Couldn't compress it", &ui::last_line(&o));
            }
        }));
    }));
    win.present();
}
