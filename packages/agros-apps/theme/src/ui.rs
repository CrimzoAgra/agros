//! The pieces every AgrOS app is built from, as the Settings app's: a window with no GTK title bar round a framed page,
//! section headings, groups of rows, labels and buttons with the theme's classes, and the app's state kept with its
//! window.

use gtk::{glib, prelude::*};

/// A window for `app`: no GTK title bar (hyprbars draws the window's), the page (framed, rounded) its child, with
/// `content` inside at the Settings app's 20 px
pub fn window(app: &gtk::Application, title: &str, w: i32, h: i32, content: &impl IsA<gtk::Widget>) -> gtk::ApplicationWindow {
    let win = gtk::ApplicationWindow::builder().application(app).title(title).default_width(w).default_height(h).build();
    win.set_titlebar(Some(&gtk::Box::new(gtk::Orientation::Horizontal, 0)));
    content.set_margin_top(20);
    content.set_margin_bottom(20);
    content.set_margin_start(20);
    content.set_margin_end(20);
    let page = gtk::Box::new(gtk::Orientation::Vertical, 0);
    page.add_css_class("page");
    page.append(content);
    win.set_child(Some(&page));
    win
}

/// `state` lives as long as `win` (handlers hold it weakly: the window holds it, until it's destroyed)
pub fn keep_alive<T: 'static>(win: &impl IsA<gtk::Widget>, state: std::rc::Rc<T>) {
    win.connect_destroy(move |_| {
        let _ = &state;
    });
}

