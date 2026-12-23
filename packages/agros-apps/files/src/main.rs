//! File Explorer: AgrOS's file manager (in Thunar's place), as close to Windows 11's as GTK allows, in Caelestia's
//! style. Tabs (Ctrl+T, Ctrl+W, dragged to reorder, middle-click to close), windows (Ctrl+N); in each tab a folder,
//! Home or This PC (tab.rs); copy, move, delete, undo and the clipboard (ops.rs); the dialogs (dialogs.rs). Windows'
//! shortcuts: Alt+Left/Right/Up, Backspace, F2, F5, Delete, Shift+Delete, Ctrl+C/X/V/Z/Y/A, Ctrl+Shift+N, Ctrl+L,
//! Alt+D, F4, Ctrl+F, Ctrl+E, F3, Alt+Enter, Alt+P, Ctrl+Shift+2/3/6, Ctrl+Shift+C; Ctrl+H for hidden items.
//! Started with folders (or files: their folder, them picked) each opens in a tab of a new window.

mod dialogs;
mod names;
mod ops;
mod places;
mod tab;
mod thumbs;

use agros_theme::ui;
use gtk::{gio, glib, prelude::*};
use std::{cell::RefCell, rc::Rc};
use tab::{Loc, Tab, prefs, set_prefs};

const APP_ID: &str = "org.agros.Files";

const CSS: &str = r#"
/* the tab strip: the tabs, then + right after the last one (as Windows 11's) */
.tabstrip { margin: 4px 12px 0 12px; }
.tabhead { border-radius: 12px; padding-right: 4px; min-height: 34px; color: @onSurfaceVariant; }
.tabhead.current { background-color: @surfaceContainerHigh; color: @onSurface; }
.tabhead:hover { background-image: image(alpha(@onSurface, 0.08)); }
.tabhead > button.tabbtn { background-color: transparent; color: inherit; font-weight: normal; padding: 0 6px 0 12px; min-height: 34px; border-radius: 12px; }
.tabhead > button.tabbtn:hover { background-image: none; }  /* (the whole tab lights up instead) */
.tabhead .icon { font-size: 14pt; }
.tabstrip > button.flat { min-height: 34px; min-width: 34px; }
.pages { background-color: @surface; border-radius: 16px; margin: 6px 12px 12px 12px; }
button.small { min-height: 26px; min-width: 26px; padding: 0; font-size: 12pt; }
.tabpage { padding: 12px; }
button.flat { background-color: transparent; color: @onSurface; }
/* (background-color, not the background shorthand: that wipes the theme's hover layer, background-image) */
button.flat:checked { background-color: @secondaryContainer; color: @onSecondaryContainer; }
.crumbs { background-color: @surfaceContainerHigh; border-radius: 9999px; padding: 0 10px; min-height: 40px; }
.crumbs button.crumb { min-height: 30px; padding: 0 8px; font-weight: normal; border-radius: 8px; }
.crumbs .icon { font-size: 15pt; margin-right: 4px; }
.crumbs .sep { color: @outline; margin: 0; }
entry.address { border-radius: 9999px; box-shadow: inset 0 0 0 2px @primary; }
.navbar entry { border-radius: 9999px; box-shadow: none; }
.commandbar button, .commandbar menubutton > button { font-weight: normal; }
.commandbar menubutton.new > button { background-color: @secondaryContainer; color: @onSecondaryContainer; }
.commandbar separator { margin: 8px 6px; background: @outlineVariant; min-width: 1px; }
.side { padding: 2px 6px 2px 0; }
.side separator { margin: 6px 12px; background: @outlineVariant; min-height: 1px; }
.side button.drive { padding-left: 30px; }
.side .pin { font-size: 11pt; color: @outline; }
button.item { background-color: transparent; border-radius: 12px; padding: 8px 12px; font-weight: normal; color: @onSurface; min-height: 0; }
button.item:checked, .side button.current { background-color: @secondaryContainer; color: @onSecondaryContainer; }
.files-area { background-color: @surfaceContainerLow; border-radius: 16px; }
columnview.details, gridview.icons { background: transparent; }
columnview.details > header > button { background: transparent; border-radius: 0; min-height: 34px; padding: 0 10px; font-weight: 500;
    color: @onSurfaceVariant; border: none; box-shadow: none; }
