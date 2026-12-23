//! Camera: AgrOS's camera app (in GNOME's Camera's, Snapshot's, place) in Caelestia's style. The cameras GStreamer
//! finds (through PipeWire, else V4L2: one each), shown live; a photo (PNG in ~/Pictures/Camera) or a video (WebM: VP8
//! and the microphone in Opus, in ~/Videos/Camera); cameras plugged in or out picked up. AGROS_CAMERA_SOURCE (a
//! GStreamer source description, caps as "capsfilter caps=..."; "videotestsrc is-live=true" a test picture) stands in
//! for a camera: for a test, or one GStreamer doesn't list.

use agros_theme::ui;
use gst::prelude::*;
use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    path::PathBuf,
    rc::Rc,
};

const APP_ID: &str = "org.agros.Camera";

fn main() -> glib::ExitCode {
    if let Err(e) = gst::init() {
        eprintln!("agros-camera: GStreamer: {e}");
        return glib::ExitCode::FAILURE;
    }
    let app = gtk::Application::builder().application_id(APP_ID).build();
    app.connect_startup(|_| agros_theme::install());
    app.connect_activate(|app| match app.active_window() {
        Some(w) => w.present(),
        None => Ui::new(app).win.present(),
    });
    app.run()
}

/// A camera: its name, and how to make its source
#[derive(Clone)]
enum Cam {
    Device(gst::Device),
    Launch(String),
}

impl Cam {
    fn source(&self) -> Option<gst::Element> {
        match self {
            Cam::Device(d) => gst::prelude::DeviceExt::create_element(d, None).ok(),
            Cam::Launch(s) => gst::parse::bin_from_description(s, true).inspect_err(|e| eprintln!("agros-camera: {s}: {e}")).ok().map(|b| b.upcast()),
        }
    }
}

/// Every camera, one entry each (PipeWire's kept over V4L2's own of the same camera: PipeWire lets two apps share it)
fn cameras(monitor: &gst::DeviceMonitor) -> Vec<(String, Cam)> {
    if let Ok(s) = std::env::var("AGROS_CAMERA_SOURCE") {
        return vec![("Camera".into(), Cam::Launch(s))];
    }
    let mut v: Vec<(String, bool, Cam)> = monitor
        .devices()
        .into_iter()
        .map(|d| {
            let pw = gst::prelude::DeviceExt::create_element(&d, None).ok().and_then(|e| e.factory()).is_some_and(|f| f.name() == "pipewiresrc");
            (gst::prelude::DeviceExt::display_name(&d).to_string(), !pw, Cam::Device(d))
        })
        .collect();
    v.sort_by(|a, b| (&a.0, a.1).cmp(&(&b.0, b.1)));
    v.dedup_by(|a, b| a.0 == b.0);
    v.into_iter().map(|(n, _, c)| (n, c)).collect()
}

/// Where photos and videos go: ~/Pictures/Camera, ~/Videos/Camera
fn folder(kind: glib::UserDirectory, fallback: &str) -> PathBuf {
    glib::user_special_dir(kind).unwrap_or_else(|| glib::home_dir().join(fallback)).join("Camera")
}

fn stamp() -> String {
    glib::DateTime::now_local().ok().and_then(|t| t.format("%Y-%m-%d %H-%M-%S").ok()).map(|s| s.to_string()).unwrap_or_default()
}

/// What's shown in, and the microphone
const VIEW: &str = "gtk4paintablesink";
const MIC: &str = "pulsesrc";

/// The pipeline after the camera: shown in `view` (named sink); when recording, also into `file` with `mic`
fn rest(file: Option<&PathBuf>, view: &str, mic: &str) -> Result<gst::Bin, glib::Error> {
    let desc = match file {
        None => format!("videoconvert ! queue ! {view} name=sink"),
        Some(_) => format!(
            "videoconvert ! tee name=t ! queue ! {view} name=sink \
             t. ! queue ! videoconvert ! vp8enc deadline=1 cpu-used=8 threads=4 target-bitrate=4000000 ! webmmux name=mux \
             ! filesink name=file {mic} ! queue ! audioconvert ! audioresample ! opusenc ! mux."
        ),
    };
    let b = gst::parse::bin_from_description(&desc, true)?;
    if let (Some(f), Some(fs)) = (file, b.by_name("file")) {
        fs.set_property("location", f.to_string_lossy().as_ref());
    }
    Ok(b)
}

