//! The editor: a picture turned, flipped, cropped (a frame dragged on it, free or at a shape), its light and colour
//! adjusted and its size changed, shown as it will be saved (on a smaller copy, so the sliders follow at once); saved
//! over it or as a copy, at full size, without blocking the window.

use crate::{
    crop::{self, Handle},
    pixels::{self, Adjust, Edits, Raw},
};
use agros_theme::ui;
use gtk::{
    gdk_pixbuf::{InterpType, Pixbuf},
    gio, glib,
    prelude::*,
};
use std::{
    cell::{Cell, RefCell},
    path::PathBuf,
    rc::Rc,
};

/// The shapes a crop can be kept at: name, width over height (0: free, -1: the picture's own)
const SHAPES: &[(&str, f64)] = &[
    ("Free", 0.0),
    ("Original", -1.0),
    ("Square", 1.0),
    ("4:3", 4.0 / 3.0),
    ("3:2", 1.5),
    ("16:9", 16.0 / 9.0),
    ("3:4", 0.75),
    ("2:3", 2.0 / 3.0),
    ("9:16", 9.0 / 16.0),
];
/// The preview's longest side
const PREVIEW: i32 = 1600;
/// The picture's margin in its card, so the crop frame's handles at its edges can be taken
const INSET: i32 = 24;

type Slider = (gtk::Scale, fn(&mut Adjust) -> &mut f64);

pub struct Editor {
    pub root: gtk::Box,
    win: gtk::ApplicationWindow,
    path: PathBuf,
    /// The picture's own size (turned as its camera said)
    full: (i32, i32),
    base: Pixbuf,
    oriented: RefCell<Pixbuf>,
    edits: RefCell<Edits>,
    pic: gtk::Picture,
    area: gtk::DrawingArea,
    shape: gtk::DropDown,
    sliders: Vec<Slider>,
    width: gtk::SpinButton,
    height: gtk::SpinButton,
    quiet: Cell<bool>,
    grabbed: Cell<Option<(Handle, [f64; 4])>>,
    due: Cell<bool>,
    status: gtk::Label,
    /// Called when it's done: None cancelled, else where it was saved
    done: Box<dyn Fn(Option<PathBuf>)>,
}