columnview.details > header > button:hover { background-image: image(alpha(@onSurface, 0.08)); }
columnview.details > listview > row { border-radius: 8px; padding: 0; margin: 0 6px; }
columnview.details > listview > row > cell { padding: 5px 10px; }
columnview.details > listview > row:selected, gridview.icons > child:selected { background-color: @secondaryContainer; color: @onSecondaryContainer; }
columnview.details > listview > row:selected label.dim { color: @onSecondaryContainer; }
gridview.icons { padding: 8px; }
gridview.icons > child { border-radius: 12px; padding: 8px 4px; margin: 2px; }
gridview.icons > child:hover, columnview.details > listview > row:hover { background-image: image(alpha(@onSurface, 0.06)); }
rubberband { background-color: alpha(@primary, 0.2); border: 1px solid @primary; border-radius: 4px; }
.preview { padding: 16px; background-color: @surfaceContainerLow; border-radius: 16px; }
textview.peek, textview.peek > text { background: transparent; font-size: 10pt; }
.statusbar { padding: 0 8px; }
.statusbar button { min-height: 30px; min-width: 30px; }
.icon.big { font-size: 26pt; color: @primary; }
.icon.huge { font-size: 64pt; color: @primary; }
.big { font-size: 15pt; font-weight: 500; }
button.tile-button { border-radius: 16px; padding: 12px 16px; background-color: @surfaceContainer; font-weight: normal; color: @onSurface; }
.job { background-color: @surfaceContainerHigh; border-radius: 16px; padding: 14px 16px; min-width: 340px; box-shadow: 0 4px 16px rgba(0,0,0,0.5); }
.toast { background-color: @inverseSurface; color: @inverseOnSurface; border-radius: 12px; padding: 12px 20px; }
progressbar > trough, levelbar > trough { min-height: 6px; border-radius: 9999px; background-color: @surfaceContainerHighest; border: none; }
progressbar > trough > progress { background-color: @primary; border-radius: 9999px; min-height: 6px; border: none; }
levelbar > trough > block { min-height: 6px; border-radius: 9999px; border: none; }
levelbar > trough > block.filled { background-color: @primary; }
levelbar > trough > block.empty { background-color: transparent; }
popover.menu > contents { padding: 6px; }
popover.menu modelbutton { padding: 6px 12px; border-radius: 8px; min-height: 30px; }
popover.menu modelbutton:hover { background-color: alpha(@onSurface, 0.08); }
popover.menu accelerator { color: @outline; margin-left: 24px; }
popover.menu separator { margin: 4px 8px; background: @outlineVariant; min-height: 1px; }
"#;

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).flags(gio::ApplicationFlags::HANDLES_OPEN).build();
    // (started by D-Bus for "Show in folder" (--gapplication-service): alive long enough to answer)
    app.set_inactivity_timeout(10_000);
    app.connect_startup(|app| {
        agros_theme::install();
        accels(app);
        file_manager1(app);
    });
    app.connect_activate(|app| Win::new(app, vec![Loc::Home]).win.present());
    app.connect_open(|app, files, _| {
        show(app, files, false);
    });
    app.run()
}

/// A window for these: a folder opened, a file shown picked in its folder (`items`: a folder too, picked in its
/// parent, as "Show in folder"); the files of one folder picked together in one tab
fn show(app: &gtk::Application, files: &[gio::File], items: bool) -> Rc<Win> {
    let mut tabs: Vec<(gio::File, Vec<gio::File>)> = Vec::new();
    for f in files {
        let dir = f.query_file_type(gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE) == gio::FileType::Directory;
        let (place, pick) = match f.parent() {
            Some(p) if items || !dir => (p, Some(f.clone())),
            _ => (f.clone(), None),
        };
        match tabs.iter_mut().find(|(p, _)| p.equal(&place)) {
            Some((_, picks)) => picks.extend(pick),
            None => tabs.push((place, pick.into_iter().collect())),
        }
    }
    let w = Win::new(app, tabs.iter().map(|(p, _)| Loc::Dir(p.clone())).collect());
    for ((t, _), (_, picks)) in w.tabs.borrow().iter().zip(&tabs) {
        if !picks.is_empty() {
            t.select_later(picks.clone(), false);
        }
    }
    w.win.present();
    w
}

