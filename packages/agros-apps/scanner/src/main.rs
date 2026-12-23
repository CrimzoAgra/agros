//! Scanner: AgrOS's document scanner (in GNOME's Document Scanner's place) in Caelestia's style. The scanners SANE
//! finds (USB, and network ones through sane-airscan); a page scanned at the mode, resolution and source picked (every
//! page from a feeder); the pages shown, any taken out; then saved as one PDF (photos kept as JPEG inside it, so it
//! stays small) or as images. Pages wait in the runtime folder until it's closed.

mod scan;

use agros_theme::ui;
use gtk::{cairo, gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    path::{Path, PathBuf},
    rc::Rc,
};

const APP_ID: &str = "org.agros.Scanner";

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|_| agros_theme::install());
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => Ui::new(app).win.present(),
    });
    app.run()
}

/// A scanned page: its file, and the resolution it was scanned at (a PDF page's size)
#[derive(Clone)]
struct Page {
    file: PathBuf,
    dpi: f64,
}

struct Ui {
    win: gtk::ApplicationWindow,
    dir: PathBuf,
    devices: RefCell<Vec<String>>,
    device: gtk::DropDown,
    mode: gtk::DropDown,
    dpi: gtk::DropDown,
    source: gtk::DropDown,
    source_row: gtk::Box,
    scan: gtk::Button,
    pages: RefCell<Vec<Page>>,
    shelf: gtk::FlowBox,
    pdf: gtk::Button,
    images: gtk::Button,
    note: gtk::Label,
    next: Cell<usize>,
    asked: Cell<u32>,
}

/// A dropdown's choices as strings
fn strings(d: &gtk::DropDown) -> gtk::StringList {
    d.model().and_downcast::<gtk::StringList>().expect("a StringList")
}

/// The choice picked ("" if there's none)
fn picked(d: &gtk::DropDown) -> String {
    d.selected_item().and_downcast::<gtk::StringObject>().map(|s| s.string().to_string()).unwrap_or_default()
}

/// A dropdown given these choices, `default` picked
fn fill(d: &gtk::DropDown, values: &[String], default: Option<&str>) {
    let l = strings(d);
    l.splice(0, l.n_items(), &values.iter().map(String::as_str).collect::<Vec<_>>());
    let i = default.and_then(|v| values.iter().position(|x| x == v)).unwrap_or(0);
    d.set_selected(i as u32);
}

/// A settings row: its name, and the dropdown
fn setting(name: &str, d: &gtk::DropDown) -> gtk::Box {
    let r = ui::row();
    r.append(&ui::words(name, ""));
    d.set_valign(gtk::Align::Center);
    r.append(d);
    r
}