struct Ui {
    win: gtk::ApplicationWindow,
    monitor: gst::DeviceMonitor,
    cams: RefCell<Vec<(String, Cam)>>,
    pick: gtk::DropDown,
    view: gtk::Picture,
    empty: gtk::Box,
    stack: gtk::Stack,
    photo: gtk::ToggleButton,
    shutter: gtk::Button,
    note: gtk::Label,
    pipeline: RefCell<Option<gst::Pipeline>>,
    bus_watch: RefCell<Option<gst::bus::BusWatchGuard>>,
    recording: RefCell<Option<PathBuf>>,
    stopping: Cell<bool>,
    // (the list being made again: the dropdown's changes not each restarting the camera)
    quiet: Cell<bool>,
}

impl Ui {
    fn new(app: &gtk::Application) -> Rc<Ui> {
        let view = gtk::Picture::builder().content_fit(gtk::ContentFit::Contain).hexpand(true).vexpand(true).build();
        let empty = ui::vbox(12);
        empty.set_valign(gtk::Align::Center);
        let none = ui::icon("no_photography");
        none.add_css_class("big");
        empty.append(&none);
        let t = ui::label("No camera found", &["title"]);
        t.set_xalign(0.5);
        empty.append(&t);
        let s = ui::label("Plug one in: it's picked up as it's connected", &["sub"]);
        s.set_xalign(0.5);
        empty.append(&s);
        let stack = gtk::Stack::new();
        stack.add_named(&view, Some("view"));
        stack.add_named(&empty, Some("empty"));
        stack.add_css_class("card");
        stack.set_overflow(gtk::Overflow::Hidden);

        let pick = gtk::DropDown::new(Some(gtk::StringList::new(&[])), gtk::Expression::NONE);
        pick.set_valign(gtk::Align::Center);
        let modes = ui::hbox(0);
        modes.add_css_class("group");
        modes.add_css_class("modes");
        modes.set_valign(gtk::Align::Center);
        let photo = gtk::ToggleButton::builder().label("Photo").active(true).build();
        let video = gtk::ToggleButton::builder().label("Video").group(&photo).build();
        modes.append(&photo);
        modes.append(&video);
        let shutter = ui::icon_button("photo_camera", "Take a photo (Space)");
        shutter.add_css_class("shutter");
        let gallery = ui::icon_button("photo_library", "Open the photos and videos folder");
        let left = ui::hbox(8);
        left.set_hexpand(true);
        left.append(&modes);
        let right = ui::hbox(8);
        right.set_hexpand(true);
        right.set_halign(gtk::Align::End);
        right.append(&pick);
        right.append(&gallery);
        let bar = ui::hbox(12);
        bar.append(&left);
        bar.append(&shutter);
        bar.append(&right);
        let note = ui::label("", &["sub"]);
        note.set_xalign(0.5);

        let content = ui::vbox(12);
        content.append(&stack);
        content.append(&bar);
        content.append(&note);
        let win = ui::window(app, "Camera", 960, 680, &content);
        ui::app_css(&win, ".shutter { min-width: 64px; min-height: 64px; font-size: 26pt; background: @primary; color: @onPrimary; }
            .shutter.recording { background: @error; color: @onError; } .big { font-size: 48pt; color: @outline; }");

        let monitor = gst::DeviceMonitor::new();
        monitor.add_filter(Some("Video/Source"), None);
        let u = Rc::new(Ui {
            win,
            monitor,
            cams: RefCell::new(Vec::new()),
            pick: pick.clone(),
            view,
            empty,
            stack,
            photo: photo.clone(),
            shutter: shutter.clone(),
            note,
            pipeline: RefCell::new(None),
            bus_watch: RefCell::new(None),
            recording: RefCell::new(None),
            stopping: Cell::new(false),
            quiet: Cell::new(false),
        });
        ui::keep_alive(&u.win, u.clone());
        u.win.connect_destroy(glib::clone!(#[weak] u, move |_| {
            // (a video being made finished, not cut off: its end written before the window's gone)
            if u.recording.borrow().is_some() {
                u.finish_blocking();
            }
            u.stop();
            u.monitor.stop();
        }));
        photo.connect_toggled(glib::clone!(#[weak] u, move |p| {
            u.shutter.set_label(if p.is_active() { "photo_camera" } else { "videocam" });
            u.shutter.set_tooltip_text(Some(if p.is_active() { "Take a photo (Space)" } else { "Record a video (Space)" }));
        }));
        shutter.connect_clicked(glib::clone!(#[weak] u, move |_| u.shoot()));
        gallery.connect_clicked(glib::clone!(#[weak] u, move |_| {
            let d = if u.photo.is_active() { folder(glib::UserDirectory::Pictures, "Pictures") } else { folder(glib::UserDirectory::Videos, "Videos") };
            let _ = std::fs::create_dir_all(&d);
            let _ = gio::AppInfo::launch_default_for_uri(&gio::File::for_path(&d).uri(), gio::AppLaunchContext::NONE);
        }));
        pick.connect_selected_notify(glib::clone!(#[weak] u, move |_| {
            if !u.quiet.get() {
                u.start(None);
            }
        }));
        let keys = gtk::EventControllerKey::new();
        keys.connect_key_pressed(glib::clone!(#[weak] u, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            match k {
                gdk::Key::space | gdk::Key::Return => u.shoot(),
                gdk::Key::q | gdk::Key::w if m.contains(gdk::ModifierType::CONTROL_MASK) => u.win.close(),
                _ => return glib::Propagation::Proceed,
            }
            glib::Propagation::Stop
        }));
        u.win.add_controller(keys);

        // (cameras plugged in or out: the list made again)
        let bus = u.monitor.bus();
        let w = Rc::downgrade(&u);
        let watch = bus.add_watch_local(move |_, m| {
            if let (Some(u), gst::MessageView::DeviceAdded(_) | gst::MessageView::DeviceRemoved(_)) = (w.upgrade(), m.view()) {
                u.list();
            }
            glib::ControlFlow::Continue
        });
        if let Ok(watch) = watch {
            ui::keep_alive(&u.win, Rc::new(watch));
        }
        let _ = u.monitor.start();
        u.list();
        u
    }

    /// The cameras listed, the one shown kept if it's still there
    fn list(self: &Rc<Self>) {
        if self.recording.borrow().is_some() {
            return;
        }
        let was = self.cams.borrow().get(self.pick.selected() as usize).map(|c| c.0.clone());
        let cams = cameras(&self.monitor);
        let names: Vec<&str> = cams.iter().map(|c| c.0.as_str()).collect();
        let at = was.and_then(|w| names.iter().position(|n| *n == w)).unwrap_or(0);
        let model = gtk::StringList::new(&names);
        self.pick.set_visible(cams.len() > 1);
        self.cams.replace(cams);
        self.quiet.set(true);
        self.pick.set_model(Some(&model));
        self.pick.set_selected(at as u32);
        self.quiet.set(false);
        self.start(None);
    }

    fn stop(&self) {
        self.bus_watch.replace(None);
        if let Some(p) = self.pipeline.take() {
            let _ = p.set_state(gst::State::Null);
        }
    }

    /// The camera picked shown (and recorded into `file`)
    fn start(self: &Rc<Self>, file: Option<PathBuf>) {
        self.stop();
        let cam = self.cams.borrow().get(self.pick.selected() as usize).map(|c| c.1.clone());
        let Some(src) = cam.and_then(|c| c.source()) else {
            self.stack.set_visible_child(&self.empty);
            self.shutter.set_sensitive(false);
            return;
        };
        let p = gst::Pipeline::new();
        let built = rest(file.as_ref(), VIEW, MIC).map_err(|e| e.to_string()).and_then(|rest| {
            p.add_many([&src, rest.upcast_ref()]).map_err(|e| e.to_string())?;
            src.link(&rest).map_err(|e| e.to_string())?;
            Ok(rest)
        });
        let rest = match built {
            Ok(r) => r,
            Err(e) => {
                self.note.set_text(&format!("Couldn't start the camera: {e}"));
                return;
            }
        };
        if let Some(sink) = rest.by_name("sink") {
            self.view.set_paintable(Some(&sink.property::<gdk::Paintable>("paintable")));
        }
        let w = Rc::downgrade(self);
        let watch = p.bus().and_then(|b| {
            b.add_watch_local(move |_, m| {
                let Some(u) = w.upgrade() else { return glib::ControlFlow::Break };
                match m.view() {
                    gst::MessageView::Error(e) => {
                        u.note.set_text(&format!("The camera stopped: {}", e.error()));
                        u.recording.replace(None);
                        u.recorded(false);
                        u.stop();
                    }
                    // (a video's end written: shown again, without recording)
                    gst::MessageView::Eos(_) if u.stopping.get() => {
                        u.stopping.set(false);
                        let f = u.recording.take();
                        u.recorded(true);
                        if let Some(f) = f {
                            u.note.set_text(&format!("Saved {}", f.display()));
                        }
                        u.start(None);
                    }
                    _ => {}
                }
                glib::ControlFlow::Continue
            })
            .ok()
        });
        self.bus_watch.replace(watch);
        if p.set_state(gst::State::Playing).is_err() {
            self.note.set_text("Couldn't start the camera: it may be in use by another app");
            self.stack.set_visible_child(&self.empty);
            self.shutter.set_sensitive(false);
            return;
        }
        self.pipeline.replace(Some(p));
        self.stack.set_visible_child(&self.view);
        self.shutter.set_sensitive(true);
    }

    fn shoot(self: &Rc<Self>) {
        if !self.shutter.is_sensitive() {
            return;
        }
        if self.photo.is_active() {
            self.take_photo();
        } else if self.recording.borrow().is_some() {
            // (EOS: the file's end written, then the bus says so)
            self.stopping.set(true);
            self.shutter.set_sensitive(false);
            self.note.set_text("Saving…");
            if let Some(p) = self.pipeline.borrow().as_ref() {
                p.send_event(gst::event::Eos::new());
            }
        } else {
            let d = folder(glib::UserDirectory::Videos, "Videos");
            if let Err(e) = std::fs::create_dir_all(&d) {
                self.note.set_text(&format!("Couldn't make {}: {e}", d.display()));
                return;
            }
            let f = d.join(format!("Video {}.webm", stamp()));
            self.recording.replace(Some(f.clone()));
            self.start(Some(f));
            if self.pipeline.borrow().is_some() {
                self.shutter.set_label("stop");
                self.shutter.add_css_class("recording");
                self.photo.set_sensitive(false);
                self.pick.set_sensitive(false);
                self.note.set_text("Recording…");
            }
        }
    }

    /// Back from recording
    fn recorded(&self, _ok: bool) {
        self.shutter.set_label("videocam");
        self.shutter.remove_css_class("recording");
        self.shutter.set_sensitive(true);
        self.photo.set_sensitive(true);
        self.pick.set_sensitive(true);
    }

    /// The window closing while recording: EOS sent and waited for (up to 5 s), so the file's whole
    fn finish_blocking(&self) {
        let Some(p) = self.pipeline.borrow().clone() else { return };
        self.bus_watch.replace(None);
        p.send_event(gst::event::Eos::new());
        if let Some(bus) = p.bus() {
            let _ = bus.timed_pop_filtered(gst::ClockTime::from_seconds(5), &[gst::MessageType::Eos, gst::MessageType::Error]);
        }
    }

    /// What's shown saved as a PNG (rendered as the window draws it), with the shutter's sound
    fn take_photo(&self) {
        let Some(img) = self.view.paintable().map(|p| p.current_image()) else { return };
        let (w, h) = (img.intrinsic_width(), img.intrinsic_height());
        let Some(renderer) = self.view.native().and_then(|n| n.renderer()) else { return };
        if w <= 0 || h <= 0 {
            return;
        }
        let snap = gtk::Snapshot::new();
        img.snapshot(&snap, w as f64, h as f64);
        let Some(node) = snap.to_node() else { return };
        let tex = renderer.render_texture(node, None);
        let d = folder(glib::UserDirectory::Pictures, "Pictures");
        let f = d.join(format!("Photo {}.png", stamp()));
        match std::fs::create_dir_all(&d).map_err(|e| e.to_string()).and_then(|_| tex.save_to_png(&f).map_err(|e| e.to_string())) {
            Ok(()) => {
                self.note.set_text(&format!("Saved {}", f.display()));
                let _ = gio::Subprocess::newv(
                    &["pw-play".as_ref(), "/usr/share/sounds/freedesktop/stereo/camera-shutter.oga".as_ref()],
                    gio::SubprocessFlags::NONE,
                );
            }
            Err(e) => self.note.set_text(&format!("Couldn't save the photo: {e}")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_test_camera_records_a_video_with_sound() {
        gst::init().unwrap();
        let f = std::env::temp_dir().join(format!("agros-camera-test-{}.webm", std::process::id()));
        let p = gst::Pipeline::new();
        let src = Cam::Launch("videotestsrc num-buffers=30 ! capsfilter caps=\"video/x-raw,width=320,height=240\"".into());
        let src = src.source().unwrap();
        // (a sine for the microphone, nothing for the picture to be shown in: the user's microphone and display untouched)
        let rest = rest(Some(&f), "fakesink", "audiotestsrc num-buffers=20").unwrap();
        p.add_many([&src, rest.upcast_ref()]).unwrap();
        src.link(&rest).unwrap();
        p.set_state(gst::State::Playing).unwrap();
        let m = p.bus().unwrap().timed_pop_filtered(gst::ClockTime::from_seconds(20), &[gst::MessageType::Eos, gst::MessageType::Error]);
        let _ = p.set_state(gst::State::Null);
        assert!(matches!(m.as_ref().map(|m| m.view()), Some(gst::MessageView::Eos(_))), "{m:?}");
        let head = std::fs::read(&f).unwrap();
        std::fs::remove_file(&f).unwrap();
        // (WebM: EBML's magic)
        assert_eq!(&head[..4], [0x1a, 0x45, 0xdf, 0xa3]);
    }
}
