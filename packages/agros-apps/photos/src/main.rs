//! Photos: AgrOS's picture viewer and editor (in gThumb's place), in Caelestia's style, after Windows' Photos. A
//! picture opened shows with the others in its folder (the arrows go through them); zoomed with the wheel, a pinch or
//! the keys, dragged about; animated GIFs play; a slideshow; its details beside it; sent to the Recycle Bin, copied,
//! set as the desktop's background, shown in its folder. Edit (edit.rs): turned, flipped, cropped, its light and
//! colour adjusted, resized; saved over it or as a copy. gdk-pixbuf reads them (with glycin, what it has loaders for:
//! JPEG, PNG, WebP, GIF, TIFF, HEIC, AVIF, SVG, cameras' RAW...).

mod crop;
mod edit;
mod pixels;

use agros_theme::ui;
use gtk::{gdk, gdk_pixbuf::PixbufAnimation, gio, glib, prelude::*};
use pixels::Raw;
use std::{
    cell::{Cell, RefCell},
    path::PathBuf,
    rc::{Rc, Weak},
    time::Duration,
};

const APP_ID: &str = "org.agros.Photos";
/// How far a step zooms, and how far it can go
const STEP: f64 = 1.25;
const ZOOM: (f64, f64) = (0.02, 32.0);
const SLIDE: Duration = Duration::from_secs(4);

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).flags(gio::ApplicationFlags::HANDLES_OPEN).build();
    app.connect_startup(|app| {
        agros_theme::install();
        for (action, keys) in [
            ("win.open", &["<Control>o"][..]),
            ("win.close", &["<Control>w", "<Control>q"]),
            ("win.copy", &["<Control>c"]),
            ("win.edit", &["e", "<Control>e"]),
            ("win.rotate", &["<Control>r"]),
            ("win.rotate-left", &["<Control><Shift>r"]),
            ("win.slideshow", &["F5"]),
            ("win.info", &["i", "<Alt>Return"]),
        ] {
            app.set_accels_for_action(action, keys);
        }
    });
    app.connect_activate(|app| viewer(app).win.present());
    app.connect_open(|app, files, _| {
        let v = viewer(app);
        v.win.present();
        v.open(files);
    });
    app.run()
}

thread_local! {
    static VIEWER: RefCell<Weak<Viewer>> = const { RefCell::new(Weak::new()) };
}

/// The one window (a picture opened again shows in it)
fn viewer(app: &gtk::Application) -> Rc<Viewer> {
    if let Some(v) = VIEWER.with_borrow(|v| v.upgrade()) {
        return v;
    }
    let v = Viewer::new(app);
    VIEWER.with_borrow_mut(|w| *w = Rc::downgrade(&v));
    v
}

struct Viewer {
    win: gtk::ApplicationWindow,
    stack: gtk::Stack,
    top: gtk::CenterBox,
    scroller: gtk::ScrolledWindow,
    fixed: gtk::Fixed,
    pic: gtk::Picture,
    name: gtk::Label,
    count: gtk::Label,
    zoom_btn: gtk::Button,
    info: gtk::Revealer,
    details: gtk::Box,
    prev: gtk::Button,
    next: gtk::Button,
    note: gtk::Label,
    content: gtk::Box,
    files: RefCell<Vec<gio::File>>,
    at: Cell<usize>,
    raw: RefCell<Option<Raw>>,
    shown: RefCell<Option<gdk::Texture>>,
    /// The zoom (1: a picture's pixel a screen's), and whether it follows the window (fit)
    zoom: Cell<f64>,
    fit: Cell<bool>,
    /// A zoom's point kept under the pointer, per axis: where it now is in the picture shown, and the pointer
    anchor: Cell<[Option<(f64, f64)>; 2]>,
    pointer: Cell<(f64, f64)>,
    seq: Cell<u32>,
    anim: RefCell<Option<glib::SourceId>>,
    slides: RefCell<Option<glib::SourceId>>,
    note_off: RefCell<Option<glib::SourceId>>,
    editor: RefCell<Option<Rc<edit::Editor>>>,
}