/// org.freedesktop.FileManager1: what apps call for "Show in folder" (browsers' downloads...), "Open containing folder"
/// and an item's properties. Owned by the first instance; D-Bus starts one for it (org.agros.Files.FileManager1.service)
fn file_manager1(app: &gtk::Application) {
    const XML: &str = r#"<node><interface name="org.freedesktop.FileManager1">
<method name="ShowFolders"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
<method name="ShowItems"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
<method name="ShowItemProperties"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
</interface></node>"#;
    let Some(conn) = app.dbus_connection() else { return };
    let Some(iface) = gio::DBusNodeInfo::for_xml(XML).ok().and_then(|n| n.lookup_interface("org.freedesktop.FileManager1")) else { return };
    let weak = app.downgrade();
    let reg = conn
        .register_object("/org/freedesktop/FileManager1", &iface)
        .method_call(move |_, _, _, _, method, params, call| {
            let (Some(app), Some((uris, _))) = (weak.upgrade(), params.get::<(Vec<String>, String)>()) else {
                call.return_value(None);
                return;
            };
            let files: Vec<gio::File> = uris.iter().map(gio::File::for_commandline_arg).collect();
            match method {
                "ShowFolders" => {
                    show(&app, &files, false);
                }
                "ShowItems" => {
                    show(&app, &files, true);
                }
                _ => {
                    let w = show(&app, &files, true);
                    dialogs::properties(&w.win, files);
                }
            }
            call.return_value(None);
        })
        .build();
    if reg.is_ok() {
        gio::bus_own_name_on_connection(&conn, "org.freedesktop.FileManager1", gio::BusNameOwnerFlags::NONE, |_, _| {}, |_, _| {});
    }
}

/// The window-wide shortcuts (the file list's own, Ctrl+C and Delete..., are the list's: tab.rs, so the address and
/// search boxes keep theirs)
fn accels(app: &gtk::Application) {
    for (action, keys) in [
        ("win.back", &["<Alt>Left"][..]),
        ("win.forward", &["<Alt>Right"]),
        ("win.up", &["<Alt>Up"]),
        ("win.refresh", &["F5", "<Control>r"]),
        ("win.new-folder", &["<Control><Shift>n"]),
        ("win.copy-path", &["<Control><Shift>c"]),
        ("win.rename", &["F2"]),
        ("win.properties", &["<Alt>Return"]),
        ("win.new-tab", &["<Control>t"]),
        ("win.close-tab", &["<Control>w"]),
        ("win.new-window", &["<Control>n"]),
        ("win.next-tab", &["<Control>Tab", "<Control>Page_Down"]),
        ("win.prev-tab", &["<Control><Shift>Tab", "<Control>Page_Up"]),
        ("win.address", &["<Control>l", "<Alt>d", "F4"]),
        ("win.search", &["<Control>f", "<Control>e", "F3"]),
        ("win.hidden", &["<Control>h"]),
        ("win.preview", &["<Alt>p"]),
        ("win.view::large", &["<Control><Shift>2"]),
        ("win.view::medium", &["<Control><Shift>3"]),
        ("win.view::details", &["<Control><Shift>6"]),
    ] {
        app.set_accels_for_action(action, keys);
    }
}

pub struct Win {
    pub win: gtk::ApplicationWindow,
    pages: gtk::Stack,
    strip: gtk::Box,
    // (in the strip's order, each with its head there)
    tabs: RefCell<Vec<(Rc<Tab>, gtk::Box)>>,
    pub ops: Rc<ops::Ops>,
}

