//! File Explorer's dialogs, as Windows' (in the apps' framed page): Replace or Skip Files when a name's taken, Rename
//! (the name before its extension picked, as Windows does), Properties (type, where, size and what's inside counted on
//! a thread, dates, read-only, the app it opens in) and Open with (the apps for that kind of file, just once or always).

use crate::{names, ops::name_of};
use agros_theme::ui;
use futures_channel::oneshot;
use gtk::{gio, glib, prelude::*};
use std::{cell::RefCell, path::PathBuf, rc::Rc};

/// A small framed window over `parent`; its content box (20 px in) to fill
fn sheet(parent: &impl IsA<gtk::Window>, title: &str, width: i32) -> (gtk::Window, gtk::Box) {
    let d = gtk::Window::builder().transient_for(parent).modal(true).title(title).resizable(false).build();
    d.set_titlebar(Some(&ui::hbox(0)));
    let b = ui::vbox(12);
    b.set_size_request(width, -1);
    b.set_margin_top(20);
    b.set_margin_bottom(20);
    b.set_margin_start(20);
    b.set_margin_end(20);
    let page = ui::vbox(0);
    page.add_css_class("page");
    page.append(&b);
    d.set_child(Some(&page));
    let esc = gtk::EventControllerKey::new();
    esc.connect_key_pressed(glib::clone!(#[weak] d, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, _| {
        if k == gtk::gdk::Key::Escape {
            d.close();
            return glib::Propagation::Stop;
        }
        glib::Propagation::Proceed
    }));
    d.add_controller(esc);
    (d, b)
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Choice {
    Replace,
    Skip,
    Both,
    Cancel,
}