impl Editor {
    pub fn new(win: &gtk::ApplicationWindow, path: PathBuf, raw: &Raw, turns: u8, done: impl Fn(Option<PathBuf>) + 'static) -> Rc<Editor> {
        let pb = raw.pixbuf();
        let long = pb.width().max(pb.height());
        let base = if long > PREVIEW {
            let k = PREVIEW as f64 / long as f64;
            pb.scale_simple(((pb.width() as f64 * k).round() as i32).max(1), ((pb.height() as f64 * k).round() as i32).max(1), InterpType::Bilinear).unwrap_or(pb.clone())
        } else {
            pb.clone()
        };

        let cancel = ui::button("Cancel", &["flat"]);
        let left = ui::icon_button("rotate_left", "Turn left (Ctrl+Shift+R)");
        let right = ui::icon_button("rotate_right", "Turn right (Ctrl+R)");
        let fliph = ui::icon_button("flip", "Mirror left to right");
        let flipv = ui::icon_button("swap_vert", "Mirror top to bottom");
        let reset = ui::icon_button("restart_alt", "Undo every change");
        for b in [&left, &right, &fliph, &flipv, &reset] {
            b.add_css_class("flat");
        }
        let names: Vec<&str> = SHAPES.iter().map(|s| s.0).collect();
        let shape = gtk::DropDown::from_strings(&names);
        shape.set_tooltip_text(Some("The crop's shape"));
        shape.set_valign(gtk::Align::Center);
        let tools = ui::hbox(4);
        for w in [left.upcast_ref::<gtk::Widget>(), right.upcast_ref(), fliph.upcast_ref(), flipv.upcast_ref(), shape.upcast_ref(), reset.upcast_ref()] {
            tools.append(w);
        }
        let copy = ui::button("Save a copy", &["filled"]);
        let save = ui::button("Save", &["tonal"]);
        let can_save = pixels::writer(&path).is_some();
        save.set_sensitive(can_save);
        save.set_tooltip_text(Some(if can_save { "Save over the original (Ctrl+S)" } else { "This kind of picture can't be saved over: save a copy" }));
        let status = ui::label("", &["sub"]);
        let end = ui::hbox(8);
        end.append(&status);
        end.append(&save);
        end.append(&copy);
        let bar = gtk::CenterBox::new();
        bar.set_start_widget(Some(&cancel));
        bar.set_center_widget(Some(&tools));
        bar.set_end_widget(Some(&end));

        let pic = gtk::Picture::builder().content_fit(gtk::ContentFit::Contain).hexpand(true).vexpand(true).build();
        let area = gtk::DrawingArea::new();
        let overlay = gtk::Overlay::builder().child(&pic).build();
        overlay.add_overlay(&area);
        overlay.set_margin_top(INSET);
        overlay.set_margin_bottom(INSET);
        overlay.set_margin_start(INSET);
        overlay.set_margin_end(INSET);
        let stage = ui::vbox(0);
        stage.add_css_class("card");
        stage.add_css_class("stage");
        stage.set_hexpand(true);
        stage.append(&overlay);

        let panel = ui::vbox(4);
        panel.add_css_class("tools");
        let mut sliders: Vec<Slider> = Vec::new();
        let mut slider = |panel: &gtk::Box, name: &str, field: fn(&mut Adjust) -> &mut f64| {
            let s = gtk::Scale::with_range(gtk::Orientation::Horizontal, -100.0, 100.0, 1.0);
            s.set_draw_value(false);
            // (a range starts at its lowest: 0, unchanged, is the middle)
            s.set_value(0.0);
            s.add_mark(0.0, gtk::PositionType::Bottom, None);
            let value = ui::label("0", &["sub", "mono"]);
            s.connect_value_changed(glib::clone!(#[weak] value, move |s| value.set_text(&format!("{:.0}", s.value()))));
            let head = ui::hbox(8);
            let n = ui::label(name, &[]);
            n.set_hexpand(true);
            head.append(&n);
            head.append(&value);
            let row = ui::vbox(0);
            row.add_css_class("slider");
            row.append(&head);
            row.append(&s);
            panel.append(&row);
            sliders.push((s, field));
        };
        panel.append(&ui::section("Light"));
        slider(&panel, "Exposure", |a| &mut a.exposure);
        slider(&panel, "Brightness", |a| &mut a.brightness);
        slider(&panel, "Contrast", |a| &mut a.contrast);
        panel.append(&ui::section("Colour"));
        slider(&panel, "Saturation", |a| &mut a.saturation);
        slider(&panel, "Warmth", |a| &mut a.warmth);
        panel.append(&ui::section("Size"));
        let width = gtk::SpinButton::with_range(1.0, 30000.0, 1.0);
        let height = gtk::SpinButton::with_range(1.0, 30000.0, 1.0);
        width.set_width_chars(5);
        height.set_width_chars(5);
        let size = ui::hbox(8);
        size.add_css_class("slider");
        size.append(&width);
        size.append(&ui::label("×", &["sub"]));
        size.append(&height);
        size.append(&ui::label("px", &["sub"]));
        panel.append(&size);
        let side = gtk::ScrolledWindow::builder().child(&panel).hscrollbar_policy(gtk::PolicyType::Never).width_request(300).build();

        let body = ui::hbox(12);
        body.set_vexpand(true);
        body.append(&stage);
        body.append(&side);
        let root = ui::vbox(12);
        root.append(&bar);
        root.append(&body);

        let e = Rc::new(Editor {
            root,
            win: win.clone(),
            path,
            full: (raw.w, raw.h),
            oriented: RefCell::new(base.clone()),
            base,
            edits: RefCell::new(Edits::default()),
            pic,
            area: area.clone(),
            shape: shape.clone(),
            sliders,
            width: width.clone(),
            height: height.clone(),
            quiet: Cell::new(false),
            grabbed: Cell::new(None),
            due: Cell::new(false),
            status,
            done: Box::new(done),
        });

        cancel.connect_clicked(glib::clone!(#[weak] e, move |_| e.cancel()));
        left.connect_clicked(glib::clone!(#[weak] e, move |_| e.turn(false)));
        right.connect_clicked(glib::clone!(#[weak] e, move |_| e.turn(true)));
        fliph.connect_clicked(glib::clone!(#[weak] e, move |_| e.mirror(true)));
        flipv.connect_clicked(glib::clone!(#[weak] e, move |_| e.mirror(false)));
        reset.connect_clicked(glib::clone!(#[weak] e, move |_| e.reset()));
        shape.connect_selected_notify(glib::clone!(#[weak] e, move |_| e.reshape()));
        copy.connect_clicked(glib::clone!(#[weak] e, move |_| e.save_copy()));
        save.connect_clicked(glib::clone!(#[weak] e, move |_| e.save_over()));
        for (s, field) in &e.sliders {
            let field = *field;
            s.connect_value_changed(glib::clone!(#[weak] e, move |s| {
                if !e.quiet.get() {
                    *field(&mut e.edits.borrow_mut().adjust) = s.value();
                    e.later();
                }
            }));
        }
        width.connect_value_changed(glib::clone!(#[weak] e, move |_| e.resized(true)));
        height.connect_value_changed(glib::clone!(#[weak] e, move |_| e.resized(false)));

        let w = Rc::downgrade(&e);
        area.set_draw_func(move |_, cr, aw, ah| {
            if let Some(e) = w.upgrade() {
                e.draw(cr, aw as f64, ah as f64);
            }
        });
        let drag = gtk::GestureDrag::new();
        drag.connect_drag_begin(glib::clone!(#[weak] e, move |_, x, y| {
            let r = e.frame_px();
            e.grabbed.set(crop::hit(r, x, y, 16.0).map(|h| (h, e.edits.borrow().crop)));
        }));
        drag.connect_drag_update(glib::clone!(#[weak] e, move |_, dx, dy| {
            let Some((h, start)) = e.grabbed.get() else { return };
            let (_, _, dw, dh) = e.picture_px();
            if dw <= 0.0 || dh <= 0.0 {
                return;
            }
            let next = crop::drag(start, h, dx / dw, dy / dh, e.aspect());
            let mut ed = e.edits.borrow_mut();
            ed.crop = next;
            ed.size = None;
            drop(ed);
            e.sizes();
            e.area.queue_draw();
        }));
        drag.connect_drag_end(glib::clone!(#[weak] e, move |_, _, _| e.grabbed.set(None)));
        area.add_controller(drag);
        let motion = gtk::EventControllerMotion::new();
        motion.connect_motion(glib::clone!(#[weak] e, move |_, x, y| {
            let name = match crop::hit(e.frame_px(), x, y, 16.0) {
                Some(Handle::Move) => "move",
                Some(Handle::N | Handle::S) => "ns-resize",
                Some(Handle::E | Handle::W) => "ew-resize",
                Some(Handle::NW | Handle::SE) => "nwse-resize",
                Some(Handle::NE | Handle::SW) => "nesw-resize",
                None => "default",
            };
            e.area.set_cursor_from_name(Some(name));
        }));
        area.add_controller(motion);

        // (turned from the viewer: the editor starts with that)
        for _ in 0..turns {
            e.edits.borrow_mut().rotate(true);
        }
        e.reorient();
        e
    }

    /// The crop's shape picked (None: free), in fractions of what's shown
    fn aspect(&self) -> Option<f64> {
        let (_, a) = SHAPES.get(self.shape.selected() as usize).copied().unwrap_or(("Free", 0.0));
        let o = self.oriented.borrow();
        let (ow, oh) = (o.width() as f64, o.height() as f64);
        let px = if a < 0.0 { ow / oh } else { a };
        (a != 0.0).then(|| px * oh / ow)
    }

    /// The picture's own size, turned as now
    fn turned_full(&self) -> (i32, i32) {
        if self.edits.borrow().turns % 2 == 1 { (self.full.1, self.full.0) } else { self.full }
    }

    /// Where the picture is drawn in the frame's area: x, y, width, height
    fn picture_px(&self) -> (f64, f64, f64, f64) {
        let (aw, ah) = (self.area.width() as f64, self.area.height() as f64);
        let o = self.oriented.borrow();
        let (ow, oh) = (o.width() as f64, o.height() as f64);
        let k = (aw / ow).min(ah / oh);
        let (dw, dh) = (ow * k, oh * k);
        ((aw - dw) / 2.0, (ah - dh) / 2.0, dw, dh)
    }

    /// The crop frame in the area's pixels
    fn frame_px(&self) -> [f64; 4] {
        let (ox, oy, dw, dh) = self.picture_px();
        let [x0, y0, x1, y1] = self.edits.borrow().crop;
        [ox + x0 * dw, oy + y0 * dh, ox + x1 * dw, oy + y1 * dh]
    }

    /// Outside the crop dimmed, its frame, thirds and corners
    fn draw(&self, cr: &gtk::cairo::Context, _w: f64, _h: f64) {
        let (ox, oy, dw, dh) = self.picture_px();
        let [x0, y0, x1, y1] = self.frame_px();
        cr.set_fill_rule(gtk::cairo::FillRule::EvenOdd);
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.6);
        cr.rectangle(ox, oy, dw, dh);
        cr.rectangle(x0, y0, x1 - x0, y1 - y0);
        let _ = cr.fill();
        cr.set_source_rgba(1.0, 1.0, 1.0, 0.35);
        cr.set_line_width(1.0);
        for i in 1..3 {
            let f = i as f64 / 3.0;
            cr.move_to(x0 + (x1 - x0) * f, y0);
            cr.line_to(x0 + (x1 - x0) * f, y1);
            cr.move_to(x0, y0 + (y1 - y0) * f);
            cr.line_to(x1, y0 + (y1 - y0) * f);
        }
        let _ = cr.stroke();
        cr.set_source_rgba(1.0, 1.0, 1.0, 0.9);
        cr.set_line_width(2.0);
        cr.rectangle(x0, y0, x1 - x0, y1 - y0);
        let _ = cr.stroke();
        cr.set_line_width(5.0);
        let l = 20f64.min((x1 - x0) / 2.0).min((y1 - y0) / 2.0);
        for (cx, cy, sx, sy) in [(x0, y0, 1.0, 1.0), (x1, y0, -1.0, 1.0), (x0, y1, 1.0, -1.0), (x1, y1, -1.0, -1.0)] {
            cr.move_to(cx, cy + sy * l);
            cr.line_to(cx, cy);
            cr.line_to(cx + sx * l, cy);
        }
        let _ = cr.stroke();
    }

    /// The preview turned and flipped again, then shown
    fn reorient(&self) {
        let o = pixels::oriented(&self.base, &self.edits.borrow());
        self.oriented.replace(o);
        if self.aspect().is_some() {
            self.reshape();
        }
        self.sizes();
        self.show();
    }

    /// The sliders' changes shown once the window's idle (a slider dragged moves many times a frame)
    fn later(self: &Rc<Self>) {
        if self.due.replace(true) {
            return;
        }
        let e = self.clone();
        glib::idle_add_local_once(move || {
            e.due.set(false);
            e.show();
        });
    }

    fn show(&self) {
        let shown = pixels::adjusted(&self.oriented.borrow(), &self.edits.borrow().adjust);
        self.pic.set_paintable(Some(&Raw::of(&shown).texture()));
        self.area.queue_draw();
    }

    fn turn(&self, clockwise: bool) {
        self.edits.borrow_mut().rotate(clockwise);
        self.reorient();
    }
    pub fn turn_right(&self) {
        self.turn(true);
    }
    pub fn turn_left(&self) {
        self.turn(false);
    }

    fn mirror(&self, horizontal: bool) {
        self.edits.borrow_mut().flip(horizontal);
        self.reorient();
    }

    /// The largest crop of the shape picked (free: the whole picture)
    fn reshape(&self) {
        self.edits.borrow_mut().crop = self.aspect().map(crop::fit).unwrap_or([0.0, 0.0, 1.0, 1.0]);
        self.edits.borrow_mut().size = None;
        self.sizes();
        self.area.queue_draw();
    }

    fn reset(&self) {
        self.quiet.set(true);
        for (s, _) in &self.sliders {
            s.set_value(0.0);
        }
        self.shape.set_selected(0);
        self.quiet.set(false);
        self.edits.replace(Edits::default());
        self.reorient();
    }

    /// The size boxes: the crop's size at full resolution, unless one was typed
    fn sizes(&self) {
        let (fw, fh) = self.turned_full();
        let e = *self.edits.borrow();
        let (_, _, cw, ch) = e.crop_px(fw, fh);
        let (w, h) = e.size.unwrap_or((cw, ch));
        self.quiet.set(true);
        self.width.set_value(w as f64);
        self.height.set_value(h as f64);
        self.quiet.set(false);
    }

    /// A size typed: the other side follows (the crop's shape kept)
    fn resized(&self, by_width: bool) {
        if self.quiet.get() {
            return;
        }
        let (fw, fh) = self.turned_full();
        let (_, _, cw, ch) = self.edits.borrow().crop_px(fw, fh);
        let (w, h) = if by_width {
            let w = self.width.value() as i32;
            (w, ((w as f64 * ch as f64 / cw as f64).round() as i32).max(1))
        } else {
            let h = self.height.value() as i32;
            (((h as f64 * cw as f64 / ch as f64).round() as i32).max(1), h)
        };
        self.edits.borrow_mut().size = if (w, h) == (cw, ch) { None } else { Some((w, h)) };
        self.sizes();
    }

    fn cancel(self: &Rc<Self>) {
        if self.edits.borrow().is_none() {
            (self.done)(None);
            return;
        }
        let e = self.clone();
        ui::confirm(&self.win, "Throw away your changes?", "The picture stays as it was.", "Throw away", true, move || (e.done)(None));
    }
    pub fn escape(self: &Rc<Self>) {
        self.cancel();
    }

    /// Saved over the original, once asked (its camera details aren't kept)
    pub fn save_over(self: &Rc<Self>) {
        if pixels::writer(&self.path).is_none() {
            self.save_copy();
            return;
        }
        let e = self.clone();
        ui::confirm(
            &self.win,
            "Save over the original?",
            "The original is replaced, and its camera details (date taken, place) aren't kept. Save a copy keeps it as it is.",
            "Save",
            false,
            move || e.write(e.path.clone()),
        );
    }

    /// Saved as a new file, picked in the save dialog (beside it, "<name> (edited)")
    pub fn save_copy(self: &Rc<Self>) {
        let stem = self.path.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_else(|| "Picture".into());
        let ext = match pixels::writer(&self.path) {
            Some(_) => self.path.extension().map(|e| e.to_string_lossy().into_owned()).unwrap_or_else(|| "png".into()),
            None => "png".into(),
        };
        let d = gtk::FileDialog::builder().title("Save a copy").modal(true).initial_name(format!("{stem} (edited).{ext}")).build();
        if let Some(dir) = self.path.parent() {
            d.set_initial_folder(Some(&gio::File::for_path(dir)));
        }
        let e = self.clone();
        d.save(Some(&self.win), gio::Cancellable::NONE, move |r| {
            if let Some(p) = r.ok().and_then(|f| f.path()) {
                e.write(p);
            }
        });
    }

    /// Every change made at full size and saved as `to`, in a thread
    fn write(self: &Rc<Self>, to: PathBuf) {
        let (from, edits) = (self.path.clone(), *self.edits.borrow());
        self.root.set_sensitive(false);
        self.status.set_text("Saving…");
        let e = self.clone();
        glib::spawn_future_local(async move {
            let target = to.clone();
            let r = gio::spawn_blocking(move || pixels::save(&from, &edits, &target)).await.unwrap_or_else(|_| Err("The save stopped".into()));
            e.root.set_sensitive(true);
            e.status.set_text("");
            match r {
                Ok(()) => (e.done)(Some(to)),
                Err(m) => ui::tell(&e.win, "Couldn't save the picture", &m),
            }
        });
    }
}