impl Win {
    fn new(app: &gtk::Application, mut locs: Vec<Loc>) -> Rc<Win> {
        let win = gtk::ApplicationWindow::builder().application(app).title("File Explorer").default_width(1240).default_height(780).build();
        // (no GTK title bar: hyprbars draws the window's)
        win.set_titlebar(Some(&ui::hbox(0)));
        ui::app_css(&win, CSS);
        // The tabs scroll when there are more than fit; + follows the last one (the row's spare room after it)
        let strip = ui::hbox(4);
        let strip_scroll = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::External)
            .vscrollbar_policy(gtk::PolicyType::Never)
            .propagate_natural_width(true)
            .child(&strip)
            .build();
        let plus = ui::icon_button("add", "New tab (Ctrl+T)");
        plus.add_css_class("flat");
        plus.set_action_name(Some("win.new-tab"));
        let top = ui::hbox(4);
        top.add_css_class("tabstrip");
        top.append(&strip_scroll);
        top.append(&plus);
        let pages = gtk::Stack::builder().vexpand(true).build();
        pages.add_css_class("pages");
        let body = ui::vbox(0);
        body.append(&top);
        body.append(&pages);
        let jobs = ui::vbox(8);
        jobs.set_halign(gtk::Align::End);
        jobs.set_valign(gtk::Align::End);
        jobs.set_margin_end(32);
        jobs.set_margin_bottom(64);
        let toast = gtk::Label::builder().halign(gtk::Align::Center).valign(gtk::Align::End).margin_bottom(64).visible(false).wrap(true).build();
        toast.add_css_class("toast");
        let overlay = gtk::Overlay::builder().child(&body).build();
        overlay.add_overlay(&jobs);
        overlay.add_overlay(&toast);
        win.set_child(Some(&overlay));
        let ops = ops::Ops::new(&win, &jobs, &toast);
        let w = Rc::new(Win { win, pages, strip, tabs: RefCell::new(Vec::new()), ops });
        ui::keep_alive(&w.win, w.clone());
        w.actions();
        w.pages.connect_visible_child_notify(glib::clone!(#[weak] w, move |p| {
            for (t, head) in w.tabs.borrow().iter() {
                if p.visible_child().as_ref() == Some(t.page.upcast_ref()) {
                    head.add_css_class("current");
                } else {
                    head.remove_css_class("current");
                }
            }
            if let Some(t) = w.current() {
                w.tab_changed(&t);
                t.focus_files();
            }
        }));
        w.win.connect_destroy(glib::clone!(#[weak] w, move |_| {
            for (t, _) in w.tabs.borrow().iter() {
                t.dispose();
            }
        }));
        if locs.is_empty() {
            locs.push(Loc::Home);
        }
        for (n, l) in locs.into_iter().enumerate() {
            w.add_tab(l, n == 0);
        }
        w
    }

    pub fn add_tab(self: &Rc<Self>, loc: Loc, focus: bool) {
        let t = Tab::new(self, loc);
        // Its head: icon and name (a click shows it, a drag moves it along the strip), and its close button
        let label = ui::hbox(6);
        label.append(&ui::icon("folder"));
        label.append(&gtk::Label::new(None));
        let pick = gtk::Button::builder().child(&label).build();
        pick.add_css_class("tabbtn");
        pick.connect_clicked(glib::clone!(#[weak(rename_to = w)] self, #[weak] t, move |_| w.pages.set_visible_child(&t.page)));
        let close = ui::icon_button("close", "Close tab (Ctrl+W)");
        close.add_css_class("flat");
        close.add_css_class("small");
        close.connect_clicked(glib::clone!(#[weak(rename_to = w)] self, #[weak] t, move |_| w.close_tab(&t)));
        let head = ui::hbox(0);
        head.add_css_class("tabhead");
        head.append(&pick);
        head.append(&close);
        let middle = gtk::GestureClick::builder().button(2).build();
        middle.connect_pressed(glib::clone!(#[weak(rename_to = w)] self, #[weak] t, move |_, _, _, _| w.close_tab(&t)));
        head.add_controller(middle);
        // (dragged by its page's widget name: unique in the process)
        thread_local!(static NEXT: std::cell::Cell<u32> = const { std::cell::Cell::new(0) });
        let id = format!("tab-{}", NEXT.with(|n| n.replace(n.get() + 1)));
        t.page.set_widget_name(&id);
        let drag = gtk::DragSource::builder().actions(gtk::gdk::DragAction::MOVE).build();
        drag.connect_prepare(move |_, _, _| Some(gtk::gdk::ContentProvider::for_value(&id.to_value())));
        pick.add_controller(drag);
        // Dropped on it: a tab moves along the strip, files go into its folder; files held over it show it (Windows')
        let drop = gtk::DropTarget::new(glib::Type::INVALID, gtk::gdk::DragAction::COPY | gtk::gdk::DragAction::MOVE);
        // (files first: a file list can be read as text too, a tab never as files)
        drop.set_types(&[gtk::gdk::FileList::static_type(), glib::Type::STRING]);
        let hover: Rc<RefCell<Option<glib::SourceId>>> = Rc::default();
        drop.connect_enter(glib::clone!(#[weak(rename_to = w)] self, #[weak] t, #[strong] hover, #[upgrade_or] gtk::gdk::DragAction::empty(), move |d, _, _| {
            let files = d.current_drop().is_some_and(|d| d.formats().contains_type(gtk::gdk::FileList::static_type()));
            if !files {
                return gtk::gdk::DragAction::MOVE;
            }
            let h = hover.clone();
            hover.replace(Some(glib::timeout_add_local_once(std::time::Duration::from_millis(500), glib::clone!(#[weak] w, #[weak] t, move || {
                h.take();
                w.pages.set_visible_child(&t.page);
            }))));
            // (one preferred action, as GTK wants: dropped decides copy or move itself)
            gtk::gdk::DragAction::MOVE
        }));
        let stop = glib::clone!(#[strong] hover, move || {
            if let Some(s) = hover.take() {
                s.remove();
            }
        });
        let s = stop.clone();
        drop.connect_leave(move |_| s());
        drop.connect_drop(glib::clone!(#[weak(rename_to = w)] self, #[weak] head, #[weak] t, #[upgrade_or] false, move |d, v, x, _| {
            stop();
            if let Ok(l) = v.get::<gtk::gdk::FileList>() {
                return t.drop_here(l.files(), d.current_event_state());
            }
            let Ok(id) = v.get::<String>() else { return false };
            w.move_tab(&id, &head, x > f64::from(head.width()) / 2.0)
        }));
        head.add_controller(drop);
        self.strip.append(&head);
        // (listed before its page is added: the stack shows its first page at once, and the handler looks it up)
        self.tabs.borrow_mut().push((t.clone(), head));
        self.pages.add_child(&t.page);
        self.tab_changed(&t);
        if focus || self.tabs.borrow().len() == 1 {
            self.pages.set_visible_child(&t.page);
        }
    }

    /// A tab dragged onto another's head: put before it, or after it (dropped on its right half)
    fn move_tab(&self, id: &str, onto: &gtk::Box, after: bool) -> bool {
        let mut tabs = self.tabs.borrow_mut();
        let Some(from) = tabs.iter().position(|(t, _)| t.page.widget_name() == id) else { return false };
        if tabs[from].1 == *onto {
            return false;
        }
        let moved = tabs.remove(from);
        let Some(mut at) = tabs.iter().position(|(_, h)| h == onto) else {
            tabs.insert(from, moved);
            return false;
        };
        if after {
            at += 1;
        }
        let before = at.checked_sub(1).map(|i| tabs[i].1.clone());
        self.strip.reorder_child_after(&moved.1, before.as_ref());
        tabs.insert(at, moved);
        true
    }

    fn select(&self, n: usize) {
        if let Some((t, _)) = self.tabs.borrow().get(n) {
            self.pages.set_visible_child(&t.page);
        }
    }

    fn position(&self) -> usize {
        let page = self.pages.visible_child();
        self.tabs.borrow().iter().position(|(t, _)| page.as_ref() == Some(t.page.upcast_ref())).unwrap_or(0)
    }

    fn close_tab(&self, t: &Rc<Tab>) {
        if self.tabs.borrow().len() == 1 {
            self.win.close();
            return;
        }
        t.dispose();
        // (as a browser: closing the tab shown shows the one after it, else the one before)
        let n = self.tabs.borrow().iter().position(|(x, _)| Rc::ptr_eq(x, t));
        let Some(n) = n else { return };
        let shown = self.position() == n;
        let (_, head) = self.tabs.borrow_mut().remove(n);
        self.strip.remove(&head);
        if shown {
            self.select(n.min(self.tabs.borrow().len() - 1));
        }
        self.pages.remove(&t.page);
    }

    pub fn current(&self) -> Option<Rc<Tab>> {
        let page = self.pages.visible_child()?;
        self.tabs.borrow().iter().find(|(t, _)| t.page == page).map(|(t, _)| t.clone())
    }

    /// A tab's place changed: its name and icon, the window's title, the actions
    pub fn tab_changed(&self, t: &Tab) {
        let (mut name, mut icon) = tab::title_of(&t.loc.borrow());
        if let Some(q) = t.searching_text() {
            name = format!("“{q}” in {name}");
            icon = "search";
        }
        let head = self.tabs.borrow().iter().find(|(x, _)| std::ptr::eq(&**x, t)).map(|(_, h)| h.clone());
        // (head > button > [icon, name])
        if let Some(h) = head.and_then(|h| h.first_child()) {
            let label = h.first_child();
            if let Some(i) = label.as_ref().and_then(|b| b.first_child()).and_downcast::<gtk::Label>() {
                i.set_text(icon);
            }
            if let Some(l) = label.as_ref().and_then(|b| b.first_child()).and_then(|i| i.next_sibling()).and_downcast::<gtk::Label>() {
                // (a long name cut by hand: a tab no wider than 24 letters)
                l.set_text(&if name.chars().count() > 24 { format!("{}…", name.chars().take(23).collect::<String>()) } else { name.clone() });
            }
            h.set_tooltip_text(t.loc.borrow().file().map(|f| f.parse_name().to_string()).as_deref());
        }
        if self.current().is_some_and(|c| std::ptr::eq(&*c, t)) {
            self.win.set_title(Some(&format!("{name} - File Explorer")));
        }
        self.sync();
    }

    fn action(&self, name: &str) -> Option<gio::SimpleAction> {
        self.win.lookup_action(name).and_downcast()
    }

    /// The actions as the current tab and the settings stand: what's possible, what's ticked
    pub fn sync(&self) {
        let Some(t) = self.current() else { return };
        let loc = t.loc.borrow().clone();
        let dir = loc.file().is_some();
        let trash = loc.file().is_some_and(tab::is_trash);
        let picked = !t.selected_infos().is_empty();
        let set = |n: &str, on: bool| {
            if let Some(a) = self.action(n) {
                a.set_enabled(on);
            }
        };
        set("back", t.can_back());
        set("forward", t.can_forward());
        set("up", !matches!(loc, Loc::Home));
        for n in ["paste", "new-folder", "new-file"] {
            set(n, dir && !trash);
        }
        for n in ["cut", "copy", "rename", "compress", "open", "open-with"] {
            set(n, picked && !trash);
        }
        set("delete", picked);
        set("delete-forever", picked);
        set("restore", picked && trash);
        let p = prefs();
        let state = |n: &str, v: glib::Variant| {
            if let Some(a) = self.action(n) {
                a.set_state(&v);
            }
        };
        state("view", p.view.to_variant());
        state("sort", p.sort.to_variant());
        state("sort-desc", p.desc.to_variant());
        state("hidden", p.hidden.to_variant());
        state("extensions", p.extensions.to_variant());
        state("preview", p.preview.to_variant());
    }

    fn actions(self: &Rc<Self>) {
        let add = |name: &str, f: fn(&Rc<Win>, &Rc<Tab>)| {
            let a = gio::SimpleAction::new(name, None);
            a.connect_activate(glib::clone!(#[weak(rename_to = w)] self, move |_, _| {
                if let Some(t) = w.current() {
                    f(&w, &t);
                }
            }));
            self.win.add_action(&a);
        };
        add("back", |_, t| t.back());
        add("forward", |_, t| t.forward());
        add("up", |_, t| t.up());
        add("refresh", |_, t| t.refresh());
        add("new-folder", |_, t| t.create(true));
        add("new-file", |_, t| t.create(false));
        add("cut", |_, t| ops::set_clipboard(&t.page, &t.selected_files(), true));
        add("copy", |_, t| ops::set_clipboard(&t.page, &t.selected_files(), false));
        add("paste", |_, t| t.paste());
        add("copy-path", |_, t| {
            let mut files = t.selected_files();
            if files.is_empty() {
                files.extend(t.loc.borrow().file().cloned());
            }
            let text = files.iter().map(|f| f.parse_name().to_string()).collect::<Vec<_>>().join("\n");
            t.page.clipboard().set_text(&text);
        });
        add("rename", |_, t| t.rename());
        add("delete", |w, t| {
            let files = t.selected_files();
            if files.is_empty() {
                return;
            }
            if t.loc.borrow().file().is_some_and(tab::is_trash) {
                w.delete_forever(files);
                return;
            }
            let ops = w.ops.clone();
            glib::spawn_future_local(async move { ops.trash(files).await });
        });
        add("delete-forever", |w, t| w.delete_forever(t.selected_files()));
        add("select-all", |_, t| {
            t.sel.select_all();
        });
        add("select-none", |_, t| {
            t.sel.unselect_all();
        });
        add("invert", |_, t| t.invert());
        add("properties", |w, t| {
            let mut files = t.selected_files();
            if files.is_empty() {
                files.extend(t.loc.borrow().file().cloned());
            }
            dialogs::properties(&w.win, files);
        });
        add("folder-properties", |w, t| dialogs::properties(&w.win, t.loc.borrow().file().cloned().into_iter().collect()));
        add("open", |_, t| t.open_infos(&t.selected_infos()));
        add("open-tab", |w, t| {
            for f in t.selected_files() {
                w.add_tab(Loc::Dir(f), false);
            }
        });
        add("open-with", |w, t| dialogs::open_with(&w.win, t.selected_files()));
        add("open-location", |_, t| {
            if let Some(f) = t.selected_files().into_iter().next() {
                t.open_location(f);
            }
        });
        add("terminal", |_, t| t.terminal());
        add("wallpaper", |_, t| t.wallpaper());
        add("pin", |_, t| {
            let picked = t.selected_files();
            let f = if picked.len() == 1 { picked[0].clone() } else if let Some(f) = t.loc.borrow().file() { f.clone() } else { return };
            pin(&f, !places::is_pinned(&f));
        });
        add("compress", |_, t| t.compress());
        add("extract", |_, t| t.extract());
        add("restore", |w, t| {
            let items: Vec<(gio::File, gio::File)> = t
                .selected_infos()
                .iter()
                .filter_map(|i| Some((tab::file_of(i)?, gio::File::for_path(i.attribute_byte_string("trash::orig-path")?.as_str()))))
                .collect();
            let ops = w.ops.clone();
            glib::spawn_future_local(async move {
                ops.restore(items).await;
            });
        });
        add("empty-trash", |w, _| {
            let ops = w.ops.clone();
            ui::confirm(&w.win, "Empty the Recycle Bin?", "Everything in it is deleted for good.", "Empty", true, move || {
                let ops = ops.clone();
                glib::spawn_future_local(async move { ops.empty_trash().await });
            });
        });
        add("undo", |w, t| w.undo_redo(t, false));
        add("redo", |w, t| w.undo_redo(t, true));
        add("new-tab", |w, _| w.add_tab(Loc::Home, true));
        add("close-tab", |w, t| w.close_tab(t));
        add("new-window", |w, t| {
            if let Some(app) = w.win.application() {
                Win::new(&app, vec![t.loc.borrow().clone()]).win.present();
            }
        });
        add("next-tab", |w, _| w.select((w.position() + 1) % w.tabs.borrow().len()));
        add("prev-tab", |w, _| {
            let n = w.tabs.borrow().len();
            w.select((w.position() + n - 1) % n);
        });
        add("address", |_, t| t.edit_address());
        add("search", |_, t| {
            t.search.grab_focus();
        });
        add("menu", |_, t| t.menu_key());

        // Toggles and choices: the settings
        let toggle = |name: &str, f: fn(&mut tab::Prefs) -> &mut bool| {
            let a = gio::SimpleAction::new_stateful(name, None, &false.to_variant());
            a.connect_activate(move |_, _| set_prefs(|p| *f(p) = !*f(p)));
            self.win.add_action(&a);
        };
        toggle("hidden", |p| &mut p.hidden);
        toggle("extensions", |p| &mut p.extensions);
        toggle("preview", |p| &mut p.preview);
        toggle("sort-desc", |p| &mut p.desc);
        let choice = |name: &str, f: fn(&mut tab::Prefs, String)| {
            let a = gio::SimpleAction::new_stateful(name, Some(glib::VariantTy::STRING), &"".to_variant());
            a.connect_change_state(move |_, v| {
                if let Some(v) = v.and_then(|v| v.get::<String>()) {
                    set_prefs(|p| f(p, v));
                }
            });
            self.win.add_action(&a);
        };
        choice("view", |p, v| p.view = v);
        choice("sort", |p, v| p.sort = v);

        // With a place: a side bar's or Home's item
        let with_uri = |name: &str, f: fn(&Rc<Win>, gio::File)| {
            let a = gio::SimpleAction::new(name, Some(glib::VariantTy::STRING));
            a.connect_activate(glib::clone!(#[weak(rename_to = w)] self, move |_, v| {
                if let Some(u) = v.and_then(|v| v.get::<String>()) {
                    f(&w, gio::File::for_uri(&u));
                }
            }));
            self.win.add_action(&a);
        };
        with_uri("open-uri-tab", |w, f| w.add_tab(Loc::Dir(f), false));
        with_uri("pin-uri", |_, f| pin(&f, true));
        with_uri("unpin-uri", |_, f| pin(&f, false));
        with_uri("open-location-uri", |w, f| {
            if let Some(t) = w.current() {
                t.open_location(f);
            }
        });
    }

    fn delete_forever(self: &Rc<Self>, files: Vec<gio::File>) {
        if files.is_empty() {
            return;
        }
        let what = if files.len() == 1 { format!("“{}”", ops::name_of(&files[0])) } else { names::items(files.len()) };
        let ops = self.ops.clone();
        ui::confirm(&self.win, "Delete permanently?", &format!("{what} will be deleted for good, not moved to the Recycle Bin."), "Delete", true, move || {
            let (ops, files) = (ops.clone(), files.clone());
            glib::spawn_future_local(async move { ops.delete(files).await });
        });
    }

    fn undo_redo(self: &Rc<Self>, t: &Rc<Tab>, redo: bool) {
        let (ops, t) = (self.ops.clone(), t.clone());
        glib::spawn_future_local(async move {
            let files = if redo { ops.redo().await } else { ops.undo().await };
            t.select_later(files, false);
        });
    }
}

/// Pinned to Quick access or not: every side bar and Home following
fn pin(f: &gio::File, on: bool) {
    let _ = places::set_pinned(f, on);
    for t in tab::all_tabs() {
        t.build_sidebar();
        if matches!(*t.loc.borrow(), Loc::Home) {
            t.build_home();
        }
    }
}