/// This app's own CSS, over the theme's
pub fn app_css(win: &impl IsA<gtk::Widget>, css: &str) {
    let p = gtk::CssProvider::new();
    p.load_from_string(css);
    gtk::style_context_add_provider_for_display(&win.display(), &p, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

pub fn vbox(spacing: i32) -> gtk::Box {
    gtk::Box::new(gtk::Orientation::Vertical, spacing)
}
pub fn hbox(spacing: i32) -> gtk::Box {
    gtk::Box::new(gtk::Orientation::Horizontal, spacing)
}
/// A label, left-aligned, with these classes
pub fn label(text: &str, classes: &[&str]) -> gtk::Label {
    let l = gtk::Label::builder().label(text).xalign(0.0).build();
    for c in classes {
        l.add_css_class(c);
    }
    l
}
/// A Material Symbols icon (its name), in the theme's icon font
pub fn icon(name: &str) -> gtk::Label {
    let l = gtk::Label::new(Some(name));
    l.add_css_class("icon");
    l
}
pub fn button(text: &str, classes: &[&str]) -> gtk::Button {
    let b = gtk::Button::with_label(text);
    for c in classes {
        b.add_css_class(c);
    }
    b
}
/// A round icon button (a Material Symbols name) with its tooltip
pub fn icon_button(name: &str, tip: &str) -> gtk::Button {
    let b = gtk::Button::builder().label(name).tooltip_text(tip).valign(gtk::Align::Center).build();
    b.add_css_class("icon");
    b
}
/// A section's heading (SectionHeader)
pub fn section(text: &str) -> gtk::Label {
    let l = label(text, &["section"]);
    l.set_margin_top(16);
    l
}
/// Rows that go together, 4 px apart, the group's ends rounded (ConnectedRect)
pub fn group() -> gtk::Box {
    let g = vbox(4);
    g.add_css_class("group");
    g
}
/// A row in a group: its parts side by side
pub fn row() -> gtk::Box {
    let r = hbox(12);
    r.add_css_class("row");
    r
}
/// A row's text: its name, and a line under it (none if empty)
pub fn words(name: &str, sub: &str) -> gtk::Box {
    let b = gtk::Box::builder().orientation(gtk::Orientation::Vertical).hexpand(true).valign(gtk::Align::Center).build();
    let n = label(name, &[]);
    n.set_ellipsize(gtk::pango::EllipsizeMode::End);
    b.append(&n);
    if !sub.is_empty() {
        let s = label(sub, &["sub"]);
        s.set_ellipsize(gtk::pango::EllipsizeMode::End);
        b.append(&s);
    }
    b
}
/// Every child of a box taken out
pub fn clear(b: &gtk::Box) {
    while let Some(c) = b.first_child() {
        b.remove(&c);
    }
}

/// A question before something that can't be undone: `yes` runs only on the named button. `danger`: Cancel the default
/// (Enter doesn't do it)
pub fn confirm(parent: &impl IsA<gtk::Window>, title: &str, detail: &str, yes_label: &str, danger: bool, yes: impl Fn() + 'static) {
    let d = gtk::AlertDialog::builder().message(title).detail(detail).modal(true).buttons([
        "Cancel", yes_label,
    ]).cancel_button(0).default_button(if danger { 0 } else { 1 }).build();
    d.choose(Some(parent), gtk::gio::Cancellable::NONE, move |r| {
        if r == Ok(1) {
            yes();
        }
    });
}

/// A small message (an error) under the window's title, as a dialog
pub fn tell(parent: &impl IsA<gtk::Window>, title: &str, detail: &str) {
    gtk::AlertDialog::builder().message(title).detail(detail).modal(true).build().show(Some(parent));
}

/// Bytes as people read them (1000s, as GNOME's apps and drive makers count)
pub fn size(bytes: u64) -> String {
    glib::format_size(bytes).to_string()
}

/// A tool run without blocking the window: whether it succeeded, and what it said (stdout and stderr together). Its
/// stdin closed at once (a tool that asks a question gets no answer, and says so); `env` set for it, `cwd` its folder
pub async fn run(argv: &[String], cwd: Option<&std::path::Path>, env: &[(&str, &str)]) -> (bool, String) {
    use gtk::gio;
    let l = gio::SubprocessLauncher::new(
        gio::SubprocessFlags::STDIN_PIPE | gio::SubprocessFlags::STDOUT_PIPE | gio::SubprocessFlags::STDERR_MERGE,
    );
    for (k, v) in env {
        l.setenv(k, v, true);
    }
    if let Some(d) = cwd {
        l.set_cwd(d);
    }
    let args: Vec<&std::ffi::OsStr> = argv.iter().map(std::ffi::OsStr::new).collect();
    let p = match l.spawn(&args) {
        Ok(p) => p,
        Err(e) => return (false, e.to_string()),
    };
    match p.communicate_utf8_future(None).await {
        Ok((o, _)) => (p.is_successful(), o.map(|o| o.to_string()).unwrap_or_default()),
        Err(e) => (false, e.to_string()),
    }
}

/// A tool's last words: why it failed
pub fn last_line(out: &str) -> String {
    out.lines().rev().find(|l| !l.trim().is_empty()).unwrap_or("It failed").trim().to_string()
}

/// A password or passphrase asked for, hidden as it's typed (`then` given it; nothing if cancelled)
pub fn ask_secret(parent: &impl IsA<gtk::Window>, title: &str, detail: &str, ok_label: &str, then: impl Fn(String) + 'static) {
    let d = gtk::Window::builder().transient_for(parent).modal(true).title(title).resizable(false).build();
    d.set_titlebar(Some(&hbox(0)));
    let entry = gtk::PasswordEntry::builder().show_peek_icon(true).build();
    let cancel = button("Cancel", &[]);
    let ok = button(ok_label, &["filled"]);
    let buttons = hbox(8);
    buttons.set_halign(gtk::Align::End);
    buttons.append(&cancel);
    buttons.append(&ok);
    let b = vbox(12);
    b.append(&label(title, &["title"]));
    b.append(&label(detail, &["sub"]));
    b.append(&entry);
    b.append(&buttons);
    b.set_size_request(360, -1);
    b.set_margin_top(20);
    b.set_margin_bottom(20);
    b.set_margin_start(20);
    b.set_margin_end(20);
    let page = vbox(0);
    page.add_css_class("page");
    page.append(&b);
    d.set_child(Some(&page));
    cancel.connect_clicked(glib::clone!(#[weak] d, move |_| d.close()));
    let then = std::rc::Rc::new(then);
    let give = glib::clone!(#[weak] d, #[weak] entry, move || {
        let pw = entry.text().to_string();
        d.close();
        then(pw);
    });
    let g = give.clone();
    ok.connect_clicked(move |_| g());
    entry.connect_activate(move |_| give());
    d.present();
}