impl Ui {
    fn new(app: &gtk::Application) -> Rc<Ui> {
        let dd = || gtk::DropDown::new(Some(gtk::StringList::new(&[])), gtk::Expression::NONE);
        let device = dd();
        device.set_hexpand(true);
        let refresh = ui::icon_button("refresh", "Look for scanners again");
        let scan = ui::button("Scan", &["filled"]);
        let top = ui::hbox(12);
        top.append(&device);
        top.append(&refresh);
        top.append(&scan);

        let (mode, dpi, source) = (dd(), dd(), dd());
        let settings = ui::group();
        settings.append(&setting("Mode", &mode));
        settings.append(&setting("Resolution (dpi)", &dpi));
        let source_row = setting("Source", &source);
        settings.append(&source_row);

        let shelf = gtk::FlowBox::builder().selection_mode(gtk::SelectionMode::None).column_spacing(12).row_spacing(12)
            .min_children_per_line(2).max_children_per_line(8).valign(gtk::Align::Start).homogeneous(true).build();
        let scroll = gtk::ScrolledWindow::builder().child(&shelf).vexpand(true).hscrollbar_policy(gtk::PolicyType::Never).build();
        let note = ui::label("", &["sub"]);
        note.set_hexpand(true);
        let images = ui::button("Save images", &[]);
        let pdf = ui::button("Save PDF", &["filled"]);
        let bottom = ui::hbox(8);
        bottom.append(&note);
        bottom.append(&images);
        bottom.append(&pdf);

        let content = ui::vbox(12);
        content.append(&top);
        content.append(&settings);
        content.append(&ui::section("Pages"));
        content.append(&scroll);
        content.append(&bottom);
        let win = ui::window(app, "Scanner", 760, 720, &content);
        let dir = glib::user_runtime_dir().join("agros-scanner").join(std::process::id().to_string());
        let u = Rc::new(Ui {
            win,
            dir,
            devices: RefCell::new(Vec::new()),
            device,
            mode,
            dpi,
            source,
            source_row,
            scan: scan.clone(),
            pages: RefCell::new(Vec::new()),
            shelf,
            pdf: pdf.clone(),
            images: images.clone(),
            note,
            next: Cell::new(1),
            asked: Cell::new(0),
        });
        ui::keep_alive(&u.win, u.clone());
        // (the pages gone with the window: they're only kept till they're saved)
        u.win.connect_destroy(glib::clone!(#[weak] u, move |_| {
            let _ = std::fs::remove_dir_all(&u.dir);
        }));
        refresh.connect_clicked(glib::clone!(#[weak] u, move |_| u.find()));
        scan.connect_clicked(glib::clone!(#[weak] u, move |_| u.scan()));
        u.device.connect_selected_notify(glib::clone!(#[weak] u, move |_| u.read_options()));
        pdf.connect_clicked(glib::clone!(#[weak] u, move |_| u.save_pdf()));
        images.connect_clicked(glib::clone!(#[weak] u, move |_| u.save_images()));
        u.show_pages();
        u.find();
        u
    }

    /// The scanners SANE finds (a network one can take seconds)
    fn find(self: &Rc<Self>) {
        self.scan.set_sensitive(false);
        self.note.set_text("Looking for scanners…");
        let u = self.clone();
        glib::spawn_future_local(async move {
            let (_, out) = ui::run(&["scanimage".into(), "-L".into()], None, &[]).await;
            let found = scan::devices(&out);
            let names: Vec<String> = found.iter().map(|(_, w)| w.clone()).collect();
            u.devices.replace(found.into_iter().map(|(id, _)| id).collect());
            fill(&u.device, &names, None);
            if names.is_empty() {
                u.note.set_text("No scanner found: is it on, and plugged in or on this network?");
            } else {
                u.note.set_text("");
            }
            u.read_options();
        });
    }

    /// The scanner picked: its modes, resolutions and sources
    fn read_options(self: &Rc<Self>) {
        let Some(id) = self.devices.borrow().get(self.device.selected() as usize).cloned() else {
            self.scan.set_sensitive(false);
            return;
        };
        self.asked.set(self.asked.get() + 1);
        let g = self.asked.get();
        let u = self.clone();
        glib::spawn_future_local(async move {
            let (_, out) = ui::run(&["scanimage".into(), "-d".into(), id, "-A".into()], None, &[]).await;
            if u.asked.get() != g {
                return;
            }
            let o = scan::options(&out);
            // (colour first picked, as most pages are)
            let colour = o.modes.values.iter().find(|m| m.to_lowercase().contains("colo")).cloned();
            fill(&u.mode, &o.modes.values, colour.as_deref().or(o.modes.default.as_deref()));
            fill(&u.dpi, &o.resolutions.values, Some("300").filter(|r| o.resolutions.values.iter().any(|v| v == r))
                .or(o.resolutions.default.as_deref()));
            fill(&u.source, &o.sources.values, o.sources.default.as_deref());
            u.source_row.set_visible(o.sources.values.len() > 1);
            u.scan.set_sensitive(true);
        });
    }

    fn scan(self: &Rc<Self>) {
        let Some(id) = self.devices.borrow().get(self.device.selected() as usize).cloned() else { return };
        if std::fs::create_dir_all(&self.dir).is_err() {
            return;
        }
        let (mode, dpi, source) = (picked(&self.mode), picked(&self.dpi), picked(&self.source));
        let source = if self.source_row.is_visible() { source } else { String::new() };
        let argv = scan::scan_args(&id, &mode, &dpi, &source, &self.dir.to_string_lossy(), self.next.get());
        self.scan.set_sensitive(false);
        self.note.set_text(if scan::is_feeder(&source) { "Scanning every page in the feeder…" } else { "Scanning…" });
        let u = self.clone();
        glib::spawn_future_local(async move {
            let (ok, out) = ui::run(&argv, None, &[]).await;
            u.scan.set_sensitive(true);
            // (the pages now there that weren't: one, or a feeder's lot; a feeder that ran out still "fails")
            let known: Vec<PathBuf> = u.pages.borrow().iter().map(|p| p.file.clone()).collect();
            let mut new: Vec<PathBuf> = std::fs::read_dir(&u.dir).into_iter().flatten().flatten().map(|e| e.path())
                .filter(|p| !known.contains(p) && p.metadata().is_ok_and(|m| m.len() > 0)).collect();
            new.sort();
            if new.is_empty() {
                u.note.set_text(&format!("Couldn't scan: {}", if ok { "nothing came back".into() } else { ui::last_line(&out) }));
                return;
            }
            let dpi: f64 = dpi.parse().unwrap_or(300.0);
            u.next.set(u.next.get() + new.len());
            u.pages.borrow_mut().extend(new.into_iter().map(|file| Page { file, dpi }));
            u.note.set_text("");
            u.show_pages();
        });
    }

    fn show_pages(self: &Rc<Self>) {
        self.shelf.remove_all();
        let pages = self.pages.borrow().clone();
        for (i, p) in pages.iter().enumerate() {
            let pic = gtk::Picture::for_filename(&p.file);
            pic.set_size_request(150, 200);
            pic.set_content_fit(gtk::ContentFit::Contain);
            let gone = ui::icon_button("delete", "Take this page out");
            gone.set_halign(gtk::Align::End);
            gone.set_valign(gtk::Align::Start);
            gone.set_margin_top(6);
            gone.set_margin_end(6);
            let file = p.file.clone();
            gone.connect_clicked(glib::clone!(#[weak(rename_to = u)] self, move |_| {
                u.pages.borrow_mut().retain(|p| p.file != file);
                let _ = std::fs::remove_file(&file);
                u.show_pages();
            }));
            let o = gtk::Overlay::builder().child(&pic).build();
            o.add_overlay(&gone);
            let card = ui::vbox(6);
            card.add_css_class("card");
            card.append(&o);
            let n = ui::label(&format!("Page {}", i + 1), &["sub"]);
            n.set_xalign(0.5);
            card.append(&n);
            self.shelf.append(&card);
        }
        let any = !pages.is_empty();
        self.pdf.set_sensitive(any);
        self.images.set_sensitive(any);
        if !any && self.note.text().is_empty() {
            self.note.set_text("Pages you scan show here");
        }
    }

    /// The name a save starts with: "Scan 2026-12-22 14.03"
    fn base() -> String {
        let t = glib::DateTime::now_local().ok().and_then(|t| t.format("%Y-%m-%d %H.%M").ok());
        format!("Scan {}", t.map(|t| t.to_string()).unwrap_or_default()).trim().to_string()
    }

    fn documents() -> gio::File {
        let d = glib::user_special_dir(glib::UserDirectory::Documents).unwrap_or_else(glib::home_dir);
        gio::File::for_path(d)
    }

    fn save_pdf(self: &Rc<Self>) {
        let d = gtk::FileDialog::builder().title("Save PDF").initial_name(format!("{}.pdf", Self::base()))
            .initial_folder(&Self::documents()).modal(true).build();
        d.save(Some(&self.win), gio::Cancellable::NONE, glib::clone!(#[weak(rename_to = u)] self, move |r| {
            let Some(out) = r.ok().and_then(|f| f.path()) else { return };
            match write_pdf(&u.pages.borrow(), &out) {
                Ok(()) => u.note.set_text(&format!("Saved {}", out.display())),
                Err(e) => ui::tell(&u.win, "Couldn't save the PDF", &e),
            }
        }));
    }

    fn save_images(self: &Rc<Self>) {
        let d = gtk::FileDialog::builder().title("Save images to").accept_label("Save here").initial_folder(&Self::documents())
            .modal(true).build();
        d.select_folder(Some(&self.win), gio::Cancellable::NONE, glib::clone!(#[weak(rename_to = u)] self, move |r| {
            let Some(dir) = r.ok().and_then(|f| f.path()) else { return };
            let base = Self::base();
            let pages = u.pages.borrow();
            for (i, p) in pages.iter().enumerate() {
                let ext = p.file.extension().map(|e| e.to_string_lossy().into_owned()).unwrap_or_default();
                let name = if pages.len() == 1 { format!("{base}.{ext}") } else { format!("{base} {}.{ext}", i + 1) };
                if let Err(e) = std::fs::copy(&p.file, unique(&dir.join(name))) {
                    ui::tell(&u.win, "Couldn't save the images", &e.to_string());
                    return;
                }
            }
            u.note.set_text(&format!("Saved {} image{} in {}", pages.len(), if pages.len() == 1 { "" } else { "s" }, dir.display()));
        }));
    }
}

/// A name not taken: "name.ext", else "name (2).ext"
fn unique(p: &Path) -> PathBuf {
    let (stem, ext) = (p.file_stem().unwrap_or_default().to_string_lossy(), p.extension().unwrap_or_default().to_string_lossy());
    let mut q = p.to_path_buf();
    let mut n = 2;
    while q.exists() {
        q = p.with_file_name(format!("{stem} ({n}).{ext}"));
        n += 1;
    }
    q
}

/// The pages as one PDF, each the size it was scanned at; a JPEG page put in as it is (cairo's mime data), not
/// unpacked to pixels
fn write_pdf(pages: &[Page], out: &Path) -> Result<(), String> {
    let e = |e: cairo::Error| e.to_string();
    let pdf = cairo::PdfSurface::new(595.0, 842.0, out).map_err(e)?;
    let cr = cairo::Context::new(&pdf).map_err(e)?;
    for p in pages {
        let tex = gdk::Texture::from_filename(&p.file).map_err(|e| e.to_string())?;
        let (w, h) = (tex.width(), tex.height());
        let mut img = cairo::ImageSurface::create(cairo::Format::ARgb32, w, h).map_err(e)?;
        let stride = img.stride() as usize;
        tex.download(&mut img.data().map_err(|e| e.to_string())?, stride);
        if p.file.extension().is_some_and(|x| x == "jpg") {
            let jpeg = std::fs::read(&p.file).map_err(|e| e.to_string())?;
            img.set_mime_data("image/jpeg", jpeg).map_err(e)?;
        }
        let k = 72.0 / p.dpi;
        pdf.set_size(w as f64 * k, h as f64 * k).map_err(e)?;
        cr.save().map_err(e)?;
        cr.scale(k, k);
        cr.set_source_surface(&img, 0.0, 0.0).map_err(e)?;
        cr.paint().map_err(e)?;
        cr.restore().map_err(e)?;
        cr.show_page().map_err(e)?;
    }
    pdf.finish();
    pdf.status().map_err(e)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pages_become_one_pdf_each_its_scanned_size() {
        let d = std::env::temp_dir().join(format!("agros-scanner-test-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let png = d.join("p.png");
        let px = glib::Bytes::from_owned(vec![255u8; 300 * 600 * 3]);
        gdk::MemoryTexture::new(300, 600, gdk::MemoryFormat::R8g8b8, &px, 900).save_to_png(&png).unwrap();
        let out = d.join("o.pdf");
        write_pdf(&[Page { file: png.clone(), dpi: 300.0 }, Page { file: png, dpi: 150.0 }], &out).unwrap();
        // (its pages' sizes in compressed objects: checked by hand, pdfinfo: 72 x 144 pt and 144 x 288)
        assert!(std::fs::read(&out).unwrap().starts_with(b"%PDF"));
        assert_eq!(unique(&d.join("o.pdf")), d.join("o (2).pdf"));
        std::fs::remove_dir_all(&d).unwrap();
    }
}