impl Viewer {
    fn new(app: &gtk::Application) -> Rc<Viewer> {
        // The picture: in a Fixed (which gives it exactly its size request, where place() puts it), in a scrolled view
        let pic = gtk::Picture::builder().content_fit(gtk::ContentFit::Fill).can_shrink(true).build();
        let fixed = gtk::Fixed::new();
        fixed.put(&pic, 0.0, 0.0);
        let scroller = gtk::ScrolledWindow::builder().child(&fixed).hexpand(true).vexpand(true).build();
        let prev = ui::icon_button("chevron_left", "Previous (Left)");
        let next = ui::icon_button("chevron_right", "Next (Right)");
        for (b, a) in [(&prev, gtk::Align::Start), (&next, gtk::Align::End)] {
            b.add_css_class("nav");
            b.set_halign(a);
            b.set_valign(gtk::Align::Center);
            b.set_margin_start(12);
            b.set_margin_end(12);
        }
        let note = ui::label("", &["note"]);
        note.set_halign(gtk::Align::Center);
        note.set_valign(gtk::Align::End);
        note.set_visible(false);
        let view = gtk::Overlay::builder().child(&scroller).build();
        view.add_overlay(&prev);
        view.add_overlay(&next);
        view.add_overlay(&note);

        let empty = ui::vbox(12);
        empty.set_valign(gtk::Align::Center);
        empty.set_halign(gtk::Align::Center);
        let i = ui::icon("photo_library");
        i.add_css_class("big");
        empty.append(&i);
        let t = ui::label("Open a picture", &["title"]);
        t.set_xalign(0.5);
        empty.append(&t);
        let s = ui::label("Or drop one here", &["sub"]);
        s.set_xalign(0.5);
        empty.append(&s);
        let open = ui::button("Open…", &["filled"]);
        open.set_halign(gtk::Align::Center);
        open.set_action_name(Some("win.open"));
        empty.append(&open);

        let stack = gtk::Stack::builder().transition_type(gtk::StackTransitionType::Crossfade).vexpand(true).hexpand(true).build();
        stack.add_named(&empty, Some("empty"));
        let stage = ui::vbox(0);
        stage.add_css_class("card");
        stage.add_css_class("stage");
        stage.set_overflow(gtk::Overflow::Hidden);
        stage.append(&view);
        stack.add_named(&stage, Some("view"));

        // The bar: its name; the zoom; what can be done with it
        let name = ui::label("", &[]);
        name.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
        name.set_width_chars(10);
        let count = ui::label("", &["sub"]);
        let start = ui::hbox(12);
        start.append(&name);
        start.append(&count);
        let out = ui::icon_button("zoom_out", "Zoom out (-)");
        let zoom_btn = ui::button("100%", &["flat", "mono"]);
        zoom_btn.set_tooltip_text(Some("Fit the window, or 100% (0, 1)"));
        zoom_btn.set_valign(gtk::Align::Center);
        let into = ui::icon_button("zoom_in", "Zoom in (+)");
        let zoom = ui::hbox(0);
        for b in [&out, &zoom_btn, &into] {
            b.add_css_class("flat");
            zoom.append(b);
        }
        let rotate = ui::icon_button("rotate_right", "Turn (Ctrl+R)");
        rotate.set_action_name(Some("win.rotate"));
        let edit_btn = ui::button("Edit", &["tonal"]);
        edit_btn.set_tooltip_text(Some("Crop, turn, adjust or resize it (E)"));
        edit_btn.set_action_name(Some("win.edit"));
        edit_btn.set_valign(gtk::Align::Center);
        let delete = ui::icon_button("delete", "Send to the Recycle Bin (Delete)");
        delete.set_action_name(Some("win.delete"));
        let info_btn = ui::icon_button("info", "Details (I)");
        info_btn.set_action_name(Some("win.info"));
        let menu = gio::Menu::new();
        let sec = gio::Menu::new();
        sec.append(Some("Copy"), Some("win.copy"));
        sec.append(Some("Set as desktop background"), Some("win.wallpaper"));
        sec.append(Some("Show in folder"), Some("win.folder"));
        sec.append(Some("Open with…"), Some("win.open-with"));
        menu.append_section(None, &sec);
        let sec = gio::Menu::new();
        sec.append(Some("Slideshow"), Some("win.slideshow"));
        sec.append(Some("Full screen"), Some("win.fullscreen"));
        sec.append(Some("Open…"), Some("win.open"));
        menu.append_section(None, &sec);
        let more = gtk::MenuButton::builder().child(&ui::icon("more_vert")).tooltip_text("More").menu_model(&menu).valign(gtk::Align::Center).build();
        let end = ui::hbox(4);
        end.append(&rotate);
        end.append(&edit_btn);
        end.append(&delete);
        end.append(&info_btn);
        end.append(&more);
        for b in [rotate.upcast_ref::<gtk::Widget>(), delete.upcast_ref(), info_btn.upcast_ref(), more.upcast_ref()] {
            b.add_css_class("flat");
        }
        let top = gtk::CenterBox::new();
        top.set_start_widget(Some(&start));
        top.set_center_widget(Some(&zoom));
        top.set_end_widget(Some(&end));

        let details = ui::vbox(4);
        let side = ui::vbox(0);
        side.add_css_class("card");
        side.add_css_class("details");
        side.append(&gtk::ScrolledWindow::builder().child(&details).hscrollbar_policy(gtk::PolicyType::Never).vexpand(true).build());
        let info = gtk::Revealer::builder().child(&side).transition_type(gtk::RevealerTransitionType::SlideLeft).build();
        let main = ui::hbox(12);
        main.append(&stack);
        main.append(&info);
        let content = ui::vbox(12);
        content.append(&top);
        content.append(&main);
        let win = ui::window(app, "Photos", 1100, 740, &content);
        ui::app_css(&win, ".stage { background-color: black; }
            .big { font-size: 64pt; color: @outline; }
            button.nav { min-width: 48px; min-height: 48px; background-color: alpha(@surfaceContainer, 0.7); }
            .note { background-color: @inverseSurface; color: @inverseOnSurface; border-radius: 16px; padding: 8px 16px; margin: 16px; }
            .details { padding: 16px; min-width: 280px; }
            .details .key { color: @outline; font-size: 11pt; margin-top: 8px; }
            .tools { padding: 0 8px; }
            .tools .slider { background-color: @surfaceContainer; border-radius: 16px; padding: 8px 16px; }
            .tools .slider scale highlight { background-color: transparent; }
            window.fullscreen .page { margin: 0; border-radius: 0; background-color: black; }
            window.fullscreen .stage { border-radius: 0; }");

        let v = Rc::new(Viewer {
            win,
            stack,
            top,
            scroller,
            fixed,
            pic,
            name,
            count,
            zoom_btn: zoom_btn.clone(),
            info,
            details,
            prev: prev.clone(),
            next: next.clone(),
            note,
            content,
            files: RefCell::new(Vec::new()),
            at: Cell::new(0),
            raw: RefCell::new(None),
            shown: RefCell::new(None),
            zoom: Cell::new(1.0),
            fit: Cell::new(true),
            anchor: Cell::new([None, None]),
            pointer: Cell::new((0.0, 0.0)),
            seq: Cell::new(0),
            anim: RefCell::new(None),
            slides: RefCell::new(None),
            note_off: RefCell::new(None),
            editor: RefCell::new(None),
        });
        ui::keep_alive(&v.win, v.clone());
        prev.connect_clicked(glib::clone!(#[weak] v, move |_| v.step(-1)));
        next.connect_clicked(glib::clone!(#[weak] v, move |_| v.step(1)));
        out.connect_clicked(glib::clone!(#[weak] v, move |_| v.zoom_by(1.0 / STEP, None)));
        into.connect_clicked(glib::clone!(#[weak] v, move |_| v.zoom_by(STEP, None)));
        zoom_btn.connect_clicked(glib::clone!(#[weak] v, move |_| {
            if v.fit.get() { v.set_zoom(1.0, None) } else { v.fit_now() }
        }));
        v.win.connect_fullscreened_notify(glib::clone!(#[weak] v, move |_| v.fullscreen_changed()));
        // (the view resized: a fitted picture fits again; a zoom's point put back under the pointer)
        for (i, adj) in [v.scroller.hadjustment(), v.scroller.vadjustment()].into_iter().enumerate() {
            adj.connect_changed(glib::clone!(#[weak] v, move |a| v.adjusted(i, a)));
        }
        v.actions();
        v.input();
        v.go(0);
        v
    }

    fn actions(self: &Rc<Self>) {
        let add = |name: &str, f: fn(&Rc<Viewer>)| {
            let a = gio::SimpleAction::new(name, None);
            let w = Rc::downgrade(self);
            let always = name == "close";
            a.connect_activate(move |_, _| {
                // (the editor open: nothing but closing the window, so a picture isn't deleted or swapped under it)
                if let Some(v) = w.upgrade()
                    && (always || v.editor.borrow().is_none())
                {
                    f(&v);
                }
            });
            self.win.add_action(&a);
        };
        add("open", |v| v.pick());
        add("close", |v| v.win.close());
        add("edit", |v| v.edit(0));
        add("rotate", |v| v.edit(1));
        add("rotate-left", |v| v.edit(3));
        add("delete", |v| v.delete());
        add("copy", |v| v.copy());
        add("wallpaper", |v| v.wallpaper());
        add("folder", |v| v.show_in_folder());
        add("open-with", |v| v.open_with());
        add("slideshow", |v| v.slideshow());
        add("fullscreen", |v| v.toggle_full());
        add("info", |v| v.info.set_reveal_child(!v.info.reveals_child() && !v.win.is_fullscreen() && v.editor.borrow().is_none()));
    }

    fn input(self: &Rc<Self>) {
        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(glib::clone!(#[weak(rename_to = v)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            let ctrl = m.contains(gdk::ModifierType::CONTROL_MASK);
            let shift = m.contains(gdk::ModifierType::SHIFT_MASK);
            let ed = v.editor.borrow().clone();
            if let Some(ed) = ed {
                match k {
                    gdk::Key::Escape => ed.escape(),
                    gdk::Key::s | gdk::Key::S if ctrl && shift => ed.save_copy(),
                    gdk::Key::s if ctrl => ed.save_over(),
                    gdk::Key::r | gdk::Key::R if ctrl => {
                        if shift { ed.turn_left() } else { ed.turn_right() }
                    }
                    _ => return glib::Propagation::Proceed,
                }
                return glib::Propagation::Stop;
            }
            if ctrl || m.contains(gdk::ModifierType::ALT_MASK) {
                return glib::Propagation::Proceed;
            }
            // (a slideshow: any key stops it; Escape does only that)
            if v.slides.borrow().is_some() {
                v.stop_slides();
                if k == gdk::Key::Escape {
                    return glib::Propagation::Stop;
                }
            }
            match k {
                gdk::Key::Left | gdk::Key::Page_Up | gdk::Key::BackSpace => v.step(-1),
                gdk::Key::Right | gdk::Key::Page_Down | gdk::Key::space => v.step(1),
                gdk::Key::Home => v.go(0),
                gdk::Key::End => v.go(v.files.borrow().len().saturating_sub(1)),
                gdk::Key::plus | gdk::Key::equal | gdk::Key::KP_Add => v.zoom_by(STEP, None),
                gdk::Key::minus | gdk::Key::KP_Subtract => v.zoom_by(1.0 / STEP, None),
                gdk::Key::_0 | gdk::Key::KP_0 => v.fit_now(),
                gdk::Key::_1 | gdk::Key::KP_1 => v.set_zoom(1.0, None),
                gdk::Key::Delete | gdk::Key::KP_Delete => v.delete(),
                gdk::Key::f | gdk::Key::F11 => v.toggle_full(),
                gdk::Key::Escape if v.win.is_fullscreen() => v.win.unfullscreen(),
                _ => return glib::Propagation::Proceed,
            }
            glib::Propagation::Stop
        }));
        self.win.add_controller(keys);

        // The wheel zooms (as Windows' Photos), at the pointer
        let scroll = gtk::EventControllerScroll::new(gtk::EventControllerScrollFlags::VERTICAL);
        scroll.connect_scroll(glib::clone!(#[weak(rename_to = v)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, _, dy| {
            if dy != 0.0 {
                v.zoom_by(STEP.powf(-dy), Some(v.pointer.get()));
            }
            glib::Propagation::Stop
        }));
        self.scroller.add_controller(scroll);
        let motion = gtk::EventControllerMotion::new();
        motion.connect_motion(glib::clone!(#[weak(rename_to = v)] self, move |_, x, y| v.pointer.set((x, y))));
        self.scroller.add_controller(motion);
        let pinch = gtk::GestureZoom::new();
        let from = Rc::new(Cell::new(1.0));
        pinch.connect_begin(glib::clone!(#[weak(rename_to = v)] self, #[strong] from, move |_, _| from.set(v.zoom.get())));
        pinch.connect_scale_changed(glib::clone!(#[weak(rename_to = v)] self, move |g, s| {
            v.set_zoom(from.get() * s, g.bounding_box_center());
        }));
        self.scroller.add_controller(pinch);
        // (dragged with the pointer, when it's bigger than the view)
        let drag = gtk::GestureDrag::new();
        let start = Rc::new(Cell::new((0.0, 0.0)));
        drag.connect_drag_begin(glib::clone!(#[weak(rename_to = v)] self, #[strong] start, move |_, _, _| {
            start.set((v.scroller.hadjustment().value(), v.scroller.vadjustment().value()));
        }));
        drag.connect_drag_update(glib::clone!(#[weak(rename_to = v)] self, move |_, dx, dy| {
            let (x, y) = start.get();
            v.scroller.hadjustment().set_value(x - dx);
            v.scroller.vadjustment().set_value(y - dy);
        }));
        self.scroller.add_controller(drag);
        let click = gtk::GestureClick::new();
        click.connect_pressed(glib::clone!(#[weak(rename_to = v)] self, move |_, n, _, _| {
            v.stop_slides();
            if n == 2 {
                v.toggle_full();
            }
        }));
        self.scroller.add_controller(click);

        let drop = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY);
        drop.connect_drop(glib::clone!(#[weak(rename_to = v)] self, #[upgrade_or] false, move |_, val, _, _| {
            let Ok(list) = val.get::<gdk::FileList>() else { return false };
            if v.editor.borrow().is_some() {
                return false;
            }
            v.open(&list.files());
            true
        }));
        self.win.add_controller(drop);
    }

    // The pictures

    /// Pictures opened: one shown among its folder's; several, just those; a folder, its pictures
    fn open(self: &Rc<Self>, files: &[gio::File]) {
        if self.editor.borrow().is_some() {
            return;
        }
        let (list, at) = match files {
            [one] if is_dir(one) => (pictures_in(one), 0),
            [one] => {
                let list = one.parent().map(|d| pictures_in(&d)).unwrap_or_default();
                match list.iter().position(|f| f.equal(one)) {
                    Some(i) => (list, i),
                    // (one its folder's listing hasn't: a name that isn't a picture's, a folder it can't list)
                    None => (vec![one.clone()], 0),
                }
            }
            many => (many.iter().filter(|f| !is_dir(f)).cloned().collect(), 0),
        };
        self.files.replace(list);
        self.go(at);
    }

    fn pick(self: &Rc<Self>) {
        let filter = gtk::FileFilter::new();
        filter.set_name(Some("Pictures"));
        filter.add_mime_type("image/*");
        let filters = gio::ListStore::new::<gtk::FileFilter>();
        filters.append(&filter);
        let d = gtk::FileDialog::builder().title("Open a picture").modal(true).filters(&filters).build();
        if let Some(dir) = glib::user_special_dir(glib::UserDirectory::Pictures) {
            d.set_initial_folder(Some(&gio::File::for_path(dir)));
        }
        let v = self.clone();
        d.open_multiple(Some(&self.win), gio::Cancellable::NONE, move |r| {
            if let Ok(m) = r {
                let files: Vec<gio::File> = m.iter::<gio::File>().filter_map(Result::ok).collect();
                v.open(&files);
            }
        });
    }

    fn current(&self) -> Option<gio::File> {
        self.files.borrow().get(self.at.get()).cloned()
    }

    fn step(self: &Rc<Self>, by: isize) {
        let n = self.files.borrow().len() as isize;
        if n > 1 {
            // (round from the last to the first, as Windows' Photos)
            self.go((self.at.get() as isize + by).rem_euclid(n) as usize);
        }
    }

    /// The picture `i` loaded (in a thread) and shown, fitted
    fn go(self: &Rc<Self>, i: usize) {
        self.stop_anim();
        let seq = self.seq.get() + 1;
        self.seq.set(seq);
        let Some(f) = self.files.borrow().get(i).cloned() else {
            self.stack.set_visible_child_name("empty");
            self.name.set_text("");
            self.count.set_text("");
            self.win.set_title(Some("Photos"));
            self.raw.replace(None);
            self.shown.replace(None);
            self.update_nav();
            ui::clear(&self.details);
            return;
        };
        self.at.set(i);
        let title = f.basename().map(|b| b.to_string_lossy().into_owned()).unwrap_or_default();
        self.name.set_text(&title);
        self.name.set_tooltip_text(f.path().as_deref().and_then(|p| p.to_str()));
        let n = self.files.borrow().len();
        self.count.set_text(&if n > 1 { format!("{} of {n}", i + 1) } else { String::new() });
        self.win.set_title(Some(&format!("{title} - Photos")));
        self.stack.set_visible_child_name("view");
        self.update_nav();
        let Some(path) = f.path() else {
            self.say("Only pictures on this computer (or a drive mounted in it) can be shown");
            return;
        };
        let v = self.clone();
        glib::spawn_future_local(async move {
            let p = path.clone();
            let r = gio::spawn_blocking(move || pixels::load(&p).map(|pb| Raw::of(&pb))).await.unwrap_or_else(|_| Err("It stopped loading".into()));
            if v.seq.get() != seq {
                return;
            }
            match r {
                Ok(raw) => {
                    let t = raw.texture();
                    v.raw.replace(Some(raw));
                    v.show(&t);
                    v.fit_now();
                    v.animate(&path, seq);
                }
                Err(e) => {
                    v.raw.replace(None);
                    v.shown.replace(None);
                    v.pic.set_paintable(gdk::Paintable::NONE);
                    v.say(&format!("Couldn't open {title}: {e}"));
                }
            }
            v.update_nav();
            v.fill_details();
        });
    }

    fn show(&self, t: &gdk::Texture) {
        self.pic.set_paintable(Some(t));
        self.shown.replace(Some(t.clone()));
    }

    /// A GIF (or WebP) of more than one frame played
    fn animate(self: &Rc<Self>, path: &std::path::Path, seq: u32) {
        let ct = gio::content_type_guess(Some(path), None).0;
        if !(gio::content_type_is_a(&ct, "image/gif") || gio::content_type_is_a(&ct, "image/webp")) {
            return;
        }
        let Ok(a) = PixbufAnimation::from_file(path) else { return };
        if a.is_static_image() {
            return;
        }
        fn frame(v: &Rc<Viewer>, it: gtk::gdk_pixbuf::PixbufAnimationIter, seq: u32) {
            if v.seq.get() != seq {
                return;
            }
            v.show(&Raw::of(&it.pixbuf()).texture());
            let delay = it.delay_time().unwrap_or(Duration::from_millis(100)).max(Duration::from_millis(20));
            let w = Rc::downgrade(v);
            let id = glib::timeout_add_local_once(delay, move || {
                let Some(v) = w.upgrade() else { return };
                v.anim.take();
                it.advance(std::time::SystemTime::now());
                frame(&v, it, seq);
            });
            v.anim.replace(Some(id));
        }
        frame(self, a.iter(Some(std::time::SystemTime::now())), seq);
    }
    fn stop_anim(&self) {
        if let Some(s) = self.anim.take() {
            s.remove();
        }
    }

    /// The arrows with more than one picture; what needs a picture with one shown
    fn update_nav(&self) {
        let many = self.files.borrow().len() > 1;
        self.prev.set_visible(many);
        self.next.set_visible(many);
        let one = self.current().is_some();
        let loaded = self.raw.borrow().is_some();
        for (a, on) in [
            ("edit", loaded),
            ("rotate", loaded),
            ("rotate-left", loaded),
            ("copy", loaded),
            ("delete", one),
            ("wallpaper", one),
            ("folder", one),
            ("open-with", one),
            ("slideshow", many),
            ("fullscreen", one),
            ("info", one),
        ] {
            if let Some(a) = self.win.lookup_action(a).and_downcast::<gio::SimpleAction>() {
                a.set_enabled(on);
            }
        }
    }

    // Zoom

    fn size(&self) -> (f64, f64) {
        self.shown.borrow().as_ref().map(|t| (t.width() as f64, t.height() as f64)).unwrap_or((1.0, 1.0))
    }
    /// Screen pixels per window pixel (the monitor's scale), so 100% is a picture's pixel a screen's
    fn scale(&self) -> f64 {
        self.win.surface().map(|s| s.scale()).unwrap_or(1.0).max(0.25)
    }

    /// The zoom that fits it in the view (no bigger than 100%)
    fn fit_zoom(&self) -> f64 {
        let (w, h) = self.size();
        let (vw, vh) = (self.scroller.width() as f64, self.scroller.height() as f64);
        if vw <= 1.0 || vh <= 1.0 {
            return 1.0;
        }
        (vw * self.scale() / w).min(vh * self.scale() / h).min(1.0)
    }

    fn fit_now(&self) {
        self.fit.set(true);
        self.apply(self.fit_zoom(), None);
    }

    fn zoom_by(&self, k: f64, at: Option<(f64, f64)>) {
        self.set_zoom(self.zoom.get() * k, at);
    }

    /// Zoomed to `z` (clamped), the point under `at` (else the middle) kept there; zoomed out past fitting, it fits
    fn set_zoom(&self, z: f64, at: Option<(f64, f64)>) {
        if self.shown.borrow().is_none() {
            return;
        }
        let z = z.clamp(ZOOM.0, ZOOM.1);
        if z < self.zoom.get() && z <= self.fit_zoom() {
            self.fit_now();
            return;
        }
        self.fit.set(false);
        self.apply(z, at);
    }

    fn apply(&self, z: f64, at: Option<(f64, f64)>) {
        let (w, h) = self.size();
        let (vw, vh) = (self.scroller.width() as f64, self.scroller.height() as f64);
        let (px, py) = at.unwrap_or((vw / 2.0, vh / 2.0));
        let (ha, va) = (self.scroller.hadjustment(), self.scroller.vadjustment());
        let s = self.scale();
        let (ow, oh) = (w * self.zoom.get() / s, h * self.zoom.get() / s);
        let frac = |value: f64, p: f64, shown: f64, view: f64| {
            let off = ((view - shown) / 2.0).max(0.0);
            ((value + p - off) / shown).clamp(0.0, 1.0)
        };
        let (fx, fy) = (frac(ha.value(), px, ow, vw), frac(va.value(), py, oh, vh));
        self.zoom.set(z);
        let (nw, nh) = ((w * z / s).round().max(1.0), (h * z / s).round().max(1.0));
        self.anchor.set([Some((fx * nw, px)), Some((fy * nh, py))]);
        self.place();
        // (scrolled once the view has its new size: adjusted(), now if it already has)
        self.adjusted(0, &ha);
        self.adjusted(1, &va);
    }

    /// The view's size or the picture's changed: a fitted picture fitted again, a zoom's point put back under the
    /// pointer once the picture's that big
    fn adjusted(&self, axis: usize, a: &gtk::Adjustment) {
        if self.fit.get() && self.shown.borrow().is_some() {
            let z = self.fit_zoom();
            self.zoom.set(z);
        }
        self.place();
        let mut an = self.anchor.get();
        if let Some((at, p)) = an[axis]
            && a.upper() + 1.0 >= at
        {
            a.set_value(at - p);
            if a.upper() > a.page_size() || a.upper() <= 1.0 {
                an[axis] = None;
                self.anchor.set(an);
            }
        }
    }

    /// The picture at its zoom's size, in the middle of the view where it's smaller than it
    fn place(&self) {
        let (w, h) = self.size();
        let (z, s) = (self.zoom.get(), self.scale());
        let (nw, nh) = ((w * z / s).round().max(1.0), (h * z / s).round().max(1.0));
        let (vw, vh) = (self.scroller.width() as f64, self.scroller.height() as f64);
        let (x, y) = (((vw - nw) / 2.0).max(0.0).floor(), ((vh - nh) / 2.0).max(0.0).floor());
        if self.pic.width_request() != nw as i32 || self.pic.height_request() != nh as i32 {
            self.pic.set_size_request(nw as i32, nh as i32);
        }
        let (ox, oy) = self.fixed.child_position(&self.pic);
        if (ox, oy) != (x, y) {
            self.fixed.move_(&self.pic, x, y);
        }
        self.zoom_btn.set_label(&format!("{:.0}%", z * 100.0));
    }

    // What can be done with it

    /// The editor, the picture turned `turns` times clockwise in it already
    fn edit(self: &Rc<Self>, turns: u8) {
        let (Some(raw), Some(path)) = (self.raw.borrow().clone(), self.current().and_then(|f| f.path())) else { return };
        self.stop_slides();
        self.stop_anim();
        if self.win.is_fullscreen() {
            self.win.unfullscreen();
        }
        let w = Rc::downgrade(self);
        let ed = edit::Editor::new(&self.win, path, &raw, turns, move |saved| {
            if let Some(v) = w.upgrade() {
                v.edited(saved);
            }
        });
        if let Some(old) = self.stack.child_by_name("edit") {
            self.stack.remove(&old);
        }
        self.stack.add_named(&ed.root, Some("edit"));
        self.stack.set_visible_child_name("edit");
        self.top.set_visible(false);
        self.info.set_reveal_child(false);
        self.editor.replace(Some(ed));
    }

    /// Back from the editor: what was saved shown (a copy among its folder's), else the picture again
    fn edited(self: &Rc<Self>, saved: Option<PathBuf>) {
        self.editor.replace(None);
        self.top.set_visible(true);
        self.stack.set_visible_child_name("view");
        if let Some(old) = self.stack.child_by_name("edit") {
            self.stack.remove(&old);
        }
        match saved {
            Some(p) => {
                self.open(&[gio::File::for_path(&p)]);
                self.say("Saved");
            }
            None => {
                if let Some(p) = self.current().and_then(|f| f.path()) {
                    self.animate(&p, self.seq.get());
                }
            }
        }
    }

    /// To the Recycle Bin; the next one shown
    fn delete(self: &Rc<Self>) {
        let Some(f) = self.current() else { return };
        let v = self.clone();
        glib::spawn_future_local(async move {
            match f.trash_future(glib::Priority::DEFAULT).await {
                Ok(()) => {
                    let n = {
                        let mut files = v.files.borrow_mut();
                        if let Some(i) = files.iter().position(|x| x.equal(&f)) {
                            files.remove(i);
                        }
                        files.len()
                    };
                    v.go(v.at.get().min(n.saturating_sub(1)));
                    v.say("Moved to the Recycle Bin");
                }
                Err(e) => v.say(&format!("Couldn't delete it: {}", e.message())),
            }
        });
    }

    fn copy(&self) {
        let t = self.shown.borrow().clone();
        if let Some(t) = t {
            self.win.clipboard().set_texture(&t);
            self.say("Copied");
        }
    }

    fn wallpaper(self: &Rc<Self>) {
        let Some(p) = self.current().and_then(|f| f.path()) else { return };
        let v = self.clone();
        glib::spawn_future_local(async move {
            let argv = ["caelestia".into(), "wallpaper".into(), "set".into(), p.to_string_lossy().into_owned()];
            let (ok, out) = ui::run(&argv, None, &[]).await;
            v.say(&if ok { "Set as the desktop background".to_string() } else { format!("Couldn't set the background: {}", ui::last_line(&out)) });
        });
    }

    /// The file manager (File Explorer) shows it picked in its folder
    fn show_in_folder(&self) {
        let (Some(f), Some(conn)) = (self.current(), self.win.application().and_then(|a| a.dbus_connection())) else { return };
        conn.call(
            Some("org.freedesktop.FileManager1"),
            "/org/freedesktop/FileManager1",
            "org.freedesktop.FileManager1",
            "ShowItems",
            Some(&(vec![f.uri().to_string()], "").to_variant()),
            None,
            gio::DBusCallFlags::NONE,
            5000,
            gio::Cancellable::NONE,
            |_| {},
        );
    }

    fn open_with(&self) {
        let Some(f) = self.current() else { return };
        let l = gtk::FileLauncher::new(Some(&f));
        l.set_always_ask(true);
        l.launch(Some(&self.win), gio::Cancellable::NONE, |_| {});
    }

    /// Full screen, the next one every 4 s (round again); a key or a click stops it
    fn slideshow(self: &Rc<Self>) {
        if self.files.borrow().len() < 2 {
            return;
        }
        self.stop_slides();
        self.win.fullscreen();
        let w = Rc::downgrade(self);
        let id = glib::timeout_add_local(SLIDE, move || {
            let Some(v) = w.upgrade() else { return glib::ControlFlow::Break };
            v.step(1);
            glib::ControlFlow::Continue
        });
        self.slides.replace(Some(id));
    }
    fn stop_slides(&self) {
        if let Some(s) = self.slides.take() {
            s.remove();
            self.win.unfullscreen();
        }
    }

    fn toggle_full(&self) {
        if self.win.is_fullscreen() {
            self.win.unfullscreen();
        } else if self.editor.borrow().is_none() && self.current().is_some() {
            self.win.fullscreen();
        }
    }

    /// Full screen: the picture alone, edge to edge, on black
    fn fullscreen_changed(&self) {
        let fs = self.win.is_fullscreen();
        let m = if fs { 0 } else { 20 };
        self.content.set_margin_top(m);
        self.content.set_margin_bottom(m);
        self.content.set_margin_start(m);
        self.content.set_margin_end(m);
        self.content.set_spacing(if fs { 0 } else { 12 });
        self.top.set_visible(!fs && self.editor.borrow().is_none());
        if fs {
            self.win.add_css_class("fullscreen");
            self.info.set_reveal_child(false);
        } else {
            self.win.remove_css_class("fullscreen");
            if let Some(s) = self.slides.take() {
                s.remove();
            }
        }
    }

    /// Its details beside it: name, pixels, size, kind, when it was changed, where it is
    fn fill_details(&self) {
        ui::clear(&self.details);
        let Some(f) = self.current() else { return };
        let info = f.query_info("standard::size,standard::content-type,time::modified", gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE).ok();
        let mut rows: Vec<(&str, String)> = vec![("Name", f.basename().map(|b| b.to_string_lossy().into_owned()).unwrap_or_default())];
        if let Some(r) = self.raw.borrow().as_ref() {
            let mp = r.w as f64 * r.h as f64 / 1e6;
            rows.push(("Dimensions", format!("{} × {} ({mp:.1} MP)", r.w, r.h)));
        }
        if let Some(i) = &info {
            rows.push(("Size", ui::size(i.size() as u64)));
            if let Some(ct) = i.content_type() {
                rows.push(("Type", gio::content_type_get_description(&ct).to_string()));
            }
            if let Some(t) = i.modification_date_time().and_then(|t| t.to_local().ok()).and_then(|t| t.format("%-d %B %Y, %H:%M").ok()) {
                rows.push(("Modified", t.to_string()));
            }
        }
        if let Some(d) = f.parent().and_then(|p| p.path()) {
            rows.push(("Folder", d.display().to_string()));
        }
        for (k, val) in rows {
            self.details.append(&ui::label(k, &["key"]));
            let l = ui::label(&val, &[]);
            l.set_wrap(true);
            l.set_wrap_mode(gtk::pango::WrapMode::WordChar);
            l.set_selectable(true);
            self.details.append(&l);
        }
    }

    /// A short message over the picture, for 3 s
    fn say(&self, text: &str) {
        self.note.set_text(text);
        self.note.set_visible(true);
        if let Some(s) = self.note_off.take() {
            s.remove();
        }
        let w = VIEWER.with_borrow(|v| v.clone());
        let id = glib::timeout_add_local_once(Duration::from_secs(3), move || {
            if let Some(v) = w.upgrade() {
                v.note_off.take();
                v.note.set_visible(false);
            }
        });
        self.note_off.replace(Some(id));
    }
}

fn is_dir(f: &gio::File) -> bool {
    f.query_file_type(gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE) == gio::FileType::Directory
}

/// A picture, by its name (as the file dialog's filter, and Media Player's)
fn is_picture(name: &std::path::Path) -> bool {
    let t = gio::content_type_guess(Some(name), None).0;
    gio::content_type_get_mime_type(&t).is_some_and(|m| m.starts_with("image/"))
}

/// A folder's pictures (by their names), in name order as File Explorer sorts them
fn pictures_in(dir: &gio::File) -> Vec<gio::File> {
    let Ok(e) = dir.enumerate_children("standard::name,standard::type", gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE) else {
        return Vec::new();
    };
    let mut v: Vec<(glib::FilenameCollationKey, gio::File)> = e
        .filter_map(Result::ok)
        .filter(|i| i.file_type() == gio::FileType::Regular)
        .filter(|i| is_picture(&i.name()))
        .map(|i| (glib::FilenameCollationKey::from(i.name().to_string_lossy().as_ref()), dir.child(i.name())))
        .collect();
    v.sort_by(|a, b| a.0.cmp(&b.0));
    v.into_iter().map(|(_, f)| f).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_folder_lists_its_pictures_in_name_order() {
        let d = std::env::temp_dir().join(format!("agros-photos-list-{}", std::process::id()));
        std::fs::create_dir_all(d.join("sub.png")).unwrap();
        for n in ["IMG 10.jpg", "IMG 2.png", "notes.txt", "clip.mp4", "IMG 3.webp"] {
            std::fs::write(d.join(n), b"").unwrap();
        }
        let names: Vec<String> = pictures_in(&gio::File::for_path(&d)).iter().filter_map(|f| f.basename()).map(|b| b.to_string_lossy().into_owned()).collect();
        assert_eq!(names, ["IMG 2.png", "IMG 3.webp", "IMG 10.jpg"]);
        std::fs::remove_dir_all(&d).unwrap();
    }
}