/// A name taken where it's going: replace it (a folder: merge), skip it, or keep both; and whether for the `more`
/// conflicts after it too
pub async fn conflict(parent: &gtk::Window, name: &str, dir: bool, more: usize) -> (Choice, bool) {
    let (d, b) = sheet(parent, "Replace or Skip Files", 420);
    b.append(&ui::label("Replace or skip", &["title"]));
    let what = if dir { "a folder" } else { "a file" };
    let detail = ui::label(&format!("The destination already has {what} named “{name}”."), &["dim"]);
    detail.set_wrap(true);
    b.append(&detail);
    let (tx, rx) = oneshot::channel::<(Choice, bool)>();
    let tx = Rc::new(RefCell::new(Some(tx)));
    let all = gtk::CheckButton::with_label(&format!("Do this for the next {}", names::items(more).replace("item", "conflict")));
    let opts = [
        (Choice::Replace, if dir { "Merge the folders" } else { "Replace the file" }, if dir { "merge" } else { "swap_horiz" }),
        (Choice::Skip, "Skip this one", "redo"),
        (Choice::Both, "Keep both (this one renamed)", "file_copy"),
    ];
    for (c, text, icon) in opts {
        let r = ui::hbox(12);
        r.append(&ui::icon(icon));
        r.append(&ui::label(text, &[]));
        let btn = gtk::Button::builder().child(&r).build();
        btn.add_css_class("item");
        btn.connect_clicked(glib::clone!(#[weak] d, #[weak] all, #[strong] tx, move |_| {
            if let Some(tx) = tx.borrow_mut().take() {
                let _ = tx.send((c, all.is_active()));
            }
            d.close();
        }));
        b.append(&btn);
    }
    if more > 0 {
        b.append(&all);
    }
    let cancel = ui::button("Cancel", &[]);
    cancel.set_halign(gtk::Align::End);
    cancel.connect_clicked(glib::clone!(#[weak] d, move |_| d.close()));
    b.append(&cancel);
    d.connect_close_request(move |_| {
        if let Some(tx) = tx.borrow_mut().take() {
            let _ = tx.send((Choice::Cancel, false));
        }
        glib::Propagation::Proceed
    });
    d.present();
    rx.await.unwrap_or((Choice::Cancel, false))
}

/// A new name asked for, the part before the extension picked (a folder's whole name)
pub fn rename(parent: &impl IsA<gtk::Window>, current: &str, dir: bool, then: impl Fn(String) + 'static) {
    let (d, b) = sheet(parent, "Rename", 400);
    b.append(&ui::label("Rename", &["title"]));
    let entry = gtk::Entry::builder().text(current).activates_default(false).build();
    let err = ui::label("", &["sub"]);
    let ok = ui::button("Rename", &["filled"]);
    let cancel = ui::button("Cancel", &[]);
    let row = ui::hbox(8);
    row.set_halign(gtk::Align::End);
    row.append(&cancel);
    row.append(&ok);
    b.append(&entry);
    b.append(&err);
    b.append(&row);
    cancel.connect_clicked(glib::clone!(#[weak] d, move |_| d.close()));
    let then = Rc::new(then);
    let current = current.to_string();
    let go = Rc::new(glib::clone!(#[weak] d, #[weak] entry, #[weak] err, move || {
        let name = entry.text().trim().to_string();
        if let Some(why) = names::bad_name(&name) {
            err.set_text(why);
        } else {
            d.close();
            if name != current {
                then(name);
            }
        }
    }));
    let g = go.clone();
    ok.connect_clicked(move |_| g());
    entry.connect_activate(move |_| go());
    let stem = if dir { current_len(&entry) } else { names::split_ext(&entry.text()).0.chars().count() as i32 };
    d.present();
    entry.grab_focus();
    glib::idle_add_local_once(glib::clone!(#[weak] entry, move || entry.select_region(0, stem)));
}

fn current_len(e: &gtk::Entry) -> i32 {
    e.text().chars().count() as i32
}

/// Bytes, files and folders under these paths (links not followed): Properties' count, on a thread
fn walk(paths: &[PathBuf]) -> (u64, u64, u64) {
    let (mut bytes, mut files, mut dirs) = (0, 0, 0);
    let mut stack: Vec<PathBuf> = paths.to_vec();
    let top = paths.len();
    let mut seen = 0;
    while let Some(p) = stack.pop() {
        seen += 1;
        let Ok(m) = std::fs::symlink_metadata(&p) else { continue };
        if m.is_dir() {
            // (the folders asked about aren't inside themselves)
            if seen > top || paths.len() > 1 {
                dirs += 1;
            }
            if let Ok(rd) = std::fs::read_dir(&p) {
                stack.extend(rd.flatten().map(|e| e.path()));
            }
        } else {
            files += 1;
            bytes += m.len();
        }
    }
    (bytes, files, dirs)
}

fn date(i: &gio::FileInfo, attr: &str) -> String {
    let secs = i.attribute_uint64(attr);
    if secs == 0 {
        return "—".into();
    }
    glib::DateTime::from_unix_local(secs as i64).and_then(|d| d.format("%A, %e %B %Y, %H:%M")).map(|s| s.to_string()).unwrap_or_default()
}

fn prop_row(grid: &gtk::Grid, y: i32, name: &str, value: &gtk::Label) {
    let n = ui::label(name, &["dim"]);
    n.set_valign(gtk::Align::Start);
    grid.attach(&n, 0, y, 1, 1);
    value.set_wrap(true);
    value.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    // (a wrapping label asks for its whole line: capped, a long path wraps in the sheet's width)
    value.set_max_width_chars(36);
    value.set_selectable(true);
    value.set_hexpand(true);
    value.set_xalign(0.0);
    grid.attach(value, 1, y, 1, 1);
}

/// Properties of one item or several
pub fn properties(parent: &impl IsA<gtk::Window>, files: Vec<gio::File>) {
    let Some(first) = files.first().cloned() else { return };
    let attrs = "standard::*,time::*,unix::mode,access::can-write";
    let infos: Vec<gio::FileInfo> = files.iter().filter_map(|f| f.query_info(attrs, gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS, gio::Cancellable::NONE).ok()).collect();
    let Some(info) = infos.first().cloned() else { return };
    let (d, b) = sheet(parent, "Properties", 440);
    let head = ui::hbox(16);
    let img = gtk::Image::builder().pixel_size(48).build();
    if files.len() == 1 {
        if let Some(i) = info.icon() {
            img.set_from_gicon(&i);
        }
    } else {
        img.set_icon_name(Some("edit-copy"));
    }
    head.append(&img);
    let title = if files.len() == 1 { info.display_name().to_string() } else { names::items(files.len()) };
    let t = ui::label(&title, &["title"]);
    t.set_wrap(true);
    t.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    head.append(&t);
    b.append(&head);

    let grid = gtk::Grid::builder().row_spacing(10).column_spacing(20).build();
    let mut y = 0;
    let mut add = |name: &str, value: &str| -> gtk::Label {
        let l = gtk::Label::new(Some(value));
        prop_row(&grid, y, name, &l);
        y += 1;
        l
    };
    let ct = |i: &gio::FileInfo| i.content_type().map(|c| gio::content_type_get_description(&c).to_string()).unwrap_or_default();
    let kinds: Vec<String> = infos.iter().map(ct).collect();
    add("Type", if kinds.iter().all(|k| *k == kinds[0]) { &kinds[0] } else { "Multiple types" });
    add("Location", &first.parent().map(|p| p.parse_name().to_string()).unwrap_or_else(|| "—".into()));
    if files.len() == 1 && info.is_symlink() && let Some(target) = info.symlink_target() {
        add("Link to", &target.to_string_lossy());
    }
    let size = add("Size", "Counting…");
    let any_dir = infos.iter().any(|i| i.file_type() == gio::FileType::Directory);
    let contains = any_dir.then(|| add("Contains", "Counting…"));
    if files.len() == 1 {
        add("Created", &date(&info, "time::created"));
        add("Modified", &date(&info, "time::modified"));
        add("Accessed", &date(&info, "time::access"));
    }
    b.append(&grid);

    // Read-only: the owner's write permission (unix::mode), as Windows' attribute
    if files.len() == 1 && info.has_attribute("unix::mode") && first.is_native() {
        let ro = gtk::CheckButton::with_label("Read-only");
        let mode = info.attribute_uint32("unix::mode");
        ro.set_active(mode & 0o200 == 0);
        ro.connect_toggled(glib::clone!(#[strong] first, move |c| {
            let m = if c.is_active() { mode & !0o222 } else { mode | 0o200 };
            let _ = first.set_attribute_uint32("unix::mode", m, gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS, gio::Cancellable::NONE);
        }));
        b.append(&ro);
    }
    // Opens with (a file's): its app, Change… to pick another
    if files.len() == 1 && info.file_type() != gio::FileType::Directory && let Some(c) = info.content_type() {
        let row = ui::hbox(12);
        row.append(&ui::label("Opens with", &["dim"]));
        let app = gio::AppInfo::default_for_type(&c, false);
        let l = ui::label(&app.map(|a| a.display_name().to_string()).unwrap_or_else(|| "No app chosen".into()), &[]);
        l.set_hexpand(true);
        row.append(&l);
        let change = ui::button("Change…", &[]);
        change.connect_clicked(glib::clone!(#[weak] d, #[strong] first, move |_| open_with(&d, vec![first.clone()])));
        row.append(&change);
        b.append(&row);
    }
    let close = ui::button("Close", &["filled"]);
    close.set_halign(gtk::Align::End);
    close.connect_clicked(glib::clone!(#[weak] d, move |_| d.close()));
    b.append(&close);
    // (else the first selectable value takes the focus, all of it selected)
    GtkWindowExt::set_focus(&d, Some(&close));
    d.present();

    let paths: Vec<PathBuf> = files.iter().filter_map(|f| f.path()).collect();
    if paths.len() != files.len() {
        let total: i64 = infos.iter().map(|i| i.size()).sum();
        size.set_text(&ui::size(total.max(0) as u64));
        if let Some(c) = &contains {
            c.set_text("—");
        }
        return;
    }
    let (tx, rx) = oneshot::channel();
    std::thread::spawn(move || {
        let _ = tx.send(walk(&paths));
    });
    glib::spawn_future_local(async move {
        if let Ok((bytes, nfiles, ndirs)) = rx.await {
            size.set_text(&format!("{} ({} bytes)", ui::size(bytes), bytes));
            if let Some(c) = contains {
                c.set_text(&format!("{} files, {} folders", nfiles, ndirs));
            }
        }
    });
}

/// The apps that open this kind of file (all apps a click away); just once, or always for the kind
pub fn open_with(parent: &impl IsA<gtk::Window>, files: Vec<gio::File>) {
    let Some(f) = files.first() else { return };
    let ct = f
        .query_info("standard::content-type", gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE)
        .ok()
        .and_then(|i| i.content_type())
        .map(|c| c.to_string())
        .unwrap_or_else(|| "application/octet-stream".into());
    let (d, b) = sheet(parent, "Open with", 420);
    b.append(&ui::label("How do you want to open this?", &["title"]));
    b.append(&ui::label(&format!("{} ({})", name_of(f), gio::content_type_get_description(&ct)), &["sub"]));
    let list = ui::vbox(2);
    let scroll = gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).min_content_height(320).child(&list).build();
    b.append(&scroll);
    let chosen: Rc<RefCell<Option<gio::AppInfo>>> = Rc::default();
    let group: Rc<RefCell<Option<gtk::ToggleButton>>> = Rc::default();
    let fill = {
        let (list, chosen, group) = (list.clone(), chosen.clone(), group.clone());
        move |apps: Vec<gio::AppInfo>| {
            ui::clear(&list);
            group.replace(None);
            let mut seen = std::collections::HashSet::new();
            for a in apps.into_iter().filter(|a| a.should_show() && seen.insert(a.id().map(|i| i.to_string()).unwrap_or_default())) {
                let r = ui::hbox(12);
                let img = gtk::Image::builder().pixel_size(32).build();
                if let Some(i) = a.icon() {
                    img.set_from_gicon(&i);
                }
                r.append(&img);
                r.append(&ui::label(&a.display_name(), &[]));
                let t = gtk::ToggleButton::builder().child(&r).build();
                t.add_css_class("item");
                if let Some(g) = group.borrow().as_ref() {
                    t.set_group(Some(g));
                } else {
                    t.set_active(true);
                    chosen.replace(Some(a.clone()));
                    group.replace(Some(t.clone()));
                }
                let c = chosen.clone();
                t.connect_toggled(move |t| {
                    if t.is_active() {
                        c.replace(Some(a.clone()));
                    }
                });
                list.append(&t);
            }
        }
    };
    let mut apps = gio::AppInfo::recommended_for_type(&ct);
    apps.extend(gio::AppInfo::all_for_type(&ct));
    fill(apps);
    let more = ui::button("More apps", &["flat"]);
    more.set_halign(gtk::Align::Start);
    more.connect_clicked(move |m| {
        let mut all = gio::AppInfo::all();
        all.sort_by_key(|a| a.display_name().to_lowercase());
        fill(all);
        m.set_visible(false);
    });
    b.append(&more);
    let row = ui::hbox(8);
    row.set_halign(gtk::Align::End);
    let always = ui::button("Always", &[]);
    let once = ui::button("Just once", &["filled"]);
    row.append(&always);
    row.append(&once);
    b.append(&row);
    let launch = Rc::new(glib::clone!(#[weak] d, move |remember: bool| {
        let Some(app) = chosen.borrow().clone() else { return };
        if remember {
            let _ = app.set_as_default_for_type(&ct);
        }
        let ctx = gtk::prelude::WidgetExt::display(&d).app_launch_context();
        let _ = app.launch(&files, Some(&ctx));
        d.close();
    }));
    let l = launch.clone();
    always.connect_clicked(move |_| l(true));
    once.connect_clicked(move |_| launch(false));
    d.present();
}

#[cfg(test)]
mod tests {
    #[test]
    fn properties_count_whats_inside() {
        let t = std::env::temp_dir().join(format!("agros-files-walk-{}", std::process::id()));
        std::fs::create_dir_all(t.join("a/b")).unwrap();
        std::fs::write(t.join("a/one"), "12345").unwrap();
        std::fs::write(t.join("a/b/two"), "123").unwrap();
        std::os::unix::fs::symlink("/usr", t.join("a/link")).unwrap();
        // (the folder asked about: its 2 files, the link, and its one subfolder; the link's target not followed)
        assert_eq!(super::walk(&[t.join("a")]), (5 + 3 + 4, 3, 1));
        std::fs::remove_dir_all(&t).unwrap();
    }
}
