//! A File Explorer tab, laid out as Windows 11's: back, forward, up and refresh, the address as breadcrumbs (click
//! beside them to type a path, ~ or a URI), the search box (this folder and every folder in it, as you type); the
//! command bar (New, Cut, Copy, Paste, Rename, Delete, Sort, View, more); the side bar (Home, your folders and
//! pins, This PC and its drives, the Recycle Bin), the files (Details with sortable columns, or icons with
//! thumbnails), the details pane, and the status bar (how many, how many picked and their size, the view). Home lists
//! Quick access and your recent files; This PC your folders and the drives with their free space.
//! Files: GTK's DirectoryList (it follows changes on disk), hidden ones filtered, folders first, sorted as the columns
//! say; picked as Windows' are (click, Ctrl, Shift, dragging a box), opened with a double-click or Enter, dragged to
//! move (the same drive) or copy (another; Ctrl copies, Shift moves), right-clicked for their menu.

use crate::{Win, dialogs, names, ops, ops::name_of, places, thumbs};
use agros_theme::ui;
use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    path::PathBuf,
    rc::{Rc, Weak},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering as AO},
    },
};

pub const ATTRS: &str = "standard::type,standard::name,standard::display-name,standard::size,standard::content-type,standard::icon,\
standard::is-hidden,standard::is-backup,standard::is-symlink,time::modified,thumbnail::path,thumbnail::is-valid,thumbnail::failed,\
trash::orig-path,trash::deletion-date,id::filesystem";

#[derive(Clone)]
pub enum Loc {
    Home,
    Pc,
    Dir(gio::File),
}

impl Loc {
    pub fn same(&self, o: &Loc) -> bool {
        match (self, o) {
            (Loc::Home, Loc::Home) | (Loc::Pc, Loc::Pc) => true,
            (Loc::Dir(a), Loc::Dir(b)) => a.equal(b),
            _ => false,
        }
    }
    pub fn file(&self) -> Option<&gio::File> {
        if let Loc::Dir(f) = self { Some(f) } else { None }
    }
}

pub fn is_trash(f: &gio::File) -> bool {
    f.uri_scheme().as_deref() == Some("trash")
}

/// How a place is called (a tab's name, the window's title) and its icon
pub fn title_of(loc: &Loc) -> (String, &'static str) {
    match loc {
        Loc::Home => ("Home".into(), "home"),
        Loc::Pc => ("This PC".into(), "computer"),
        Loc::Dir(f) if is_trash(f) => ("Recycle Bin".into(), "delete"),
        Loc::Dir(f) if f.path().is_some_and(|p| p == glib::home_dir()) => (glib::user_name().to_string_lossy().into_owned(), "home"),
        Loc::Dir(f) if f.path().is_some_and(|p| p == std::path::Path::new("/")) => ("Computer".into(), "hard_drive"),
        Loc::Dir(f) => (name_of(f), "folder"),
    }
}

/// The settings every tab shares, kept in ~/.config/agros/files.json
#[derive(Clone)]
pub struct Prefs {
    /// "details", "medium" or "large"
    pub view: String,
    pub hidden: bool,
    pub extensions: bool,
    pub preview: bool,
    /// "name", "modified", "type" or "size"
    pub sort: String,
    pub desc: bool,
}

fn prefs_file() -> PathBuf {
    glib::user_config_dir().join("agros/files.json")
}

impl Prefs {
    fn load() -> Prefs {
        let v: serde_json::Value = std::fs::read_to_string(prefs_file()).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default();
        let s = |k: &str, d: &str| v[k].as_str().unwrap_or(d).to_string();
        let b = |k: &str, d: bool| v[k].as_bool().unwrap_or(d);
        Prefs { view: s("view", "details"), hidden: b("hidden", false), extensions: b("extensions", true), preview: b("preview", false), sort: s("sort", "name"), desc: b("desc", false) }
    }
    fn save(&self) {
        let v = serde_json::json!({"view": self.view, "hidden": self.hidden, "extensions": self.extensions, "preview": self.preview, "sort": self.sort, "desc": self.desc});
        let f = prefs_file();
        if let Some(d) = f.parent() {
            let _ = std::fs::create_dir_all(d);
        }
        let _ = std::fs::write(f, serde_json::to_string_pretty(&v).unwrap_or_default());
    }
}

thread_local! {
    static PREFS: RefCell<Prefs> = RefCell::new(Prefs::load());
    static TABS: RefCell<Vec<Weak<Tab>>> = const { RefCell::new(Vec::new()) };
}

pub fn prefs() -> Prefs {
    PREFS.with_borrow(|p| p.clone())
}

/// A setting changed, kept, and every tab in every window following it
pub fn set_prefs(f: impl FnOnce(&mut Prefs)) {
    PREFS.with_borrow_mut(|p| {
        f(p);
        p.save();
    });
    for t in all_tabs() {
        t.apply_prefs();
    }
}

pub fn all_tabs() -> Vec<Rc<Tab>> {
    TABS.with_borrow_mut(|v| {
        v.retain(|w| w.strong_count() > 0);
        v.iter().filter_map(Weak::upgrade).collect()
    })
}

pub fn file_of(i: &gio::FileInfo) -> Option<gio::File> {
    i.attribute_object("standard::file").and_downcast()
}

fn info_is_dir(i: &gio::FileInfo) -> bool {
    i.file_type() == gio::FileType::Directory
}

fn date_text(secs: u64) -> String {
    if secs == 0 {
        return String::new();
    }
    glib::DateTime::from_unix_local(secs as i64).and_then(|d| d.format("%x %H:%M")).map(|s| s.to_string()).unwrap_or_default()
}

fn kind_text(i: &gio::FileInfo) -> String {
    if info_is_dir(i) {
        return "File folder".into();
    }
    i.content_type().map(|c| gio::content_type_get_description(&c).to_string()).unwrap_or_default()
}

/// The name shown: without its extension when extensions are hidden (a folder's whole)
fn shown_name(i: &gio::FileInfo, ext: bool) -> String {
    let n = i.display_name().to_string();
    if ext || info_is_dir(i) { n } else { names::split_ext(&n).0.to_string() }
}

