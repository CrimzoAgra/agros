//! Disks: AgrOS's disk utility (in GNOME Disks' place) in Caelestia's style. The disks (drives, disks udisks has no
//! drive for, disk images), each one's volumes and free space, its health (SMART) and temperature; a volume mounted,
//! opened, unmounted, unlocked or locked (LUKS), formatted or deleted; a partition made in free space; a whole disk
//! formatted (one partition); a USB disk safely removed. All through udisks2 (it asks for your password where its
//! rules say so); anything that erases asked about first, Cancel the default. Kept up to date as disks come and go.

mod disks;

use agros_theme::ui;
use disks::{Disk, Kind, Objects, Vol};
use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    rc::Rc,
};

const APP_ID: &str = "org.agros.Disks";
const BUS: &str = "org.freedesktop.UDisks2";
/// The filesystems offered, as udisks names them, and as people do
const KINDS: [(&str, &str); 5] = [
    ("exfat", "exFAT: any computer, files of any size"),
    ("ntfs", "NTFS: Windows"),
    ("vfat", "FAT: older devices, files under 4 GB"),
    ("ext4", "ext4: Linux only"),
    ("btrfs", "Btrfs: Linux only, snapshots"),
];

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|_| agros_theme::install());
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => match gio::bus_get_sync(gio::BusType::System, gio::Cancellable::NONE) {
            Ok(bus) => Ui::new(app, bus).win.present(),
            Err(e) => eprintln!("agros-disks: the system bus: {e}"),
        },
    });
    app.run()
}

/// An a{sv} with these (none: empty)
fn opts(kv: &[(&str, glib::Variant)]) -> glib::Variant {
    kv.iter().map(|(k, v)| (k.to_string(), v.clone())).collect::<HashMap<String, glib::Variant>>().to_variant()
}

/// A disk's key: its block, else its drive
fn key(d: &Disk) -> String {
    d.block.clone().or_else(|| d.drive.clone()).unwrap_or_default()
}

struct Ui {
    win: gtk::ApplicationWindow,
    bus: gio::DBusConnection,
    objs: RefCell<Objects>,
    disks: RefCell<Vec<Disk>>,
    list: gtk::ListBox,
    detail: gtk::Box,
    /// The disk shown (its key)
    shown: RefCell<Option<String>>,
    pending: Cell<bool>,
    busy: Cell<bool>,
    formats: RefCell<Vec<(&'static str, &'static str)>>,
}

impl Ui {
    fn new(app: &gtk::Application, bus: gio::DBusConnection) -> Rc<Ui> {
        let list = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::Single).build();
        list.add_css_class("group");
        let side = gtk::ScrolledWindow::builder().child(&list).hscrollbar_policy(gtk::PolicyType::Never).width_request(300).build();
        let detail = ui::vbox(8);
        let right = gtk::ScrolledWindow::builder().child(&detail).hexpand(true).hscrollbar_policy(gtk::PolicyType::Never).build();
        let content = ui::hbox(20);
        content.set_vexpand(true);
        content.append(&side);
        content.append(&right);
        let win = ui::window(app, "Disks", 1040, 700, &content);
        ui::app_css(&win, "list.group > row:selected { background: @secondaryContainer; }
            levelbar.bar trough { min-height: 8px; border-radius: 4px; background: @surfaceContainerHighest; border: none; }
            levelbar.bar block.filled { min-height: 8px; border-radius: 4px; background: @primary; }
            levelbar.bar block.empty { background: transparent; }");
        let u = Rc::new(Ui {
            win,
            bus,
            objs: RefCell::new(Objects::new()),
            disks: RefCell::new(Vec::new()),
            list: list.clone(),
            detail,
            shown: RefCell::new(None),
            pending: Cell::new(false),
            busy: Cell::new(false),
            formats: RefCell::new(Vec::new()),
        });
        ui::keep_alive(&u.win, u.clone());
        list.connect_row_selected(glib::clone!(#[weak] u, move |_, row| {
            let Some(row) = row else { return };
            let k = u.disks.borrow().get(row.index() as usize).map(key);
            if k.is_some() && k != *u.shown.borrow() {
                u.shown.replace(k);
                u.show();
            }
        }));
        // (disks plugged in or out, mounted, formatted: udisks says so, and the window's made again)
        let w = Rc::downgrade(&u);
        #[allow(deprecated)]
        u.bus.signal_subscribe(Some(BUS), None, None, None, None, gio::DBusSignalFlags::NONE, move |_, _, _, _, _, _| {
            if let Some(u) = w.upgrade() {
                u.soon();
            }
        });
        let keys = gtk::EventControllerKey::new();
        keys.connect_key_pressed(glib::clone!(#[weak] u, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            if matches!(k, gdk::Key::q | gdk::Key::w) && m.contains(gdk::ModifierType::CONTROL_MASK) {
                u.win.close();
                return glib::Propagation::Stop;
            }
            glib::Propagation::Proceed
        }));
        u.win.add_controller(keys);
        u.check_formats();
        u.reload();
        u
    }

    /// The filesystems udisks can make here (mkfs.ntfs may not be installed)
    fn check_formats(self: &Rc<Self>) {
        let u = self.clone();
        glib::spawn_future_local(async move {
            let mut ok = Vec::new();
            for (k, name) in KINDS {
                let r = u.call("/org/freedesktop/UDisks2/Manager", "Manager", "CanFormat", (k,).to_variant()).await;
                if r.is_ok_and(|v| v.child_value(0).child_value(0).get::<bool>() == Some(true)) {
                    ok.push((k, name));
                }
            }
            u.formats.replace(ok);
        });
    }

    async fn call(&self, path: &str, iface: &str, method: &str, args: glib::Variant) -> Result<glib::Variant, String> {
        // (a format or a power-off can take minutes: half an hour allowed)
        self.bus
            .call_future(Some(BUS), path, &format!("org.freedesktop.UDisks2.{iface}"), method, Some(&args), None,
                gio::DBusCallFlags::ALLOW_INTERACTIVE_AUTHORIZATION, 30 * 60 * 1000)
            .await
            .map_err(|mut e| {
                gio::DBusError::strip_remote_error(&mut e);
                e.message().to_string()
            })
    }

    async fn objects(&self) -> Result<Objects, String> {
        self.bus
            .call_future(Some(BUS), "/org/freedesktop/UDisks2", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", None,
                None, gio::DBusCallFlags::NONE, -1)
            .await
            .map(|v| disks::read(&v))
            .map_err(|e| e.message().to_string())
    }

    /// Several changes come together: the window's made again once, a moment after
    fn soon(self: &Rc<Self>) {
        if self.pending.replace(true) {
            return;
        }
        glib::timeout_add_local_once(std::time::Duration::from_millis(300), glib::clone!(#[weak(rename_to = u)] self, move || {
            u.pending.set(false);
            u.reload();
        }));
    }

    fn reload(self: &Rc<Self>) {
        let u = self.clone();
        glib::spawn_future_local(async move {
            match u.objects().await {
                Ok(o) => {
                    u.objs.replace(o);
                    u.list_disks();
                }
                Err(e) => {
                    ui::clear(&u.detail);
                    u.detail.append(&ui::label(&format!("Couldn't ask udisks about the disks: {e}"), &["sub"]));
                }
            }
        });
    }

    fn list_disks(self: &Rc<Self>) {
        let ds = disks::disks(&self.objs.borrow());
        let keep = self.shown.borrow().clone().filter(|k| ds.iter().any(|d| key(d) == *k)).or_else(|| ds.first().map(key));
        self.shown.replace(keep.clone());
        self.list.remove_all();
        for d in &ds {
            let r = ui::row();
            r.append(&ui::icon(d.icon));
            r.append(&ui::words(&d.name, &d.sub));
            self.list.append(&r);
        }
        let at = keep.and_then(|k| ds.iter().position(|d| key(d) == k));
        self.disks.replace(ds);
        if let Some(row) = at.and_then(|i| self.list.row_at_index(i as i32)) {
            self.list.select_row(Some(&row));
        }
        self.show();
    }

    fn disk(&self) -> Option<Disk> {
        let k = self.shown.borrow().clone()?;
        self.disks.borrow().iter().find(|d| key(d) == k).cloned()
    }

    /// A button in a row, `f` its click
    fn act(self: &Rc<Self>, to: &gtk::Box, label: &str, classes: &[&str], f: impl Fn(&Rc<Ui>) + 'static) {
        let b = ui::button(label, classes);
        b.set_valign(gtk::Align::Center);
        b.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| f(&u)));
        to.append(&b);
    }

    /// The disk picked: what it is, its health, its volumes
    fn show(self: &Rc<Self>) {
        ui::clear(&self.detail);
        let Some(d) = self.disk() else {
            self.detail.append(&ui::label("No disks", &["title"]));
            return;
        };
        let head = ui::hbox(12);
        let words = ui::vbox(2);
        words.set_hexpand(true);
        words.append(&ui::label(&d.name, &["title"]));
        words.append(&ui::label(&d.sub, &["sub"]));
        head.append(&words);
        let removable = d.power_off || d.eject || d.image;
        if removable {
            let label = if d.image { "Detach" } else if d.power_off { "Safely remove" } else { "Eject" };
            self.act(&head, label, &["tonal"], |u| {
                if let Some(d) = u.disk() {
                    u.remove(&d);
                }
            });
        }
        if d.block.is_some() {
            self.act(&head, "Format disk…", &["danger"], |u| u.format_disk());
        }
        self.detail.append(&head);
        if let Some(h) = &d.health {
            self.detail.append(&ui::section("Health"));
            let g = ui::group();
            let r = ui::row();
            r.append(&ui::icon(if h.starts_with("Healthy") { "verified" } else { "warning" }));
            r.append(&ui::words(h, "The disk's own check (SMART)"));
            g.append(&r);
            self.detail.append(&g);
        }
        let Some(block) = d.block else { return };
        self.detail.append(&ui::section("Volumes"));
        let g = ui::group();
        for v in disks::volumes(&self.objs.borrow(), &block) {
            g.append(&self.vol_row(&v));
        }
        self.detail.append(&g);
    }

    fn vol_row(self: &Rc<Self>, v: &Vol) -> gtk::Box {
        let r = ui::row();
        let icon = match (&v.kind, &v.crypt) {
            (Kind::Free, _) => "crop_free",
            (_, Some(None)) => "lock",
            (_, Some(Some(_))) => "lock_open",
            _ => "folder",
        };
        r.append(&ui::icon(icon));
        let mut sub = vec![ui::size(v.size)];
        match (&v.kind, v.fs.as_str()) {
            (Kind::Free, _) => {}
            (_, "") => sub.push("No filesystem".into()),
            (_, "crypto_LUKS") => sub.push("Encrypted (LUKS)".into()),
            (_, fs) => sub.push(fs.into()),
        }
        if v.crypt == Some(None) {
            sub.push("Locked".into());
        }
        let words = ui::words(&v.name(), &sub.join(" · "));
        if let Some(m) = v.mounts.first() {
            let s = ui::label(&format!("Mounted at {m}"), &["sub"]);
            s.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
            words.append(&s);
            if let Ok(i) = gio::File::for_path(m).query_filesystem_info("filesystem::size,filesystem::free", gio::Cancellable::NONE) {
                let (size, free) = (i.attribute_uint64("filesystem::size"), i.attribute_uint64("filesystem::free"));
                if size > 0 {
                    let bar = gtk::LevelBar::builder().min_value(0.0).max_value(1.0).value((size - free) as f64 / size as f64).build();
                    bar.add_css_class("bar");
                    bar.set_margin_top(6);
                    words.append(&bar);
                    words.append(&ui::label(&format!("{} free of {}", ui::size(free), ui::size(size)), &["sub"]));
                }
            }
        }
        r.append(&words);
        if v.kind == Kind::Free {
            let (offset, size) = (v.offset, v.size);
            self.act(&r, "Make a partition…", &[], move |u| u.make_partition(offset, size));
            return r;
        }
        let v1 = v.clone();
        match (&v.crypt, v.mounts.first(), v.mountable) {
            (Some(None), _, _) => self.act(&r, "Unlock…", &[], move |u| u.unlock(&v1)),
            (_, Some(m), _) => {
                let m = m.clone();
                self.act(&r, "Open", &[], move |_| {
                    let _ = gio::AppInfo::launch_default_for_uri(&gio::File::for_path(&m).uri(), gio::AppLaunchContext::NONE);
                });
                self.act(&r, "Unmount", &[], move |u| u.simple("Couldn't unmount it", v1.fs_block.clone(), "Filesystem", "Unmount"));
            }
            (_, None, true) => self.act(&r, "Mount", &[], move |u| u.simple("Couldn't mount it", v1.fs_block.clone(), "Filesystem", "Mount")),
            _ => {}
        }
        if matches!(v.crypt, Some(Some(_))) && v.mounts.is_empty() {
            let b = v.block.clone();
            self.act(&r, "Lock", &[], move |u| u.simple("Couldn't lock it", b.clone(), "Encrypted", "Lock"));
        }
        // (what erases it: in a menu)
        let menu = gtk::Popover::new();
        let items = ui::vbox(4);
        let v2 = v.clone();
        self.act(&items, "Format…", &["flat"], move |u| u.format_vol(&v2));
        if matches!(v.kind, Kind::Partition { .. }) {
            let v3 = v.clone();
            self.act(&items, "Delete…", &["flat"], move |u| u.delete(&v3));
        }
        let mut c = items.first_child();
        while let Some(b) = c {
            b.downcast_ref::<gtk::Button>().iter().for_each(|b| {
                b.connect_clicked(glib::clone!(#[weak] menu, move |_| menu.popdown()));
            });
            c = b.next_sibling();
        }
        menu.set_child(Some(&items));
        let more = gtk::MenuButton::builder().child(&ui::icon("more_vert")).popover(&menu).valign(gtk::Align::Center).tooltip_text("Format or delete").build();
        r.append(&more);
        r
    }

    /// A udisks call run (one at a time), its error said
    fn run(self: &Rc<Self>, what: &'static str, path: String, iface: &'static str, method: &'static str, args: glib::Variant) {
        if self.busy.replace(true) {
            return;
        }
        self.win.set_cursor_from_name(Some("progress"));
        let u = self.clone();
        glib::spawn_future_local(async move {
            let r = u.call(&path, iface, method, args).await;
            u.busy.set(false);
            u.win.set_cursor_from_name(None);
            match r {
                // (the password dialog cancelled: nothing to say)
                Err(e) if !e.to_lowercase().contains("dismissed") && !e.to_lowercase().contains("cancel") => ui::tell(&u.win, what, &e),
                _ => {}
            }
            u.soon();
        });
    }

    /// A call that takes only its options (Mount, Unmount, Lock)
    fn simple(self: &Rc<Self>, what: &'static str, path: String, iface: &'static str, method: &'static str) {
        self.run(what, path, iface, method, (opts(&[]),).to_variant());
    }

    fn unlock(self: &Rc<Self>, v: &Vol) {
        let block = v.block.clone();
        ui::ask_secret(&self.win, &format!("Unlock {}", v.name()), "Its passphrase:", "Unlock", glib::clone!(#[weak(rename_to = u)] self, move |pw| {
            u.run("Couldn't unlock it", block.clone(), "Encrypted", "Unlock", (pw, opts(&[])).to_variant());
        }));
    }

    /// Safely remove (every volume unmounted and locked, then the disk powered off), eject, or a disk image detached
    fn remove(self: &Rc<Self>, d: &Disk) {
        let Some(block) = d.block.clone() else { return };
        let vols = disks::volumes(&self.objs.borrow(), &block);
        let (drive, image, power) = (d.drive.clone(), d.image, d.power_off);
        let u = self.clone();
        glib::spawn_future_local(async move {
            for v in &vols {
                if !v.mounts.is_empty()
                    && let Err(e) = u.call(&v.fs_block, "Filesystem", "Unmount", (opts(&[]),).to_variant()).await
                {
                    ui::tell(&u.win, "Couldn't unmount it", &e);
                    return;
                }
                if matches!(v.crypt, Some(Some(_))) {
                    let _ = u.call(&v.block, "Encrypted", "Lock", (opts(&[]),).to_variant()).await;
                }
            }
            let r = match (image, drive) {
                (true, _) => u.call(&block, "Loop", "Delete", (opts(&[]),).to_variant()).await,
                (_, Some(d)) => u.call(&d, "Drive", if power { "PowerOff" } else { "Eject" }, (opts(&[]),).to_variant()).await,
                _ => return,
            };
            if let Err(e) = r {
                ui::tell(&u.win, "Couldn't remove it", &e);
            }
            u.soon();
        });
    }

    fn delete(self: &Rc<Self>, v: &Vol) {
        let block = v.block.clone();
        let detail = format!("Everything on {} ({}) is lost.", v.name(), ui::size(v.size));
        ui::confirm(&self.win, "Delete this partition?", &detail, "Delete", true, glib::clone!(#[weak(rename_to = u)] self, move || {
            u.run("Couldn't delete it", block.clone(), "Partition", "Delete", (opts(&[("tear-down", true.to_variant())]),).to_variant());
        }));
    }

    fn format_vol(self: &Rc<Self>, v: &Vol) {
        let block = v.block.clone();
        let warn = format!("Everything on {} ({}) is lost.", v.name(), ui::size(v.size));
        self.ask_format(&format!("Format {}", v.name()), &warn, &v.label, None, move |u, label, fs, _| {
            let o = opts(&[("label", label.to_variant()), ("tear-down", true.to_variant()), ("update-partition-type", true.to_variant())]);
            u.run("Couldn't format it", block.clone(), "Block", "Format", (fs, o).to_variant());
        });
    }

    /// The whole disk: a new partition table (GPT), one partition filling it
    fn format_disk(self: &Rc<Self>) {
        let Some(d) = self.disk() else { return };
        let Some(block) = d.block.clone() else { return };
        let warn = format!("Everything on {} ({}), every partition, is lost. It's left as one partition.", d.name, ui::size(d.size));
        self.ask_format(&format!("Format {}", d.name), &warn, "", None, move |u, label, fs, _| {
            let (u, block) = (u.clone(), block.clone());
            glib::spawn_future_local(async move {
                let table = u.call(&block, "Block", "Format", ("gpt", opts(&[("tear-down", true.to_variant())])).to_variant()).await;
                if let Err(e) = table {
                    ui::tell(&u.win, "Couldn't format the disk", &e);
                    return;
                }
                // (the new table's free space, as udisks now sees it)
                let free = match u.objects().await {
                    Ok(o) => disks::volumes(&o, &block).into_iter().find(|v| v.kind == Kind::Free),
                    Err(_) => None,
                };
                match free {
                    Some(f) => u.create(&block, f.offset, f.size, &label, &fs),
                    None => u.soon(),
                }
            });
        });
    }

    fn make_partition(self: &Rc<Self>, offset: u64, size: u64) {
        let Some(block) = self.disk().and_then(|d| d.block) else { return };
        self.ask_format("Make a partition", "In the free space", "", Some(size), move |u, label, fs, want| {
            u.create(&block, offset, want.min(size), &label, &fs);
        });
    }

    fn create(self: &Rc<Self>, table: &str, offset: u64, size: u64, label: &str, fs: &str) {
        let args = (offset, size, "", "", opts(&[]), fs, opts(&[("label", label.to_variant())])).to_variant();
        self.run("Couldn't make the partition", table.to_string(), "PartitionTable", "CreatePartitionAndFormat", args);
    }

    /// A name and filesystem asked for (and a size, up to `max`, when making a partition); `then` given them
    fn ask_format(self: &Rc<Self>, title: &str, warn: &str, label: &str, max: Option<u64>, then: impl Fn(&Rc<Ui>, String, String, u64) + 'static) {
        let kinds = self.formats.borrow().clone();
        let d = gtk::Window::builder().transient_for(&self.win).modal(true).title(title).resizable(false).build();
        d.set_titlebar(Some(&ui::hbox(0)));
        let name = gtk::Entry::builder().text(label).placeholder_text("No name").build();
        let names: Vec<&str> = kinds.iter().map(|k| k.1).collect();
        let kind = gtk::DropDown::from_strings(&names);
        let gb = 1e9;
        let size = gtk::SpinButton::with_range(0.01, max.map_or(1.0, |m| m as f64 / gb).max(0.01), 0.1);
        size.set_digits(2);
        size.set_value(size.adjustment().upper());
        let go = ui::button(if max.is_some() { "Make it" } else { "Format" }, &["danger"]);
        let cancel = ui::button("Cancel", &[]);
        let buttons = ui::hbox(8);
        buttons.set_halign(gtk::Align::End);
        buttons.set_margin_top(12);
        buttons.append(&cancel);
        buttons.append(&go);
        let b = ui::vbox(8);
        b.append(&ui::label(title, &["title"]));
        let w = ui::label(warn, &["sub"]);
        w.set_wrap(true);
        b.append(&w);
        b.append(&ui::section("Name"));
        b.append(&name);
        b.append(&ui::section("Filesystem"));
        b.append(&kind);
        if max.is_some() {
            b.append(&ui::section("Size (GB)"));
            b.append(&size);
        }
        b.append(&buttons);
        b.set_size_request(440, -1);
        b.set_margin_top(20);
        b.set_margin_bottom(20);
        b.set_margin_start(20);
        b.set_margin_end(20);
        let page = ui::vbox(0);
        page.add_css_class("page");
        page.append(&b);
        d.set_child(Some(&page));
        cancel.connect_clicked(glib::clone!(#[weak] d, move |_| d.close()));
        go.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, #[weak] d, #[weak] name, #[weak] kind, #[weak] size, move |_| {
            let Some(fs) = kinds.get(kind.selected() as usize).map(|k| k.0.to_string()) else { return };
            let want = if size.value() >= size.adjustment().upper() - 0.005 { max.unwrap_or(0) } else { (size.value() * gb) as u64 };
            d.close();
            then(&u, name.text().trim().to_string(), fs, want);
        }));
        d.present();
    }
}