fn is_archive(i: &gio::FileInfo) -> bool {
    let n = i.display_name().to_lowercase();
    [".zip", ".7z", ".rar", ".tar", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tar.zst"].iter().any(|e| n.ends_with(e))
}

/// A menu item for an action, its shortcut shown
fn item(menu: &gio::Menu, label: &str, action: &str, accel: Option<&str>) {
    let i = gio::MenuItem::new(Some(label), Some(action));
    if let Some(a) = accel {
        i.set_attribute_value("accel", Some(&a.to_variant()));
    }
    menu.append_item(&i);
}

fn item_with(menu: &gio::Menu, label: &str, action: &str, target: &str) {
    let i = gio::MenuItem::new(Some(label), None);
    i.set_action_and_target_value(Some(action), Some(&target.to_variant()));
    menu.append_item(&i);
}

pub struct Tab {
    pub page: gtk::Box,
    win: Weak<Win>,
    pub loc: RefCell<Loc>,
    back: RefCell<Vec<Loc>>,
    fwd: RefCell<Vec<Loc>>,
    crumbs: gtk::Box,
    crumb_scroll: gtk::ScrolledWindow,
    addr: gtk::Stack,
    address: gtk::Entry,
    pub search: gtk::SearchEntry,
    content: gtk::Stack,
    home: gtk::Box,
    pc: gtk::Box,
    sidebar: gtk::Box,
    dir: gtk::DirectoryList,
    found: gio::ListStore,
    filter: gtk::CustomFilter,
    filtered: gtk::FilterListModel,
    sort: gtk::SortListModel,
    pub sel: gtk::MultiSelection,
    details: gtk::ColumnView,
    cols: Vec<gtk::ColumnViewColumn>,
    icons: gtk::GridView,
    views: gtk::Stack,
    empty: gtk::Label,
    preview: gtk::Box,
    preview_scroll: gtk::ScrolledWindow,
    status: gtk::Label,
    menu: gtk::PopoverMenu,
    searching: RefCell<Option<Arc<AtomicBool>>>,
    query: RefCell<String>,
    /// Files to pick once the folder lists them (after a paste, a new folder...), and whether to rename the first
    pending: RefCell<Vec<gio::File>>,
    pending_rename: Cell<bool>,
    watch: RefCell<Option<gio::FileMonitor>>,
    listed: gtk::MapListModel,
    fresh: Rc<RefCell<HashMap<String, gio::FileInfo>>>,
    typed: RefCell<(String, i64)>,
}

impl Tab {
    pub fn new(win: &Rc<Win>, loc: Loc) -> Rc<Tab> {
        // Toolbar: back, forward, up, refresh; the address; search
        let nav = ui::hbox(2);
        for (icon, tip, action) in [
            ("arrow_back", "Back (Alt+Left)", "win.back"),
            ("arrow_forward", "Forward (Alt+Right)", "win.forward"),
            ("arrow_upward", "Up to the folder it's in (Alt+Up)", "win.up"),
            ("refresh", "Refresh (F5)", "win.refresh"),
        ] {
            let b = ui::icon_button(icon, tip);
            b.add_css_class("flat");
            b.set_action_name(Some(action));
            nav.append(&b);
        }
        let crumbs = ui::hbox(0);
        let crumb_scroll = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::External)
            .vscrollbar_policy(gtk::PolicyType::Never)
            .hexpand(true)
            .child(&crumbs)
            .build();
        let crumb_box = ui::hbox(4);
        crumb_box.add_css_class("crumbs");
        crumb_box.append(&crumb_scroll);
        let address = gtk::Entry::builder().hexpand(true).build();
        address.add_css_class("address");
        let addr = gtk::Stack::builder().hexpand(true).build();
        addr.add_named(&crumb_box, Some("crumbs"));
        addr.add_named(&address, Some("edit"));
        let search = gtk::SearchEntry::builder().placeholder_text("Search").width_request(260).build();
        search.set_search_delay(350);
        let toolbar = ui::hbox(8);
        toolbar.add_css_class("navbar");
        toolbar.append(&nav);
        toolbar.append(&addr);
        toolbar.append(&search);

        // Command bar
        let cmd = ui::hbox(2);
        cmd.add_css_class("commandbar");
        let menu_button = |icon: &str, text: &str, model: &gio::Menu| {
            let c = ui::hbox(6);
            c.append(&ui::icon(icon));
            if !text.is_empty() {
                c.append(&gtk::Label::new(Some(text)));
            }
            let m = gtk::MenuButton::builder().child(&c).menu_model(model).always_show_arrow(!text.is_empty()).build();
            m.set_tooltip_text(Some(if text.is_empty() { "See more" } else { text }));
            m
        };
        let new_menu = gio::Menu::new();
        item(&new_menu, "Folder", "win.new-folder", Some("<Control><Shift>n"));
        item(&new_menu, "Text document", "win.new-file", None);
        let new_btn = menu_button("add_circle", "New", &new_menu);
        new_btn.add_css_class("new");
        cmd.append(&new_btn);
        cmd.append(&gtk::Separator::new(gtk::Orientation::Vertical));
        for (icon, tip, action) in [
            ("content_cut", "Cut (Ctrl+X)", "win.cut"),
            ("content_copy", "Copy (Ctrl+C)", "win.copy"),
            ("content_paste", "Paste (Ctrl+V)", "win.paste"),
            ("drive_file_rename_outline", "Rename (F2)", "win.rename"),
            ("delete", "Delete (Delete)", "win.delete"),
        ] {
            let b = ui::icon_button(icon, tip);
            b.add_css_class("flat");
            b.set_action_name(Some(action));
            cmd.append(&b);
        }
        cmd.append(&gtk::Separator::new(gtk::Orientation::Vertical));
        let sort_menu = gio::Menu::new();
        let by = gio::Menu::new();
        for (label, key) in [("Name", "name"), ("Date modified", "modified"), ("Type", "type"), ("Size", "size")] {
            item_with(&by, label, "win.sort", key);
        }
        sort_menu.append_section(None, &by);
        let order = gio::Menu::new();
        item(&order, "Descending", "win.sort-desc", None);
        sort_menu.append_section(None, &order);
        cmd.append(&menu_button("swap_vert", "Sort", &sort_menu));
        let view_menu = gio::Menu::new();
        let views = gio::Menu::new();
        item_with(&views, "Large icons", "win.view", "large");
        item_with(&views, "Medium icons", "win.view", "medium");
        item_with(&views, "Details", "win.view", "details");
        view_menu.append_section(None, &views);
        let show = gio::Menu::new();
        item(&show, "Details pane", "win.preview", Some("<Alt>p"));
        item(&show, "File name extensions", "win.extensions", None);
        item(&show, "Hidden items", "win.hidden", Some("<Control>h"));
        view_menu.append_section(Some("Show"), &show);
        cmd.append(&menu_button("view_list", "View", &view_menu));
        let more = gio::Menu::new();
        let a = gio::Menu::new();
        item(&a, "Undo", "win.undo", Some("<Control>z"));
        item(&a, "Redo", "win.redo", Some("<Control>y"));
        more.append_section(None, &a);
        let b = gio::Menu::new();
        item(&b, "Select all", "win.select-all", Some("<Control>a"));
        item(&b, "Select none", "win.select-none", None);
        item(&b, "Invert selection", "win.invert", None);
        more.append_section(None, &b);
        let c = gio::Menu::new();
        item(&c, "Copy path", "win.copy-path", Some("<Control><Shift>c"));
        item(&c, "Pin to Quick access", "win.pin", None);
        item(&c, "Open in Terminal", "win.terminal", None);
        item(&c, "Properties", "win.properties", Some("<Alt>Return"));
        more.append_section(None, &c);
        let d = gio::Menu::new();
        item(&d, "New window", "win.new-window", Some("<Control>n"));
        more.append_section(None, &d);
        cmd.append(&menu_button("more_horiz", "", &more));
        let spacer = ui::hbox(0);
        spacer.set_hexpand(true);
        cmd.append(&spacer);
        let pane = gtk::ToggleButton::builder().tooltip_text("Details pane (Alt+P)").action_name("win.preview").build();
        let pc = ui::hbox(6);
        pc.append(&ui::icon("vertical_split"));
        pc.append(&gtk::Label::new(Some("Details")));
        pane.set_child(Some(&pc));
        pane.add_css_class("flat");
        cmd.append(&pane);

        // Side bar
        let sidebar = ui::vbox(2);
        sidebar.add_css_class("side");
        let side_scroll = gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).width_request(230).hexpand(false).child(&sidebar).build();

        // The files: the model chain, Details and icons over it
        let dir = gtk::DirectoryList::new(Some(ATTRS), gio::File::NONE);
        let found = gio::ListStore::new::<gio::FileInfo>();
        let filter = gtk::CustomFilter::new(|o| {
            let i = o.downcast_ref::<gio::FileInfo>().expect("file info");
            prefs().hidden || !(i.is_hidden() || i.is_backup())
        });
        // (the directory's infos, but a file changed since given in its fresh info: see watch)
        let fresh: Rc<RefCell<HashMap<String, gio::FileInfo>>> = Rc::default();
        let listed = gtk::MapListModel::new(Some(dir.clone()), glib::clone!(#[strong] fresh, move |o: &glib::Object| {
            let uri = o.downcast_ref::<gio::FileInfo>().and_then(file_of).map(|f| f.uri());
            uri.and_then(|u| fresh.borrow().get(u.as_str()).cloned()).map(|i| i.upcast()).unwrap_or_else(|| o.clone())
        }));
        let filtered = gtk::FilterListModel::new(Some(listed.clone()), Some(filter.clone()));
        let details = gtk::ColumnView::builder().show_column_separators(false).enable_rubberband(true).reorderable(false).build();
        details.add_css_class("details");
        let folders_first = gtk::CustomSorter::new(|a, b| {
            let (a, b) = (a.downcast_ref::<gio::FileInfo>().expect("info"), b.downcast_ref::<gio::FileInfo>().expect("info"));
            info_is_dir(b).cmp(&info_is_dir(a)).into()
        });
        let sorters = gtk::MultiSorter::new();
        sorters.append(folders_first);
        if let Some(s) = details.sorter() {
            sorters.append(s);
        }
        let sort = gtk::SortListModel::new(Some(filtered.clone()), Some(sorters));
        let sel = gtk::MultiSelection::new(Some(sort.clone()));
        details.set_model(Some(&sel));
        let col = |title: &str, sorter: gtk::CustomSorter, expand: bool, width: i32| {
            let c = gtk::ColumnViewColumn::builder().title(title).resizable(true).expand(expand).sorter(&sorter).build();
            if width > 0 {
                c.set_fixed_width(width);
            }
            details.append_column(&c);
            c
        };
        let by_info = |f: fn(&gio::FileInfo, &gio::FileInfo) -> std::cmp::Ordering| {
            gtk::CustomSorter::new(move |a, b| f(a.downcast_ref().expect("info"), b.downcast_ref().expect("info")).into())
        };
        let cols = vec![
            col("Name", by_info(|a, b| glib::FilenameCollationKey::from(a.display_name().as_str()).cmp(&glib::FilenameCollationKey::from(b.display_name().as_str()))), true, 0),
            col("Date modified", by_info(|a, b| a.attribute_uint64("time::modified").cmp(&b.attribute_uint64("time::modified"))), false, 170),
            col("Type", by_info(|a, b| a.content_type().cmp(&b.content_type())), false, 170),
            col("Size", by_info(|a, b| a.size().cmp(&b.size())), false, 100),
            col("Original location", by_info(|a, b| a.attribute_byte_string("trash::orig-path").cmp(&b.attribute_byte_string("trash::orig-path"))), false, 220),
            col("Date deleted", by_info(|a, b| a.attribute_string("trash::deletion-date").cmp(&b.attribute_string("trash::deletion-date"))), false, 170),
        ];
        let icons = gtk::GridView::builder().model(&sel).max_columns(64).enable_rubberband(true).build();
        icons.add_css_class("icons");
        let views = gtk::Stack::new();
        let scroll = |w: &gtk::Widget| gtk::ScrolledWindow::builder().child(w).vexpand(true).hexpand(true).build();
        views.add_named(&scroll(details.upcast_ref()), Some("details"));
        views.add_named(&scroll(icons.upcast_ref()), Some("icons"));
        let empty = ui::label("", &["dim"]);
        empty.set_halign(gtk::Align::Center);
        empty.set_valign(gtk::Align::Start);
        empty.set_margin_top(64);
        empty.set_can_target(false);
        let files = gtk::Overlay::builder().child(&views).build();
        files.add_overlay(&empty);

        let home = ui::vbox(8);
        let pc_page = ui::vbox(8);
        for b in [&home, &pc_page] {
            b.set_margin_start(24);
            b.set_margin_end(24);
            b.set_margin_top(12);
            b.set_margin_bottom(24);
        }
        let content = gtk::Stack::builder().hexpand(true).vexpand(true).build();
        content.add_css_class("files-area");
        content.add_named(&scroll(home.upcast_ref()), Some("home"));
        content.add_named(&scroll(pc_page.upcast_ref()), Some("pc"));
        content.add_named(&files, Some("files"));

        let preview = ui::vbox(12);
        preview.add_css_class("preview");
        let preview_scroll = gtk::ScrolledWindow::builder().hscrollbar_policy(gtk::PolicyType::Never).width_request(300).hexpand(false).child(&preview).build();
        let body = ui::hbox(8);
        body.append(&side_scroll);
        body.append(&content);
        body.append(&preview_scroll);

        let status = ui::label("", &["sub"]);
        status.set_hexpand(true);
        let statusbar = ui::hbox(4);
        statusbar.add_css_class("statusbar");
        statusbar.append(&status);
        for (icon, tip, v) in [("view_list", "Details (Ctrl+Shift+6)", "details"), ("grid_view", "Large icons (Ctrl+Shift+2)", "large")] {
            let t = gtk::ToggleButton::builder().label(icon).tooltip_text(tip).action_name("win.view").action_target(&v.to_variant()).build();
            t.add_css_class("icon");
            t.add_css_class("flat");
            statusbar.append(&t);
        }

        let page = ui::vbox(8);
        page.add_css_class("tabpage");
        page.append(&toolbar);
        page.append(&cmd);
        page.append(&body);
        page.append(&statusbar);
        let menu = gtk::PopoverMenu::builder().has_arrow(false).halign(gtk::Align::Start).build();
        menu.set_parent(&page);

        let t = Rc::new(Tab {
            page,
            win: Rc::downgrade(win),
            loc: RefCell::new(Loc::Home),
            back: RefCell::new(Vec::new()),
            fwd: RefCell::new(Vec::new()),
            crumbs,
            crumb_scroll,
            addr,
            address,
            search,
            content,
            home,
            pc: pc_page,
            sidebar,
            dir,
            found,
            filter,
            filtered,
            sort,
            sel,
            details,
            cols,
            icons,
            views,
            empty,
            preview,
            preview_scroll,
            status,
            menu,
            searching: RefCell::new(None),
            query: RefCell::new(String::new()),
            pending: RefCell::new(Vec::new()),
            pending_rename: Cell::new(false),
            watch: RefCell::new(None),
            listed,
            fresh,
            typed: RefCell::new((String::new(), 0)),
        });
        TABS.with_borrow_mut(|v| v.push(Rc::downgrade(&t)));
        t.wire(&crumb_box, &files);
        t.apply_prefs();
        t.build_sidebar();
        t.go(loc, false);
        t
    }

    fn win(&self) -> Option<Rc<Win>> {
        self.win.upgrade()
    }

    fn window(&self) -> Option<gtk::Window> {
        self.page.root().and_downcast()
    }

    fn ops(&self) -> Option<Rc<ops::Ops>> {
        self.win().map(|w| w.ops.clone())
    }

    fn toast(&self, text: &str) {
        if let Some(o) = self.ops() {
            o.toast(text);
        }
    }

    /// Files dropped into the folder shown (its background, or its tab's head); false where there's no folder (Home, This PC)
    pub fn drop_here(self: &Rc<Self>, files: Vec<gio::File>, state: gdk::ModifierType) -> bool {
        let Some(dest) = self.loc.borrow().file().cloned() else { return false };
        self.dropped(files, dest, state);
        true
    }

    /// Both views' box selection on or off (off takes its drag gesture away, even mid-press)
    fn rubberband(&self, on: bool) {
        self.details.set_enable_rubberband(on);
        self.icons.set_enable_rubberband(on);
    }

    /// Every handler and the views' item factories
    fn wire(self: &Rc<Self>, crumb_box: &gtk::Box, files: &gtk::Overlay) {
        // The address: a click beside the breadcrumbs to type
        let click = gtk::GestureClick::new();
        click.connect_released(glib::clone!(#[weak(rename_to = t)] self, move |_, _, _, _| t.edit_address()));
        crumb_box.add_controller(click);
        self.address.connect_activate(glib::clone!(#[weak(rename_to = t)] self, move |e| {
            let text = e.text().to_string();
            t.addr.set_visible_child_name("crumbs");
            t.go_typed(&text);
        }));
        let focus = gtk::EventControllerFocus::new();
        focus.connect_leave(glib::clone!(#[weak(rename_to = t)] self, move |_| t.addr.set_visible_child_name("crumbs")));
        self.address.add_controller(focus);
        let esc = gtk::EventControllerKey::new();
        esc.connect_key_pressed(glib::clone!(#[weak(rename_to = t)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, _| {
            if k == gdk::Key::Escape {
                t.addr.set_visible_child_name("crumbs");
                t.focus_files();
                return glib::Propagation::Stop;
            }
            glib::Propagation::Proceed
        }));
        self.address.add_controller(esc);

        self.search.connect_search_changed(glib::clone!(#[weak(rename_to = t)] self, move |s| t.find(s.text().to_string())));
        self.search.connect_stop_search(glib::clone!(#[weak(rename_to = t)] self, move |s| {
            s.set_text("");
            t.focus_files();
        }));

        // The model's changes: the status, the empty folder's words, files to pick
        self.sel.connect_selection_changed(glib::clone!(#[weak(rename_to = t)] self, move |_, _, _| {
            t.update_status();
            t.update_preview();
            if let Some(w) = t.win() {
                w.sync();
            }
        }));
        self.sort.connect_items_changed(glib::clone!(#[weak(rename_to = t)] self, move |_, _, _, _| {
            t.update_status();
            t.pick_pending();
            // (a picked item gone emits no selection-changed: the actions follow here too)
            if let Some(w) = t.win() {
                w.sync();
            }
        }));
        self.dir.connect_loading_notify(glib::clone!(#[weak(rename_to = t)] self, move |_| t.update_status()));
        self.dir.connect_error_notify(glib::clone!(#[weak(rename_to = t)] self, move |_| t.update_status()));
        if let Some(s) = self.details.sorter() {
            s.connect_changed(glib::clone!(#[weak(rename_to = t)] self, move |_, _| t.sort_changed()));
        }

        self.details.connect_activate(glib::clone!(#[weak(rename_to = t)] self, move |_, pos| t.activate(pos)));
        self.icons.connect_activate(glib::clone!(#[weak(rename_to = t)] self, move |_, pos| t.activate(pos)));

        // Factories: Details' columns, the icons
        for (n, c) in self.cols.iter().enumerate() {
            let f = gtk::SignalListItemFactory::new();
            f.connect_setup(glib::clone!(#[weak(rename_to = t)] self, move |_, o| {
                let li = o.downcast_ref::<gtk::ListItem>().expect("list item");
                let w: gtk::Widget = if n == 0 {
                    let b = ui::hbox(10);
                    b.append(&gtk::Image::builder().pixel_size(20).build());
                    let l = ui::label("", &[]);
                    l.set_ellipsize(gtk::pango::EllipsizeMode::End);
                    b.append(&l);
                    b.upcast()
                } else {
                    let l = ui::label("", &["dim"]);
                    l.set_ellipsize(gtk::pango::EllipsizeMode::End);
                    if n == 3 {
                        l.set_xalign(1.0);
                    }
                    l.upcast()
                };
                t.cell(li, &w);
                li.set_child(Some(&w));
            }));
            f.connect_bind(move |_, o| {
                let li = o.downcast_ref::<gtk::ListItem>().expect("list item");
                let (Some(i), Some(w)) = (li.item().and_downcast::<gio::FileInfo>(), li.child()) else { return };
                let label = |w: &gtk::Widget, s: &str| {
                    if let Some(l) = w.downcast_ref::<gtk::Label>() {
                        l.set_text(s);
                    }
                };
                match n {
                    0 => {
                        if let Some(img) = w.first_child().and_downcast::<gtk::Image>()
                            && let Some(ic) = i.icon()
                        {
                            img.set_from_gicon(&ic);
                        }
                        if let Some(l) = w.last_child() {
                            label(&l, &shown_name(&i, prefs().extensions));
                        }
                        w.set_opacity(if i.is_hidden() { 0.6 } else { 1.0 });
                    }
                    1 => label(&w, &date_text(i.attribute_uint64("time::modified"))),
                    2 => label(&w, &kind_text(&i)),
                    3 => label(&w, &if info_is_dir(&i) { String::new() } else { ui::size(i.size().max(0) as u64) }),
                    4 => {
                        let p = match i.attribute_byte_string("trash::orig-path") {
                            Some(p) => PathBuf::from(p.as_str()).parent().map(|p| p.display().to_string()).unwrap_or_default(),
                            None => file_of(&i).and_then(|f| f.parent()).map(|p| p.parse_name().to_string()).unwrap_or_default(),
                        };
                        label(&w, &p);
                    }
                    _ => {
                        let d = i
                            .attribute_string("trash::deletion-date")
                            .and_then(|s| glib::DateTime::from_iso8601(&s, Some(&glib::TimeZone::local())).ok())
                            .and_then(|d| d.format("%x %H:%M").ok())
                            .map(|s| s.to_string())
                            .unwrap_or_default();
                        label(&w, &d);
                    }
                }
            });
            c.set_factory(Some(&f));
        }
        self.icons.set_factory(Some(&self.icon_factory()));

        // The view's own keys (the address and search boxes keep theirs): clipboard, delete, back, type to find
        let keys = gtk::ShortcutController::new();
        keys.set_scope(gtk::ShortcutScope::Local);
        for (trigger, action) in [
            ("<Control>c", "win.copy"),
            ("<Control>x", "win.cut"),
            ("<Control>v", "win.paste"),
            ("<Control>z", "win.undo"),
            ("<Control>y", "win.redo"),
            ("<Control><Shift>z", "win.redo"),
            ("Delete", "win.delete"),
            ("KP_Delete", "win.delete"),
            ("<Shift>Delete", "win.delete-forever"),
            ("BackSpace", "win.back"),
            ("<Control>a", "win.select-all"),
            ("Menu", "win.menu"),
            ("<Shift>F10", "win.menu"),
        ] {
            keys.add_shortcut(gtk::Shortcut::new(gtk::ShortcutTrigger::parse_string(trigger), Some(gtk::NamedAction::new(action))));
        }
        files.add_controller(keys);
        let typing = gtk::EventControllerKey::new();
        typing.connect_key_pressed(glib::clone!(#[weak(rename_to = t)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            if m.intersects(gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::ALT_MASK | gdk::ModifierType::SUPER_MASK) {
                return glib::Propagation::Proceed;
            }
            match k.to_unicode().filter(|c| !c.is_control()) {
                Some(c) if !(c == ' ' && t.typed.borrow().0.is_empty()) => {
                    t.type_ahead(c);
                    glib::Propagation::Stop
                }
                _ => glib::Propagation::Proceed,
            }
        }));
        files.add_controller(typing);

        // The background: its menu on a right-click; files dropped into the folder
        let right = gtk::GestureClick::builder().button(3).build();
        right.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, move |g, _, x, y| {
            if let Some(w) = g.widget() {
                t.sel.unselect_all();
                t.popup_menu(&w, x, y, false);
            }
        }));
        files.add_controller(right);
        let drop = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY | gdk::DragAction::MOVE);
        drop.connect_drop(glib::clone!(#[weak(rename_to = t)] self, #[upgrade_or] false, move |d, v, _, _| {
            v.get::<gdk::FileList>().is_ok_and(|l| t.drop_here(l.files(), d.current_event_state()))
        }));
        files.add_controller(drop);
        // The box selection from the background only: each press turns it back on, a press on an item (cell) off,
        // or it starts beside a file's own drag (Hyprland)
        let press = gtk::EventControllerLegacy::new();
        press.set_propagation_phase(gtk::PropagationPhase::Capture);
        press.connect_event(glib::clone!(#[weak(rename_to = t)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, e| {
            if e.event_type() == gdk::EventType::ButtonPress {
                t.rubberband(true);
            }
            glib::Propagation::Proceed
        }));
        files.add_controller(press);
        // (the mouse's back and forward buttons)
        let side = gtk::GestureClick::builder().button(0).build();
        side.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, move |g, _, _, _| match g.current_button() {
            8 => t.back(),
            9 => t.forward(),
            _ => {}
        }));
        self.page.add_controller(side);

        // Drives coming and going: the side bar and This PC follow
        let vm = gio::VolumeMonitor::get();
        let redo = glib::clone!(#[weak(rename_to = t)] self, move || {
            t.build_sidebar();
            if matches!(*t.loc.borrow(), Loc::Pc) {
                t.build_pc();
            }
        });
        let r = redo.clone();
        vm.connect_mount_added(move |_, _| r());
        let r = redo.clone();
        vm.connect_mount_removed(move |_, _| r());
        let r = redo.clone();
        vm.connect_volume_added(move |_, _| r());
        vm.connect_volume_removed(move |_, _| redo());
    }

    /// Each cell's own handlers: its item picked on a right-click and its menu shown, a folder opened in a new tab
    /// on a middle click, dragged away, and (a folder's) files dropped into it
    fn cell(self: &Rc<Self>, li: &gtk::ListItem, w: &impl IsA<gtk::Widget>) {
        let li = li.downgrade();
        let right = gtk::GestureClick::builder().button(3).build();
        right.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, #[strong] li, move |g, _, x, y| {
            g.set_state(gtk::EventSequenceState::Claimed);
            let Some(li) = li.upgrade() else { return };
            let pos = li.position();
            if !t.sel.is_selected(pos) {
                t.sel.select_item(pos, true);
            }
            if let Some(w) = g.widget() {
                t.popup_menu(&w, x, y, true);
            }
        }));
        w.add_controller(right);
        let middle = gtk::GestureClick::builder().button(2).build();
        middle.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, #[strong] li, move |_, _, _, _| {
            if let Some(i) = li.upgrade().and_then(|l| l.item()).and_downcast::<gio::FileInfo>()
                && info_is_dir(&i)
                && let (Some(f), Some(w)) = (file_of(&i), t.win())
            {
                w.add_tab(Loc::Dir(f), false);
            }
        }));
        w.add_controller(middle);
        // (a press on an item drags it, never a box selection: see wire)
        let left = gtk::GestureClick::builder().button(1).build();
        left.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, move |_, _, _, _| t.rubberband(false)));
        w.add_controller(left);
        let drag = gtk::DragSource::builder().actions(gdk::DragAction::COPY | gdk::DragAction::MOVE).build();
        drag.connect_prepare(glib::clone!(#[weak(rename_to = t)] self, #[strong] li, #[upgrade_or] None, move |_, _, _| {
            let pos = li.upgrade()?.position();
            let files = if t.sel.is_selected(pos) { t.selected_files() } else { t.file_at(pos).into_iter().collect() };
            (!files.is_empty()).then(|| gdk::ContentProvider::for_value(&gdk::FileList::from_array(&files).to_value()))
        }));
        drag.connect_drag_begin(|d, _| {
            if let Some(w) = d.widget() {
                d.set_icon(Some(&gtk::WidgetPaintable::new(Some(&w))), 0, 0);
            }
        });
        w.add_controller(drag);
        let drop = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY | gdk::DragAction::MOVE);
        drop.connect_accept(glib::clone!(#[strong] li, move |_, d| {
            d.formats().contains_type(gdk::FileList::static_type())
                && li.upgrade().and_then(|l| l.item()).and_downcast::<gio::FileInfo>().is_some_and(|i| info_is_dir(&i))
        }));
        drop.connect_drop(glib::clone!(#[weak(rename_to = t)] self, #[strong] li, #[upgrade_or] false, move |d, v, _, _| {
            let Some(dest) = li.upgrade().and_then(|l| l.item()).and_downcast::<gio::FileInfo>().and_then(|i| file_of(&i)) else { return false };
            let Ok(list) = v.get::<gdk::FileList>() else { return false };
            t.dropped(list.files(), dest, d.current_event_state());
            true
        }));
        w.add_controller(drop);
    }

    fn icon_factory(self: &Rc<Self>) -> gtk::SignalListItemFactory {
        let f = gtk::SignalListItemFactory::new();
        f.connect_setup(glib::clone!(#[weak(rename_to = t)] self, move |_, o| {
            let li = o.downcast_ref::<gtk::ListItem>().expect("list item");
            let s = if prefs().view == "large" { 96 } else { 48 };
            let b = ui::vbox(6);
            b.add_css_class("tile");
            let pic = gtk::Picture::builder().can_shrink(true).content_fit(gtk::ContentFit::Contain).width_request(s).height_request(s).halign(gtk::Align::Center).build();
            b.append(&pic);
            let l = gtk::Label::builder()
                .wrap(true)
                .wrap_mode(gtk::pango::WrapMode::WordChar)
                .lines(2)
                .ellipsize(gtk::pango::EllipsizeMode::End)
                .justify(gtk::Justification::Center)
                .max_width_chars(if s > 48 { 14 } else { 11 })
                .width_chars(if s > 48 { 14 } else { 11 })
                .build();
            b.append(&l);
            t.cell(li, &b);
            li.set_child(Some(&b));
        }));
        f.connect_bind(|_, o| {
            let li = o.downcast_ref::<gtk::ListItem>().expect("list item");
            let (Some(i), Some(b)) = (li.item().and_downcast::<gio::FileInfo>(), li.child()) else { return };
            let (Some(pic), Some(l)) = (b.first_child().and_downcast::<gtk::Picture>(), b.last_child().and_downcast::<gtk::Label>()) else { return };
            l.set_text(&shown_name(&i, prefs().extensions));
            b.set_opacity(if i.is_hidden() { 0.6 } else { 1.0 });
            let s = pic.width_request();
            if let Some(ic) = i.icon() {
                let theme = gtk::IconTheme::for_display(&pic.display());
                pic.set_paintable(Some(&theme.lookup_by_gicon(&ic, s, pic.scale_factor(), gtk::TextDirection::None, gtk::IconLookupFlags::empty())));
            }
            if let Some(f) = file_of(&i) {
                thumbs::show(&pic, &i, &f.uri());
            }
        });
        f
    }

    /// The settings as they are now: hidden files, the view, the sort, the details pane
    pub fn apply_prefs(self: &Rc<Self>) {
        let p = prefs();
        self.filter.changed(gtk::FilterChange::Different);
        let icons = p.view != "details";
        let size_changed = icons && self.views.visible_child_name().as_deref() == Some("icons");
        self.views.set_visible_child_name(if icons { "icons" } else { "details" });
        if icons || size_changed {
            // (a new factory: every tile made again at the new size)
            self.icons.set_factory(Some(&self.icon_factory()));
        }
        let n = self.sel.n_items();
        self.sel.items_changed(0, n, n);
        let col = match p.sort.as_str() {
            "modified" => 1,
            "type" => 2,
            "size" => 3,
            _ => 0,
        };
        let order = if p.desc { gtk::SortType::Descending } else { gtk::SortType::Ascending };
        let now = self.details.sorter().and_downcast::<gtk::ColumnViewSorter>();
        if now.as_ref().and_then(|s| s.primary_sort_column()).as_ref() != Some(&self.cols[col]) || now.map(|s| s.primary_sort_order()) != Some(order) {
            self.details.sort_by_column(Some(&self.cols[col]), order);
        }
        self.preview_scroll.set_visible(p.preview);
        self.update_preview();
    }

    /// The columns' headers clicked: the sort kept
    fn sort_changed(&self) {
        let Some(s) = self.details.sorter().and_downcast::<gtk::ColumnViewSorter>() else { return };
        let Some(c) = s.primary_sort_column() else { return };
        let key = match self.cols.iter().position(|x| *x == c) {
            Some(1) => "modified",
            Some(2) => "type",
            Some(3) => "size",
            _ => "name",
        };
        let desc = s.primary_sort_order() == gtk::SortType::Descending;
        let p = prefs();
        if p.sort != key || p.desc != desc {
            PREFS.with_borrow_mut(|p| {
                p.sort = key.into();
                p.desc = desc;
                p.save();
            });
            if let Some(w) = self.win() {
                w.sync();
            }
        }
    }

    pub fn focus_files(&self) {
        if self.content.visible_child_name().as_deref() == Some("files") {
            if self.views.visible_child_name().as_deref() == Some("icons") {
                self.icons.grab_focus();
            } else {
                self.details.grab_focus();
            }
        }
    }

    pub fn edit_address(&self) {
        let text = match &*self.loc.borrow() {
            Loc::Home => "Home".to_string(),
            Loc::Pc => "This PC".to_string(),
            Loc::Dir(f) => f.parse_name().to_string(),
        };
        self.address.set_text(&text);
        self.addr.set_visible_child_name("edit");
        self.address.grab_focus();
    }

    fn go_typed(self: &Rc<Self>, text: &str) {
        let home = glib::home_dir().to_string_lossy().into_owned();
        let here = self.loc.borrow().file().and_then(|f| f.path()).map(|p| p.to_string_lossy().into_owned());
        match names::typed(text, &home, here.as_deref()) {
            names::Typed::Home => self.go(Loc::Home, true),
            names::Typed::ThisPc => self.go(Loc::Pc, true),
            names::Typed::Place(p) => self.go(Loc::Dir(gio::File::for_commandline_arg(&p)), true),
        }
    }

    /// Somewhere else: a folder checked first (mounted if it needs to be, a file opened in its app instead)
    pub fn go(self: &Rc<Self>, loc: Loc, record: bool) {
        let Loc::Dir(f) = &loc else {
            self.show(loc, record);
            return;
        };
        let (t, f) = (self.clone(), f.clone());
        glib::spawn_future_local(async move {
            let mut r = f.query_info_future("standard::type", gio::FileQueryInfoFlags::NONE, glib::Priority::DEFAULT).await;
            if let Err(e) = &r
                && e.matches(gio::IOErrorEnum::NotMounted)
            {
                let op = gtk::MountOperation::new(t.window().as_ref());
                if let Err(e) = f.mount_enclosing_volume_future(gio::MountMountFlags::NONE, Some(&op)).await {
                    t.toast(&format!("Couldn't open {}: {}", f.parse_name(), e.message()));
                    return;
                }
                r = f.query_info_future("standard::type", gio::FileQueryInfoFlags::NONE, glib::Priority::DEFAULT).await;
            }
            match r {
                Ok(i) if i.file_type() != gio::FileType::Directory => t.launch(&[f]),
                Ok(_) => t.show(Loc::Dir(f), record),
                Err(e) => t.toast(&format!("Can't find “{}”: {}", f.parse_name(), e.message())),
            }
        });
    }

    fn show(self: &Rc<Self>, loc: Loc, record: bool) {
        self.stop_search();
        if !self.search.text().is_empty() {
            self.query.replace(String::new());
            self.search.set_text("");
        }
        if record && !self.loc.borrow().same(&loc) {
            self.back.borrow_mut().push(self.loc.borrow().clone());
            self.fwd.borrow_mut().clear();
        }
        self.loc.replace(loc.clone());
        self.addr.set_visible_child_name("crumbs");
        self.filtered.set_model(Some(&self.listed));
        match &loc {
            Loc::Home => {
                self.content.set_visible_child_name("home");
                self.build_home();
            }
            Loc::Pc => {
                self.content.set_visible_child_name("pc");
                self.build_pc();
            }
            Loc::Dir(f) => {
                self.sel.unselect_all();
                self.dir.set_file(Some(f));
                self.watch(f);
                self.content.set_visible_child_name("files");
                let trash = is_trash(f);
                self.cols[4].set_title(Some("Original location"));
                self.cols[4].set_visible(trash);
                self.cols[5].set_visible(trash);
                self.focus_files();
            }
        }
        let (name, _) = title_of(&loc);
        self.search.set_placeholder_text(Some(&format!("Search {name}")));
        self.build_crumbs();
        self.mark_sidebar();
        self.update_status();
        if let Some(w) = self.win() {
            w.tab_changed(self);
        }
    }

    pub fn back(self: &Rc<Self>) {
        let Some(l) = self.back.borrow_mut().pop() else { return };
        self.fwd.borrow_mut().push(self.loc.borrow().clone());
        self.go(l, false);
    }

    pub fn forward(self: &Rc<Self>) {
        let Some(l) = self.fwd.borrow_mut().pop() else { return };
        self.back.borrow_mut().push(self.loc.borrow().clone());
        self.go(l, false);
    }

    pub fn up(self: &Rc<Self>) {
        let parent = match &*self.loc.borrow() {
            Loc::Dir(f) => match f.parent() {
                Some(p) => Loc::Dir(p),
                None => Loc::Pc,
            },
            _ => Loc::Home,
        };
        self.go(parent, true);
    }

    pub fn can_back(&self) -> bool {
        !self.back.borrow().is_empty()
    }
    pub fn can_forward(&self) -> bool {
        !self.fwd.borrow().is_empty()
    }

    /// GtkDirectoryList sees files come and go, not change: a file written to (a download done, an archive made)
    /// has its row read again once the writing's over
    fn watch(self: &Rc<Self>, dir: &gio::File) {
        self.fresh.borrow_mut().clear();
        let m = dir.monitor_directory(gio::FileMonitorFlags::NONE, gio::Cancellable::NONE).ok();
        if let Some(m) = &m {
            m.connect_changed(glib::clone!(#[weak(rename_to = t)] self, move |_, f, _, e| {
                if !matches!(e, gio::FileMonitorEvent::ChangesDoneHint | gio::FileMonitorEvent::AttributeChanged) {
                    // (come or gone: the directory list's own info is the fresh one)
                    t.fresh.borrow_mut().remove(f.uri().as_str());
                    return;
                }
                let f = f.clone();
                glib::spawn_future_local(async move {
                    let Ok(new) = f.query_info_future(ATTRS, gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS, glib::Priority::DEFAULT).await else { return };
                    let at = |m: &gio::ListModel| (0..m.n_items()).find(|&i| m.item(i).and_downcast::<gio::FileInfo>().and_then(|i| file_of(&i)).is_some_and(|g| g.equal(&f)));
                    let Some(pos) = at(t.dir.upcast_ref()) else { return };
                    let picked = at(t.sel.upcast_ref()).is_some_and(|i| t.sel.is_selected(i));
                    new.set_attribute_object("standard::file", &f);
                    t.fresh.borrow_mut().insert(f.uri().to_string(), new);
                    // (the map model drops its item there and maps it again: the new info, a row bound anew)
                    t.dir.items_changed(pos, 1, 1);
                    if picked && let Some(i) = at(t.sel.upcast_ref()) {
                        t.sel.select_item(i, false);
                    }
                });
            }));
        }
        self.watch.replace(m);
    }

    pub fn refresh(self: &Rc<Self>) {
        let loc = self.loc.borrow().clone();
        if let Loc::Dir(f) = &loc {
            self.dir.set_file(gio::File::NONE);
            self.dir.set_file(Some(f));
        }
        self.show(loc, false);
    }

    fn build_crumbs(self: &Rc<Self>) {
        ui::clear(&self.crumbs);
        let home = glib::home_dir().to_string_lossy().into_owned();
        let loc = self.loc.borrow().clone();
        let parts: Vec<(String, Loc)> = match &loc {
            Loc::Home => vec![("Home".into(), Loc::Home)],
            Loc::Pc => vec![("This PC".into(), Loc::Pc)],
            Loc::Dir(f) => match f.path() {
                Some(p) => names::crumbs(&p.to_string_lossy(), &home).into_iter().map(|(n, p)| (n, Loc::Dir(gio::File::for_path(p)))).collect(),
                None => vec![(title_of(&loc).0, loc.clone())],
            },
        };
        let (_, icon) = title_of(&loc);
        let i = ui::icon(icon);
        i.add_css_class("dim");
        self.crumbs.append(&i);
        for (n, (name, at)) in parts.into_iter().enumerate() {
            if n > 0 {
                let s = ui::icon("chevron_right");
                s.add_css_class("sep");
                self.crumbs.append(&s);
            }
            let b = ui::button(&name, &["flat", "crumb"]);
            b.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, #[strong] at, move |_| t.go(at.clone(), true)));
            let drop = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY | gdk::DragAction::MOVE);
            drop.connect_drop(glib::clone!(#[weak(rename_to = t)] self, #[strong] at, #[upgrade_or] false, move |d, v, _, _| {
                let (Ok(list), Loc::Dir(dest)) = (v.get::<gdk::FileList>(), at.clone()) else { return false };
                t.dropped(list.files(), dest, d.current_event_state());
                true
            }));
            b.add_controller(drop);
            self.crumbs.append(&b);
        }
        // (the end of a long path shown)
        let adj = self.crumb_scroll.hadjustment();
        glib::idle_add_local_once(move || adj.set_value(adj.upper()));
    }

    fn side_item(self: &Rc<Self>, icon: &str, name: &str, loc: Loc, pinned: bool) -> gtk::Button {
        let r = ui::hbox(12);
        r.append(&ui::icon(icon));
        let l = ui::label(name, &[]);
        l.set_ellipsize(gtk::pango::EllipsizeMode::End);
        l.set_hexpand(true);
        r.append(&l);
        if pinned {
            let p = ui::icon("keep");
            p.add_css_class("pin");
            r.append(&p);
        }
        let b = gtk::Button::builder().child(&r).tooltip_text(name).build();
        b.add_css_class("item");
        b.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, #[strong] loc, move |_| t.go(loc.clone(), true)));
        let middle = gtk::GestureClick::builder().button(2).build();
        middle.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, #[strong] loc, move |_, _, _, _| {
            if let Some(w) = t.win() {
                w.add_tab(loc.clone(), false);
            }
        }));
        b.add_controller(middle);
        if let Loc::Dir(f) = &loc {
            let uri = f.uri().to_string();
            let right = gtk::GestureClick::builder().button(3).build();
            right.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, #[strong] uri, move |g, _, x, y| {
                let m = gio::Menu::new();
                item_with(&m, "Open in new tab", "win.open-uri-tab", &uri);
                if places::is_pinned(&gio::File::for_uri(&uri)) {
                    item_with(&m, "Unpin from Quick access", "win.unpin-uri", &uri);
                } else if uri.starts_with("file://") {
                    item_with(&m, "Pin to Quick access", "win.pin-uri", &uri);
                }
                if uri == "trash:///" {
                    item(&m, "Empty Recycle Bin", "win.empty-trash", None);
                }
                if let Some(w) = g.widget() {
                    t.show_menu(&m, &w, x, y);
                }
            }));
            b.add_controller(right);
            let drop = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY | gdk::DragAction::MOVE);
            let dest = f.clone();
            drop.connect_drop(glib::clone!(#[weak(rename_to = t)] self, #[upgrade_or] false, move |d, v, _, _| {
                let Ok(list) = v.get::<gdk::FileList>() else { return false };
                t.dropped(list.files(), dest.clone(), d.current_event_state());
                true
            }));
            b.add_controller(drop);
        }
        // (where the tab is, picked out: marked by its loc in the button's name)
        b.set_widget_name(&loc_key(&loc));
        b
    }

    pub fn build_sidebar(self: &Rc<Self>) {
        ui::clear(&self.sidebar);
        self.sidebar.append(&self.side_item("home", "Home", Loc::Home, false));
        self.sidebar.append(&gtk::Separator::new(gtk::Orientation::Horizontal));
        for (name, icon, f) in places::folders() {
            self.sidebar.append(&self.side_item(icon, &name, Loc::Dir(f), false));
        }
        for (name, f) in places::pinned() {
            self.sidebar.append(&self.side_item("folder", &name, Loc::Dir(f), true));
        }
        self.sidebar.append(&gtk::Separator::new(gtk::Orientation::Horizontal));
        self.sidebar.append(&self.side_item("computer", "This PC", Loc::Pc, false));
        for d in places::drives() {
            let b = match &d.root {
                Some(r) => self.side_item(d.icon, &d.name, Loc::Dir(r.clone()), false),
                None => {
                    let b = self.side_item(d.icon, &d.name, Loc::Pc, false);
                    b.set_action_name(None);
                    b
                }
            };
            b.add_css_class("drive");
            if d.root.is_none() || d.can_eject() {
                self.wire_drive(&b, d);
            }
            self.sidebar.append(&b);
        }
        self.sidebar.append(&gtk::Separator::new(gtk::Orientation::Horizontal));
        self.sidebar.append(&self.side_item("delete", "Recycle Bin", Loc::Dir(gio::File::for_uri("trash:///")), false));
        self.mark_sidebar();
    }

    /// A drive's button: mounted on a click if it isn't yet; an eject button if it can be
    fn wire_drive(self: &Rc<Self>, b: &gtk::Button, d: places::Drive) {
        let d = Rc::new(d);
        if d.root.is_none() {
            b.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, #[strong] d, move |_| t.mount(&d)));
        }
        if d.can_eject()
            && let Some(row) = b.child().and_downcast::<gtk::Box>()
        {
            let e = ui::icon_button("eject", "Eject (safely remove)");
            e.add_css_class("flat");
            e.add_css_class("small");
            e.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, #[strong] d, move |_| t.eject(&d)));
            row.append(&e);
        }
    }

    fn mount(self: &Rc<Self>, d: &places::Drive) {
        let Some(v) = d.volume.clone() else { return };
        let t = self.clone();
        glib::spawn_future_local(async move {
            let op = gtk::MountOperation::new(t.window().as_ref());
            match v.mount_future(gio::MountMountFlags::NONE, Some(&op)).await {
                Ok(()) => {
                    if let Some(m) = v.get_mount() {
                        t.go(Loc::Dir(m.root()), true);
                    }
                }
                Err(e) => t.toast(&format!("Couldn't open {}: {}", v.name(), e.message())),
            }
        });
    }

    fn eject(self: &Rc<Self>, d: &places::Drive) {
        let Some(m) = d.mount.clone() else { return };
        // (a tab inside it moves out first, or the drive's busy)
        for t in all_tabs() {
            if t.loc.borrow().file().is_some_and(|f| f.has_prefix(&m.root()) || f.equal(&m.root())) {
                t.go(Loc::Pc, true);
            }
        }
        let t = self.clone();
        glib::spawn_future_local(async move {
            let op = gtk::MountOperation::new(t.window().as_ref());
            let r = if m.can_eject() {
                m.eject_with_operation_future(gio::MountUnmountFlags::NONE, Some(&op)).await
            } else {
                m.unmount_with_operation_future(gio::MountUnmountFlags::NONE, Some(&op)).await
            };
            match r {
                Ok(()) => t.toast(&format!("{} can be removed safely", m.name())),
                Err(e) => t.toast(&format!("Couldn't eject {}: {}", m.name(), e.message())),
            }
        });
    }

    fn mark_sidebar(&self) {
        let key = loc_key(&self.loc.borrow());
        let mut c = self.sidebar.first_child();
        while let Some(w) = c {
            if w.widget_name() == key.as_str() {
                w.add_css_class("current");
            } else {
                w.remove_css_class("current");
            }
            c = w.next_sibling();
        }
    }

    /// A tile of Home or This PC: an icon, a name, a line under it, and what a click does
    fn tile(self: &Rc<Self>, icon: &str, name: &str, sub: &str, loc: Loc) -> gtk::Button {
        let r = ui::hbox(14);
        let i = ui::icon(icon);
        i.add_css_class("big");
        r.append(&i);
        r.append(&ui::words(name, sub));
        let b = gtk::Button::builder().child(&r).build();
        b.add_css_class("tile-button");
        b.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, #[strong] loc, move |_| t.go(loc.clone(), true)));
        let middle = gtk::GestureClick::builder().button(2).build();
        middle.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, #[strong] loc, move |_, _, _, _| {
            if let Some(w) = t.win() {
                w.add_tab(loc.clone(), false);
            }
        }));
        b.add_controller(middle);
        b
    }

    fn flow() -> gtk::FlowBox {
        gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).min_children_per_line(1).max_children_per_line(6).column_spacing(8).row_spacing(8).homogeneous(true).build()
    }

    pub fn build_home(self: &Rc<Self>) {
        ui::clear(&self.home);
        self.home.append(&ui::section("Quick access"));
        let quick = Self::flow();
        for (name, icon, f) in places::folders() {
            quick.append(&self.tile(icon, &name, "Stored locally", Loc::Dir(f)));
        }
        for (name, f) in places::pinned() {
            let sub = f.parent().map(|p| p.parse_name().to_string()).unwrap_or_default();
            quick.append(&self.tile("folder", &name, &sub, Loc::Dir(f)));
        }
        self.home.append(&quick);
        self.home.append(&ui::section("Recent"));
        let mut recent: Vec<gtk::RecentInfo> = gtk::RecentManager::default().items().into_iter().filter(|r| r.exists()).collect();
        recent.sort_by_key(|r| std::cmp::Reverse(r.modified().to_unix()));
        if recent.is_empty() {
            let l = ui::label("Files you open show here", &["dim"]);
            l.set_margin_start(8);
            self.home.append(&l);
        }
        let list = ui::vbox(2);
        for r in recent.into_iter().take(25) {
            let f = gio::File::for_uri(&r.uri());
            let row = ui::hbox(12);
            let img = gtk::Image::builder().pixel_size(24).build();
            img.set_from_gicon(&r.gicon().unwrap_or_else(|| gio::ThemedIcon::new("text-x-generic").upcast()));
            row.append(&img);
            let at = f.parent().map(|p| p.parse_name().to_string()).unwrap_or_default();
            row.append(&ui::words(&r.display_name(), &at));
            row.append(&ui::label(&date_text(r.modified().to_unix().max(0) as u64), &["dim"]));
            let b = gtk::Button::builder().child(&row).tooltip_text(f.parse_name().as_str()).build();
            b.add_css_class("item");
            b.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, #[strong] f, move |_| t.launch(std::slice::from_ref(&f))));
            let right = gtk::GestureClick::builder().button(3).build();
            right.connect_pressed(glib::clone!(#[weak(rename_to = t)] self, #[strong] f, move |g, _, x, y| {
                let m = gio::Menu::new();
                item_with(&m, "Open file location", "win.open-location-uri", &f.uri());
                if let Some(w) = g.widget() {
                    t.show_menu(&m, &w, x, y);
                }
            }));
            b.add_controller(right);
            list.append(&b);
        }
        self.home.append(&list);
    }

    pub fn build_pc(self: &Rc<Self>) {
        ui::clear(&self.pc);
        self.pc.append(&ui::section("Folders"));
        let folders = Self::flow();
        for (name, icon, f) in places::folders() {
            folders.append(&self.tile(icon, &name, "", Loc::Dir(f)));
        }
        self.pc.append(&folders);
        self.pc.append(&ui::section("Devices and drives"));
        let drives = Self::flow();
        drives.set_max_children_per_line(4);
        for d in places::drives() {
            let sub = if d.root.is_some() { "…" } else { "Click to open" };
            let b = match &d.root {
                Some(r) => self.tile(d.icon, &d.name, sub, Loc::Dir(r.clone())),
                None => {
                    let b = self.tile(d.icon, &d.name, sub, Loc::Pc);
                    let d2 = Rc::new(places::Drive { name: d.name.clone(), icon: d.icon, root: None, volume: d.volume.clone(), mount: None });
                    b.connect_clicked(glib::clone!(#[weak(rename_to = t)] self, move |_| t.mount(&d2)));
                    b
                }
            };
            // A mounted drive's bar: how full it is, and what's free
            if let (Some(root), Some(row)) = (d.root.clone(), b.child().and_downcast::<gtk::Box>())
                && let Some(words) = row.last_child().and_downcast::<gtk::Box>()
            {
                let bar = gtk::LevelBar::builder().min_value(0.0).max_value(1.0).build();
                bar.set_size_request(180, 6);
                words.insert_child_after(&bar, words.first_child().as_ref());
                glib::spawn_future_local(glib::clone!(#[weak] bar, #[weak] words, async move {
                    match places::usage(&root).await {
                        Some((size, free)) => {
                            bar.set_value(1.0 - free as f64 / size as f64);
                            if let Some(l) = words.last_child().and_downcast::<gtk::Label>() {
                                l.set_text(&format!("{} free of {}", ui::size(free), ui::size(size)));
                            }
                        }
                        None => bar.set_visible(false),
                    }
                }));
            }
            drives.append(&b);
        }
        self.pc.append(&drives);
    }

    // ---- The files ----

    fn info_at(&self, pos: u32) -> Option<gio::FileInfo> {
        self.sel.item(pos).and_downcast()
    }

    fn file_at(&self, pos: u32) -> Option<gio::File> {
        self.info_at(pos).and_then(|i| file_of(&i))
    }

    pub fn selected_infos(&self) -> Vec<gio::FileInfo> {
        if self.content.visible_child_name().as_deref() != Some("files") {
            return Vec::new();
        }
        (0..self.sel.n_items()).filter(|&i| self.sel.is_selected(i)).filter_map(|i| self.info_at(i)).collect()
    }

    pub fn selected_files(&self) -> Vec<gio::File> {
        self.selected_infos().iter().filter_map(file_of).collect()
    }

    /// Double-click or Enter: the picked ones opened (folders here, the first; the rest in new tabs), files in their apps
    fn activate(self: &Rc<Self>, pos: u32) {
        let infos = if self.sel.is_selected(pos) { self.selected_infos() } else { self.info_at(pos).into_iter().collect() };
        self.open_infos(&infos);
    }

    pub fn open_infos(self: &Rc<Self>, infos: &[gio::FileInfo]) {
        if self.loc.borrow().file().is_some_and(is_trash) {
            // (the Recycle Bin's items aren't opened: their properties, as Windows)
            if let Some(w) = self.window() {
                dialogs::properties(&w, infos.iter().filter_map(file_of).collect());
            }
            return;
        }
        let mut dirs = infos.iter().filter(|i| info_is_dir(i)).filter_map(file_of);
        let files: Vec<gio::File> = infos.iter().filter(|i| !info_is_dir(i)).filter_map(file_of).collect();
        if let Some(first) = dirs.next() {
            for d in dirs {
                if let Some(w) = self.win() {
                    w.add_tab(Loc::Dir(d), false);
                }
            }
            self.go(Loc::Dir(first), true);
        }
        self.launch(&files);
    }

    /// Files opened in their apps (none for the kind: Open with asked)
    pub fn launch(self: &Rc<Self>, files: &[gio::File]) {
        for f in files {
            let (t, f) = (self.clone(), f.clone());
            glib::spawn_future_local(async move {
                let ctx = t.page.display().app_launch_context();
                if gio::AppInfo::launch_default_for_uri_future(&f.uri(), Some(&ctx)).await.is_err()
                    && let Some(w) = t.window()
                {
                    dialogs::open_with(&w, vec![f]);
                }
            });
        }
    }

    /// Files dropped into `dest`: moved on the same drive, copied to another (Ctrl: copied, Shift: moved), to the
    /// Recycle Bin when it's there
    fn dropped(self: &Rc<Self>, files: Vec<gio::File>, dest: gio::File, state: gdk::ModifierType) {
        let Some(ops) = self.ops() else { return };
        if files.is_empty() || files.iter().any(|f| f.equal(&dest)) {
            return;
        }
        if is_trash(&dest) {
            glib::spawn_future_local(async move { ops.trash(files).await });
            return;
        }
        let fs = |f: &gio::File| f.query_info("id::filesystem", gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE).ok().and_then(|i| i.attribute_string("id::filesystem"));
        let mv = if state.contains(gdk::ModifierType::CONTROL_MASK) {
            false
        } else if state.contains(gdk::ModifierType::SHIFT_MASK) {
            true
        } else {
            fs(&files[0]).is_some() && fs(&files[0]) == fs(&dest)
        };
        let t = self.clone();
        glib::spawn_future_local(async move {
            let made = ops.transfer(files, dest, mv).await;
            t.select_later(made, false);
        });
    }

    /// Files picked once the folder lists them (they're made on disk, then the folder hears of them)
    pub fn select_later(self: &Rc<Self>, files: Vec<gio::File>, rename: bool) {
        self.pending.replace(files);
        self.pending_rename.set(rename);
        self.pick_pending();
        let w = Rc::downgrade(self);
        glib::timeout_add_local_once(std::time::Duration::from_secs(3), move || {
            if let Some(t) = w.upgrade() {
                t.pending.borrow_mut().clear();
            }
        });
    }

    fn pick_pending(self: &Rc<Self>) {
        if self.pending.borrow().is_empty() {
            return;
        }
        let want = self.pending.borrow().clone();
        let found: Vec<u32> = (0..self.sel.n_items()).filter(|&i| self.file_at(i).is_some_and(|f| want.iter().any(|w| w.equal(&f)))).collect();
        if found.len() < want.len() {
            return;
        }
        self.pending.borrow_mut().clear();
        self.sel.unselect_all();
        for &p in &found {
            self.sel.select_item(p, false);
        }
        if let Some(&first) = found.first() {
            self.scroll_to(first);
        }
        if self.pending_rename.replace(false) {
            let t = self.clone();
            glib::idle_add_local_once(move || t.rename());
        }
    }

    fn scroll_to(&self, pos: u32) {
        if self.views.visible_child_name().as_deref() == Some("icons") {
            self.icons.scroll_to(pos, gtk::ListScrollFlags::FOCUS, None);
        } else {
            self.details.scroll_to(pos, None::<&gtk::ColumnViewColumn>, gtk::ListScrollFlags::FOCUS, None);
        }
    }

    /// Typing in the files: the first whose name starts so picked (a second's pause starts again)
    fn type_ahead(&self, c: char) {
        let now = glib::monotonic_time();
        let prefix = {
            let mut t = self.typed.borrow_mut();
            if now - t.1 > 1_000_000 {
                t.0.clear();
            }
            t.0.extend(c.to_lowercase());
            t.1 = now;
            t.0.clone()
        };
        if let Some(p) = (0..self.sel.n_items()).find(|&i| self.info_at(i).is_some_and(|f| f.display_name().to_lowercase().starts_with(&prefix))) {
            self.sel.select_item(p, true);
            self.scroll_to(p);
        }
    }

    fn update_status(&self) {
        let n = self.sel.n_items();
        let loading = self.filtered.model().is_some_and(|m| m == *self.listed.upcast_ref::<gio::ListModel>()) && self.dir.is_loading();
        let picked = self.selected_infos();
        let mut s = names::items(n as usize);
        if !picked.is_empty() {
            s += &format!("    {} selected", names::items(picked.len()));
            if picked.iter().all(|i| !info_is_dir(i)) {
                s += &format!("  {}", ui::size(picked.iter().map(|i| i.size().max(0) as u64).sum()));
            }
        }
        if self.searching.borrow().is_some() {
            s = format!("{}    Searching…", names::items(n as usize));
        }
        match &*self.loc.borrow() {
            Loc::Home | Loc::Pc => s.clear(),
            _ => {}
        }
        self.status.set_text(&s);
        let empty = if n > 0 || loading {
            String::new()
        } else if let Some(e) = self.dir.error().filter(|_| self.query.borrow().is_empty()) {
            format!("Can't open this folder: {}", e.message())
        } else if !self.query.borrow().is_empty() {
            if self.searching.borrow().is_some() { "Searching…".into() } else { "No items match your search".into() }
        } else {
            "This folder is empty".into()
        };
        self.empty.set_text(&empty);
        self.empty.set_visible(!empty.is_empty());
    }

    // ---- Search ----

    /// The tab's gone: its search stopped, its menu let go of (it's parented to the page)
    pub fn dispose(&self) {
        self.stop_search();
        self.watch.take();
        self.menu.unparent();
    }

    /// "Open file location": its folder, it picked
    pub fn open_location(self: &Rc<Self>, f: gio::File) {
        let Some(dir) = f.parent() else { return };
        self.go(Loc::Dir(dir), true);
        self.select_later(vec![f], false);
    }

    fn stop_search(&self) {
        if let Some(s) = self.searching.take() {
            s.store(true, AO::Relaxed);
        }
    }

    /// The search box's words, found in this folder and every folder in it (a thread walks them; what it finds comes
    /// in every tenth of a second)
    fn find(self: &Rc<Self>, q: String) {
        self.stop_search();
        self.query.replace(q.trim().to_string());
        if q.trim().is_empty() {
            self.filtered.set_model(Some(&self.listed));
            if let Some(w) = self.win() {
                w.tab_changed(self);
            }
            self.update_status();
            return;
        }
        let base = match &*self.loc.borrow() {
            Loc::Dir(f) => f.clone(),
            _ => gio::File::for_path(glib::home_dir()),
        };
        let Some(root) = base.path() else {
            self.toast("Search looks in this PC's own folders");
            return;
        };
        if self.content.visible_child_name().as_deref() != Some("files") {
            self.content.set_visible_child_name("files");
        }
        self.found.remove_all();
        self.filtered.set_model(Some(&self.found));
        self.cols[4].set_title(Some("Folder"));
        self.cols[4].set_visible(true);
        self.cols[5].set_visible(false);
        let stop = Arc::new(AtomicBool::new(false));
        self.searching.replace(Some(stop.clone()));
        let words = names::words(&q);
        let hidden = prefs().hidden;
        let (tx, rx) = std::sync::mpsc::channel::<Vec<PathBuf>>();
        let s = stop.clone();
        std::thread::spawn(move || {
            let mut stack = vec![root];
            let mut batch = Vec::new();
            while let Some(d) = stack.pop() {
                if s.load(AO::Relaxed) {
                    return;
                }
                let Ok(rd) = std::fs::read_dir(&d) else { continue };
                for e in rd.flatten() {
                    let name = e.file_name().to_string_lossy().into_owned();
                    if !hidden && name.starts_with('.') {
                        continue;
                    }
                    let Ok(ft) = e.file_type() else { continue };
                    if ft.is_dir() {
                        stack.push(e.path());
                    }
                    if names::matches(&words, &name) {
                        batch.push(e.path());
                        if batch.len() >= 100 && tx.send(std::mem::take(&mut batch)).is_err() {
                            return;
                        }
                    }
                }
            }
            let _ = tx.send(batch);
        });
        if let Some(w) = self.win() {
            w.tab_changed(self);
        }
        self.update_status();
        glib::timeout_add_local(std::time::Duration::from_millis(100), glib::clone!(#[weak(rename_to = t)] self, #[upgrade_or] glib::ControlFlow::Break, move || {
            if stop.load(AO::Relaxed) {
                return glib::ControlFlow::Break;
            }
            loop {
                match rx.try_recv() {
                    Ok(paths) => {
                        let infos: Vec<gio::FileInfo> = paths
                            .into_iter()
                            .filter_map(|p| {
                                let f = gio::File::for_path(p);
                                let i = f.query_info(ATTRS, gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE).ok()?;
                                i.set_attribute_object("standard::file", &f);
                                Some(i)
                            })
                            .collect();
                        t.found.extend_from_slice(&infos);
                    }
                    Err(std::sync::mpsc::TryRecvError::Empty) => return glib::ControlFlow::Continue,
                    Err(std::sync::mpsc::TryRecvError::Disconnected) => {
                        t.searching.replace(None);
                        t.update_status();
                        return glib::ControlFlow::Break;
                    }
                }
            }
        }));
    }

    pub fn searching_text(&self) -> Option<String> {
        let q = self.query.borrow();
        (!q.is_empty()).then(|| q.clone())
    }

    // ---- Menus ----

    fn show_menu(&self, m: &gio::Menu, w: &gtk::Widget, x: f64, y: f64) {
        let Some(p) = w.compute_point(&self.page, &gtk::graphene::Point::new(x as f32, y as f32)) else { return };
        self.menu.set_menu_model(Some(m));
        self.menu.set_pointing_to(Some(&gdk::Rectangle::new(p.x() as i32, p.y() as i32, 1, 1)));
        self.menu.popup();
    }

    /// The right-click menu: the picked items' (`items`), else the folder's
    pub fn popup_menu(self: &Rc<Self>, w: &gtk::Widget, x: f64, y: f64, items: bool) {
        let m = gio::Menu::new();
        let infos = self.selected_infos();
        let in_trash = self.loc.borrow().file().is_some_and(is_trash);
        if items && !infos.is_empty() {
            if in_trash {
                let a = gio::Menu::new();
                item(&a, "Restore", "win.restore", None);
                item(&a, "Delete permanently", "win.delete-forever", Some("<Shift>Delete"));
                m.append_section(None, &a);
                let b = gio::Menu::new();
                item(&b, "Properties", "win.properties", Some("<Alt>Return"));
                m.append_section(None, &b);
            } else {
                let one_dir = infos.len() == 1 && info_is_dir(&infos[0]);
                let a = gio::Menu::new();
                item(&a, "Open", "win.open", Some("Return"));
                if infos.iter().all(info_is_dir) {
                    item(&a, "Open in new tab", "win.open-tab", None);
                } else {
                    item(&a, "Open with…", "win.open-with", None);
                }
                if infos.len() == 1 && infos[0].content_type().is_some_and(|c| c.starts_with("image/")) {
                    item(&a, "Set as desktop background", "win.wallpaper", None);
                }
                if self.searching_text().is_some() {
                    item(&a, "Open file location", "win.open-location", None);
                }
                m.append_section(None, &a);
                let b = gio::Menu::new();
                item(&b, "Cut", "win.cut", Some("<Control>x"));
                item(&b, "Copy", "win.copy", Some("<Control>c"));
                item(&b, "Copy as path", "win.copy-path", Some("<Control><Shift>c"));
                m.append_section(None, &b);
                let c = gio::Menu::new();
                item(&c, "Rename", "win.rename", Some("F2"));
                item(&c, "Delete", "win.delete", Some("Delete"));
                m.append_section(None, &c);
                let d = gio::Menu::new();
                item(&d, "Compress to ZIP file", "win.compress", None);
                if infos.len() == 1 && is_archive(&infos[0]) {
                    item(&d, "Extract all…", "win.extract", None);
                }
                if one_dir {
                    let pinned = file_of(&infos[0]).is_some_and(|f| places::is_pinned(&f));
                    item(&d, if pinned { "Unpin from Quick access" } else { "Pin to Quick access" }, "win.pin", None);
                    item(&d, "Open in Terminal", "win.terminal", None);
                }
                m.append_section(None, &d);
                let e = gio::Menu::new();
                item(&e, "Properties", "win.properties", Some("<Alt>Return"));
                m.append_section(None, &e);
            }
        } else {
            let a = gio::Menu::new();
            let view = gio::Menu::new();
            item_with(&view, "Large icons", "win.view", "large");
            item_with(&view, "Medium icons", "win.view", "medium");
            item_with(&view, "Details", "win.view", "details");
            a.append_submenu(Some("View"), &view);
            let sort = gio::Menu::new();
            for (label, key) in [("Name", "name"), ("Date modified", "modified"), ("Type", "type"), ("Size", "size")] {
                item_with(&sort, label, "win.sort", key);
            }
            item(&sort, "Descending", "win.sort-desc", None);
            a.append_submenu(Some("Sort by"), &sort);
            item(&a, "Refresh", "win.refresh", Some("F5"));
            m.append_section(None, &a);
            if in_trash {
                let b = gio::Menu::new();
                item(&b, "Empty Recycle Bin", "win.empty-trash", None);
                m.append_section(None, &b);
            } else {
                let b = gio::Menu::new();
                item(&b, "Paste", "win.paste", Some("<Control>v"));
                item(&b, "Undo", "win.undo", Some("<Control>z"));
                m.append_section(None, &b);
                let c = gio::Menu::new();
                let new = gio::Menu::new();
                item(&new, "Folder", "win.new-folder", Some("<Control><Shift>n"));
                item(&new, "Text document", "win.new-file", None);
                c.append_submenu(Some("New"), &new);
                item(&c, "Open in Terminal", "win.terminal", None);
                m.append_section(None, &c);
                let d = gio::Menu::new();
                item(&d, "Show hidden items", "win.hidden", Some("<Control>h"));
                item(&d, "Properties", "win.folder-properties", None);
                m.append_section(None, &d);
            }
        }
        self.show_menu(&m, w, x, y);
    }

    /// The menu key: the picked items' menu, at the first of them
    pub fn menu_key(self: &Rc<Self>) {
        let w: gtk::Widget = if self.views.visible_child_name().as_deref() == Some("icons") { self.icons.clone().upcast() } else { self.details.clone().upcast() };
        self.popup_menu(&w, 40.0, 40.0, !self.selected_infos().is_empty());
    }

    // ---- Doing things (the window's actions call these) ----

    pub fn rename(self: &Rc<Self>) {
        let infos = self.selected_infos();
        let (Some(win), Some(ops)) = (self.window(), self.ops()) else { return };
        let Some(first) = infos.first().cloned() else { return };
        let dir = info_is_dir(&first);
        let t = self.clone();
        dialogs::rename(&win, &first.display_name(), dir, move |name| {
            let (t, ops, infos) = (t.clone(), ops.clone(), infos.clone());
            glib::spawn_future_local(async move {
                let mut made = Vec::new();
                if infos.len() == 1 {
                    if let Some(f) = file_of(&infos[0])
                        && let Some(n) = ops.rename(&f, &name).await
                    {
                        made.push(n);
                    }
                } else {
                    // (several: each "name (1)", "name (2)"..., its own extension kept, as Windows)
                    let (stem, _) = names::split_ext(&name);
                    for (n, i) in infos.iter().enumerate() {
                        let ext = if info_is_dir(i) { String::new() } else { names::split_ext(&i.display_name()).1.to_string() };
                        if let Some(f) = file_of(i)
                            && let Some(new) = ops.rename(&f, &format!("{stem} ({}){ext}", n + 1)).await
                        {
                            made.push(new);
                        }
                    }
                }
                t.select_later(made, false);
            });
        });
    }

    pub fn create(self: &Rc<Self>, folder: bool) {
        let (Some(dir), Some(ops)) = (self.loc.borrow().file().cloned(), self.ops()) else { return };
        let t = self.clone();
        glib::spawn_future_local(async move {
            let name = if folder { "New folder" } else { "New text document.txt" };
            if let Some(f) = ops.create(&dir, name, folder).await {
                t.select_later(vec![f], true);
            }
        });
    }

    pub fn paste(self: &Rc<Self>) {
        let (Some(dest), Some(ops)) = (self.loc.borrow().file().cloned(), self.ops()) else { return };
        let t = self.clone();
        glib::spawn_future_local(async move {
            let Some((cut, files)) = ops::read_clipboard(&t.page).await else {
                t.toast("There's nothing to paste");
                return;
            };
            if cut {
                let _ = t.page.clipboard().set_content(None::<&gdk::ContentProvider>);
            }
            let made = ops.transfer(files, dest, cut).await;
            t.select_later(made, false);
        });
    }

    pub fn compress(self: &Rc<Self>) {
        let files = self.selected_files();
        let Some(dir) = self.loc.borrow().file().and_then(|f| f.path()) else { return };
        if files.is_empty() {
            return;
        }
        let first = name_of(&files[0]);
        let stem = if files.len() == 1 { names::split_ext(&first).0.to_string() } else { dir.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or("Archive".into()) };
        let out = names::unique(&format!("{stem}.zip"), false, |c| dir.join(c).exists());
        let mut argv = vec!["7z".to_string(), "a".into(), "-bd".into(), "-tzip".into(), "-spd".into(), "--".into(), out.clone()];
        argv.extend(files.iter().map(name_of));
        let t = self.clone();
        glib::spawn_future_local(async move {
            let (ok, text) = ui::run(&argv, Some(&dir), &[]).await;
            if ok {
                t.select_later(vec![gio::File::for_path(dir.join(&out))], true);
            } else {
                let _ = std::fs::remove_file(dir.join(&out));
                t.toast(&format!("Couldn't compress: {}", ui::last_line(&text)));
            }
        });
    }

    /// Extract all, as Windows: beside it (agros-extract's rule: one folder inside kept, else a folder named after
    /// it), what appeared picked
    pub fn extract(self: &Rc<Self>) {
        let Some(f) = self.selected_files().into_iter().next() else { return };
        let (Some(path), Some(dir)) = (f.path(), self.loc.borrow().file().and_then(|d| d.path())) else { return };
        let before: Vec<std::ffi::OsString> = std::fs::read_dir(&dir).map(|r| r.flatten().map(|e| e.file_name()).collect()).unwrap_or_default();
        let t = self.clone();
        glib::spawn_future_local(async move {
            let argv = ["agros-extract".into(), "--no-open".into(), format!("--to={}", dir.display()), "--".into(), path.to_string_lossy().into_owned()];
            let (ok, text) = ui::run(&argv, Some(&dir), &[]).await;
            if !ok {
                t.toast(&format!("Couldn't extract: {}", ui::last_line(&text)));
                return;
            }
            let new: Vec<gio::File> = std::fs::read_dir(&dir)
                .map(|r| r.flatten().filter(|e| !before.contains(&e.file_name())).map(|e| gio::File::for_path(e.path())).collect())
                .unwrap_or_default();
            t.select_later(new, false);
        });
    }

    /// A picture as the wallpaper, through Caelestia (its colours follow it), as Windows' "Set as desktop background"
    pub fn wallpaper(self: &Rc<Self>) {
        let Some(path) = self.selected_files().first().and_then(|f| f.path()) else { return };
        let t = self.clone();
        glib::spawn_future_local(async move {
            let argv = ["caelestia".into(), "wallpaper".into(), "set".into(), path.to_string_lossy().into_owned()];
            let (ok, text) = ui::run(&argv, None, &[]).await;
            if !ok {
                t.toast(&format!("Couldn't set the background: {}", ui::last_line(&text)));
            }
        });
    }

    pub fn terminal(&self) {
        let picked = self.selected_infos();
        let dir = match picked.first() {
            Some(i) if picked.len() == 1 && info_is_dir(i) => file_of(i),
            _ => self.loc.borrow().file().cloned(),
        }
        .and_then(|f| f.path())
        .unwrap_or_else(glib::home_dir);
        if let Err(e) = std::process::Command::new("foot").arg(format!("--working-directory={}", dir.display())).spawn() {
            self.toast(&format!("Couldn't open the terminal: {e}"));
        }
    }

    pub fn invert(&self) {
        let n = self.sel.n_items();
        let all = gtk::Bitset::new_range(0, n);
        let inv = gtk::Bitset::new_range(0, n);
        inv.difference(&self.sel.selection());
        self.sel.set_selection(&inv, &all);
    }

    // ---- The details pane ----

    fn update_preview(self: &Rc<Self>) {
        if !prefs().preview {
            return;
        }
        ui::clear(&self.preview);
        let infos = self.selected_infos();
        match infos.len() {
            0 => {
                let (name, icon) = title_of(&self.loc.borrow());
                let i = ui::icon(icon);
                i.add_css_class("huge");
                self.preview.append(&i);
                self.preview.append(&ui::label(&name, &["big"]));
                self.preview.append(&ui::label("Select a file to see its details", &["dim"]));
            }
            1 => self.preview_one(&infos[0]),
            n => {
                let i = ui::icon("library_add_check");
                i.add_css_class("huge");
                self.preview.append(&i);
                self.preview.append(&ui::label(&format!("{n} items selected"), &["big"]));
                if infos.iter().all(|i| !info_is_dir(i)) {
                    self.preview.append(&ui::label(&ui::size(infos.iter().map(|i| i.size().max(0) as u64).sum()), &["dim"]));
                }
            }
        }
    }

    fn preview_one(self: &Rc<Self>, i: &gio::FileInfo) {
        let ct = i.content_type().map(|c| c.to_string()).unwrap_or_default();
        let f = file_of(i);
        let pic = gtk::Picture::builder().can_shrink(true).content_fit(gtk::ContentFit::Contain).height_request(220).build();
        if let Some(ic) = i.icon() {
            let theme = gtk::IconTheme::for_display(&pic.display());
            pic.set_paintable(Some(&theme.lookup_by_gicon(&ic, 128, pic.scale_factor(), gtk::TextDirection::None, gtk::IconLookupFlags::empty())));
        }
        self.preview.append(&pic);
        if let Some(f) = &f {
            if ct.starts_with("image/") && i.size() < 40_000_000 {
                // (the picture itself, read off the main loop)
                pic.set_widget_name(&f.uri());
                let (pic, f) = (pic.downgrade(), f.clone());
                glib::spawn_future_local(async move {
                    let Ok((b, _)) = f.load_bytes_future().await else { return };
                    if let (Some(p), Ok(t)) = (pic.upgrade(), gdk::Texture::from_bytes(&b)) {
                        p.set_paintable(Some(&t));
                    }
                });
            } else if gio::content_type_is_a(&ct, "text/plain") && i.size() < 4_000_000 {
                pic.set_visible(false);
                let view = gtk::TextView::builder().editable(false).cursor_visible(false).monospace(true).wrap_mode(gtk::WrapMode::WordChar).build();
                view.add_css_class("peek");
                self.preview.append(&view);
                let (view, f) = (view.downgrade(), f.clone());
                glib::spawn_future_local(async move {
                    let Ok((b, _)) = f.load_bytes_future().await else { return };
                    let text = String::from_utf8_lossy(&b[..b.len().min(16_000)]).into_owned();
                    if let Some(v) = view.upgrade() {
                        v.buffer().set_text(&text);
                    }
                });
            } else {
                thumbs::show(&pic, i, &f.uri());
            }
        }
        let name = ui::label(&i.display_name(), &["big"]);
        name.set_wrap(true);
        name.set_wrap_mode(gtk::pango::WrapMode::WordChar);
        self.preview.append(&name);
        let grid = gtk::Grid::builder().row_spacing(6).column_spacing(12).build();
        let mut rows = vec![("Type", kind_text(i))];
        if !info_is_dir(i) {
            rows.push(("Size", ui::size(i.size().max(0) as u64)));
        }
        rows.push(("Modified", date_text(i.attribute_uint64("time::modified"))));
        if let Some(p) = f.as_ref().and_then(|f| f.parent()) {
            rows.push(("Location", p.parse_name().to_string()));
        }
        for (y, (k, v)) in rows.into_iter().enumerate() {
            grid.attach(&ui::label(k, &["dim"]), 0, y as i32, 1, 1);
            let l = ui::label(&v, &[]);
            l.set_wrap(true);
            l.set_wrap_mode(gtk::pango::WrapMode::WordChar);
            l.set_hexpand(true);
            grid.attach(&l, 1, y as i32, 1, 1);
        }
        self.preview.append(&grid);
    }
}

/// A place as a key (the side bar's buttons named so, the current one picked out)
fn loc_key(l: &Loc) -> String {
    match l {
        Loc::Home => "home:".into(),
        Loc::Pc => "pc:".into(),
        Loc::Dir(f) => f.uri().to_string(),
    }
}
