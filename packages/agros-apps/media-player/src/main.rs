//! Media Player: AgrOS's player for videos and music (in VLC's place), in Caelestia's style. GStreamer's playbin plays
//! them (every codec its plugins have; hardware decoding through VA where it can), the picture in GTK
//! (gtk4paintablesink). A queue (files opened together, dropped on the window, or a folder's), shuffle and repeat;
//! speed (the pitch kept), audio tracks and subtitles (a .srt/.ass/.vtt beside the video, the same name, picked up);
//! fullscreen with the controls hidden while watching. MPRIS: the shell's media controls and the media keys work it.

mod mpris;
mod queue;

use agros_theme::ui;
use gst::prelude::*;
use gtk::{gdk, gio, glib, prelude::*};
use queue::Repeat;
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    rc::{Rc, Weak},
    time::{Duration, Instant},
};

const APP_ID: &str = "org.agros.MediaPlayer";
const SPEEDS: &[&str] = &["0.5", "0.75", "1", "1.25", "1.5", "1.75", "2"];

fn main() -> glib::ExitCode {
    if let Err(e) = gst::init() {
        eprintln!("agros-media-player: GStreamer: {e}");
        return glib::ExitCode::FAILURE;
    }
    let app = gtk::Application::builder().application_id(APP_ID).flags(gio::ApplicationFlags::HANDLES_OPEN).build();
    app.connect_startup(|app| {
        agros_theme::install();
        for (action, keys) in [("win.open", &["<Control>o"][..]), ("win.close", &["<Control>w", "<Control>q"])] {
            app.set_accels_for_action(action, keys);
        }
    });
    app.connect_activate(|app| player(app).win.present());
    // (files opened with it: played in place of what was queued, as other players do)
    app.connect_open(|app, files, _| {
        let p = player(app);
        p.win.present();
        p.replace(files);
    });
    app.run()
}

thread_local! {
    static PLAYER: RefCell<Weak<Player>> = const { RefCell::new(Weak::new()) };
}

/// The one window (a file opened again plays in it)
fn player(app: &gtk::Application) -> Rc<Player> {
    if let Some(p) = PLAYER.with_borrow(|p| p.upgrade()) {
        return p;
    }
    let p = Player::new(app);
    PLAYER.with_borrow_mut(|w| *w = Rc::downgrade(&p));
    p
}

/// What's known of what's playing (its tags, else its file's name)
#[derive(Default, Clone)]
pub struct Meta {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub art: Option<gdk::Texture>,
    /// The cover as a file (for MPRIS's artUrl)
    pub art_uri: Option<String>,
}

pub struct Player {
    pub win: gtk::ApplicationWindow,
    playbin: gst::Element,
    stack: gtk::Stack,
    video: gtk::Picture,
    art: gtk::Picture,
    art_none: gtk::Label,
    song: gtk::Label,
    by: gtk::Label,
    name: gtk::Label,
    seek: gtk::Scale,
    pos: gtk::Label,
    dur: gtk::Label,
    play: gtk::Button,
    shuffle_btn: gtk::ToggleButton,
    repeat_btn: gtk::Button,
    mute: gtk::Button,
    volume: gtk::Scale,
    full: gtk::Button,
    menu: gio::Menu,
    list: gtk::ListBox,
    side: gtk::Revealer,
    bar: gtk::Revealer,
    overlay: gtk::Overlay,
    content: gtk::Box,
    note: gtk::Label,
    queue: RefCell<Vec<gio::File>>,
    order: RefCell<Vec<usize>>,
    at: Cell<Option<usize>>,
    repeat: Cell<Repeat>,
    rate: Cell<f64>,
    rate_due: Cell<bool>,
    has_video: Cell<bool>,
    meta: RefCell<Meta>,
    dragged: Cell<Option<Instant>>,
    hide: RefCell<Option<glib::SourceId>>,
    inhibit: Cell<u32>,
    track: Cell<u32>,
    watch: RefCell<Option<gst::bus::BusWatchGuard>>,
    mpris: RefCell<Option<mpris::Mpris>>,
}

impl Player {
    fn new(app: &gtk::Application) -> Rc<Player> {
        let playbin = gst::ElementFactory::make("playbin").name("player").build().expect("GStreamer's playbin (gst-plugins-base)");
        let sink = gst::ElementFactory::make("gtk4paintablesink").build().expect("gtk4paintablesink (gst-plugin-gtk4)");
        let paintable = sink.property::<gdk::Paintable>("paintable");
        // (GL's upload where the sink has GL and GTK draws with it: gtk4paintablesink's own advice; a build without GL
        // has no such property)
        let gl = sink.find_property("gl-context").is_some_and(|_| sink.property_value("gl-context").get::<Option<glib::Object>>().ok().flatten().is_some());
        let video_sink = match gst::ElementFactory::make("glsinkbin").property("sink", &sink).build() {
            Ok(bin) if gl => bin,
            _ => sink,
        };
        playbin.set_property("video-sink", &video_sink);
        // (a speed other than 1 keeps the voices' pitch)
        if let Ok(st) = gst::ElementFactory::make("scaletempo").build() {
            playbin.set_property("audio-filter", &st);
        }

        let video = gtk::Picture::builder().paintable(&paintable).content_fit(gtk::ContentFit::Contain).hexpand(true).vexpand(true).build();
        let art = gtk::Picture::builder().content_fit(gtk::ContentFit::Cover).width_request(260).height_request(260).halign(gtk::Align::Center).build();
        art.add_css_class("card");
        art.set_overflow(gtk::Overflow::Hidden);
        let art_none = ui::icon("music_note");
        art_none.add_css_class("big");
        let song = ui::label("", &["title"]);
        song.set_xalign(0.5);
        song.set_ellipsize(gtk::pango::EllipsizeMode::End);
        let by = ui::label("", &["sub"]);
        by.set_xalign(0.5);
        by.set_ellipsize(gtk::pango::EllipsizeMode::End);
        let music = ui::vbox(16);
        music.set_valign(gtk::Align::Center);
        music.append(&art);
        music.append(&art_none);
        music.append(&song);
        music.append(&by);

        let empty = ui::vbox(12);
        empty.set_valign(gtk::Align::Center);
        empty.set_halign(gtk::Align::Center);
        let i = ui::icon("play_circle");
        i.add_css_class("big");
        empty.append(&i);
        let t = ui::label("Play videos and music", &["title"]);
        t.set_xalign(0.5);
        empty.append(&t);
        let s = ui::label("Open them, or drop files or a folder here", &["sub"]);
        s.set_xalign(0.5);
        empty.append(&s);
        let open = ui::button("Open files", &["filled"]);
        open.set_halign(gtk::Align::Center);
        open.set_action_name(Some("win.open"));
        empty.append(&open);

        let stack = gtk::Stack::builder().transition_type(gtk::StackTransitionType::Crossfade).build();
        stack.add_named(&empty, Some("empty"));
        stack.add_named(&video, Some("video"));
        stack.add_named(&music, Some("music"));
        stack.add_css_class("card");
        stack.add_css_class("stage");
        stack.set_overflow(gtk::Overflow::Hidden);

        // The controls: where it is, then the buttons
        let seek = gtk::Scale::with_range(gtk::Orientation::Horizontal, 0.0, 1.0, 1.0);
        seek.set_hexpand(true);
        seek.set_draw_value(false);
        seek.set_sensitive(false);
        let pos = ui::label("0:00", &["mono", "sub"]);
        let dur = ui::label("0:00", &["mono", "sub"]);
        let line = ui::hbox(12);
        line.append(&pos);
        line.append(&seek);
        line.append(&dur);

        let name = ui::label("", &[]);
        name.set_ellipsize(gtk::pango::EllipsizeMode::End);
        name.set_hexpand(true);
        name.set_width_chars(12);
        let shuffle_btn = gtk::ToggleButton::builder().label("shuffle").tooltip_text("Shuffle").valign(gtk::Align::Center).build();
        shuffle_btn.add_css_class("icon");
        shuffle_btn.add_css_class("flat");
        let prev = ui::icon_button("skip_previous", "Previous (P)");
        let back = ui::icon_button("replay_10", "Back 10 seconds (J)");
        let play = ui::icon_button("play_arrow", "Play (Space)");
        play.add_css_class("filled");
        play.add_css_class("play");
        let fwd = ui::icon_button("forward_10", "Forward 10 seconds (L)");
        let next = ui::icon_button("skip_next", "Next (N)");
        let repeat_btn = ui::icon_button("repeat", "Repeat: off");
        for b in [&prev, &back, &fwd, &next, &repeat_btn] {
            b.add_css_class("flat");
        }
        let middle = ui::hbox(4);
        for w in [shuffle_btn.upcast_ref::<gtk::Widget>(), prev.upcast_ref(), back.upcast_ref(), play.upcast_ref(), fwd.upcast_ref(), next.upcast_ref(), repeat_btn.upcast_ref()] {
            middle.append(w);
        }

        let mute = ui::icon_button("volume_up", "Mute (M)");
        mute.add_css_class("flat");
        let volume = gtk::Scale::with_range(gtk::Orientation::Horizontal, 0.0, 100.0, 1.0);
        volume.set_draw_value(false);
        volume.set_size_request(96, -1);
        volume.set_value(100.0);
        volume.set_tooltip_text(Some("Volume (Up, Down)"));
        let menu = gio::Menu::new();
        let more = gtk::MenuButton::builder().child(&ui::icon("tune")).tooltip_text("Speed, audio and subtitles").menu_model(&menu).valign(gtk::Align::Center).build();
        more.add_css_class("flat");
        let queue_btn = gtk::ToggleButton::builder().label("queue_music").tooltip_text("Queue").valign(gtk::Align::Center).build();
        queue_btn.add_css_class("icon");
        queue_btn.add_css_class("flat");
        let full = ui::icon_button("fullscreen", "Full screen (F)");
        full.add_css_class("flat");
        let right = ui::hbox(4);
        right.set_halign(gtk::Align::End);
        right.set_hexpand(true);
        for w in [mute.upcast_ref::<gtk::Widget>(), volume.upcast_ref(), more.upcast_ref(), queue_btn.upcast_ref(), full.upcast_ref()] {
            right.append(w);
        }
        let buttons = gtk::CenterBox::new();
        buttons.set_start_widget(Some(&name));
        buttons.set_center_widget(Some(&middle));
        buttons.set_end_widget(Some(&right));
        let controls = ui::vbox(4);
        controls.add_css_class("controls");
        controls.append(&line);
        controls.append(&buttons);
        let bar = gtk::Revealer::builder().child(&controls).reveal_child(true).transition_type(gtk::RevealerTransitionType::Crossfade).build();

        // The queue, beside
        let list = gtk::ListBox::new();
        list.add_css_class("queue-list");
        let add = ui::icon_button("add", "Add files");
        add.add_css_class("flat");
        add.set_action_name(Some("win.add"));
        let folder = ui::icon_button("create_new_folder", "Add a folder");
        folder.add_css_class("flat");
        folder.set_action_name(Some("win.add-folder"));
        let clear = ui::icon_button("clear_all", "Clear the queue");
        clear.add_css_class("flat");
        let head = ui::hbox(4);
        let qt = ui::label("Queue", &[]);
        qt.add_css_class("heading");
        qt.set_hexpand(true);
        head.append(&qt);
        head.append(&add);
        head.append(&folder);
        head.append(&clear);
        let qbox = ui::vbox(8);
        qbox.add_css_class("card");
        qbox.add_css_class("queue");
        qbox.append(&head);
        qbox.append(&gtk::ScrolledWindow::builder().child(&list).vexpand(true).hscrollbar_policy(gtk::PolicyType::Never).build());
        // (its own width: its rows' names, which expand, would make it share the window with the picture)
        let side = gtk::Revealer::builder().child(&qbox).transition_type(gtk::RevealerTransitionType::SlideLeft).hexpand(false).build();

        let overlay = gtk::Overlay::builder().child(&stack).hexpand(true).build();
        let note = ui::label("", &["note"]);
        note.set_halign(gtk::Align::Center);
        note.set_valign(gtk::Align::Start);
        note.set_visible(false);
        note.set_wrap(true);
        overlay.add_overlay(&note);
        let main = ui::hbox(12);
        main.set_vexpand(true);
        main.append(&overlay);
        main.append(&side);
        let content = ui::vbox(12);
        content.append(&main);
        content.append(&bar);
        let win = ui::window(app, "Media Player", 1000, 640, &content);
        ui::app_css(&win, ".stage { background-color: black; }
            .big { font-size: 64pt; color: @outline; }
            button.play { min-width: 56px; min-height: 56px; font-size: 26pt; }
            button.flat.on, togglebutton.flat:checked, button.flat:checked { color: @primary; }
            .queue { padding: 12px; min-width: 300px; }
            .queue .heading { font-weight: 500; margin-left: 8px; }
            .queue-list > row.current { color: @primary; font-weight: 500; }
            .note { background-color: @errorContainer; color: @onErrorContainer; border-radius: 16px; padding: 8px 16px; margin: 16px; }
            window.fullscreen .page { margin: 0; border-radius: 0; background-color: black; }
            window.fullscreen .stage { border-radius: 0; }
            window.fullscreen .controls { background-color: alpha(@surfaceContainer, 0.85); border-radius: 28px; padding: 8px 16px; margin: 16px; }");

        let p = Rc::new(Player {
            win,
            playbin,
            stack,
            video,
            art,
            art_none,
            song,
            by,
            name,
            seek: seek.clone(),
            pos,
            dur,
            play: play.clone(),
            shuffle_btn: shuffle_btn.clone(),
            repeat_btn: repeat_btn.clone(),
            mute: mute.clone(),
            volume: volume.clone(),
            full: full.clone(),
            menu,
            list: list.clone(),
            side,
            bar,
            overlay,
            content,
            note,
            queue: RefCell::new(Vec::new()),
            order: RefCell::new(Vec::new()),
            at: Cell::new(None),
            repeat: Cell::new(Repeat::Off),
            rate: Cell::new(1.0),
            rate_due: Cell::new(false),
            has_video: Cell::new(false),
            meta: RefCell::new(Meta::default()),
            dragged: Cell::new(None),
            hide: RefCell::new(None),
            inhibit: Cell::new(0),
            track: Cell::new(0),
            watch: RefCell::new(None),
            mpris: RefCell::new(None),
        });
        ui::keep_alive(&p.win, p.clone());
        p.win.connect_destroy(glib::clone!(#[weak] p, move |_| {
            let _ = p.playbin.set_state(gst::State::Null);
            p.uninhibit();
        }));

        play.connect_clicked(glib::clone!(#[weak] p, move |_| p.play_pause()));
        prev.connect_clicked(glib::clone!(#[weak] p, move |_| p.previous()));
        next.connect_clicked(glib::clone!(#[weak] p, move |_| p.next(false)));
        back.connect_clicked(glib::clone!(#[weak] p, move |_| p.seek_by(-10.0)));
        fwd.connect_clicked(glib::clone!(#[weak] p, move |_| p.seek_by(10.0)));
        shuffle_btn.connect_toggled(glib::clone!(#[weak] p, move |_| p.reorder()));
        repeat_btn.connect_clicked(glib::clone!(#[weak] p, move |_| p.set_repeat(p.repeat.get().next())));
        mute.connect_clicked(glib::clone!(#[weak] p, move |_| p.set_mute(!p.playbin.property::<bool>("mute"))));
        volume.connect_value_changed(glib::clone!(#[weak] p, move |v| p.volume_changed(v.value())));
        full.connect_clicked(glib::clone!(#[weak] p, move |_| p.toggle_full()));
        queue_btn.connect_toggled(glib::clone!(#[weak] p, move |b| p.side.set_reveal_child(b.is_active())));
        clear.connect_clicked(glib::clone!(#[weak] p, move |_| p.set_queue(Vec::new(), None)));
        list.connect_row_activated(glib::clone!(#[weak] p, move |_, r| p.start(r.index() as usize)));
        seek.connect_change_value(glib::clone!(#[weak] p, #[upgrade_or] glib::Propagation::Proceed, move |_, _, v| {
            p.dragged.set(Some(Instant::now()));
            p.seek_to(v, false);
            glib::Propagation::Proceed
        }));
        p.win.connect_fullscreened_notify(glib::clone!(#[weak] p, move |_| p.fullscreen_changed()));

        p.actions();
        p.keys();
        p.mouse();
        p.drops();
        p.bus();
        glib::timeout_add_local(Duration::from_millis(250), glib::clone!(#[weak] p, #[upgrade_or] glib::ControlFlow::Break, move || {
            p.tick();
            glib::ControlFlow::Continue
        }));
        p.menu_rebuild();
        p.mpris.replace(mpris::Mpris::register(app, Rc::downgrade(&p)));
        p
    }

    fn actions(self: &Rc<Self>) {
        let w = &self.win;
        let add = |name: &str, f: fn(&Rc<Player>)| {
            let a = gio::SimpleAction::new(name, None);
            let p = Rc::downgrade(self);
            a.connect_activate(move |_, _| {
                if let Some(p) = p.upgrade() {
                    f(&p);
                }
            });
            w.add_action(&a);
        };
        add("open", |p| p.pick(false, true));
        add("add", |p| p.pick(false, false));
        add("add-folder", |p| p.pick(true, false));
        add("close", |p| p.win.close());

        let speed = gio::SimpleAction::new_stateful("speed", Some(glib::VariantTy::STRING), &"1".to_variant());
        speed.connect_activate(glib::clone!(#[weak(rename_to = p)] self, move |a, v| {
            if let Some(v) = v {
                a.set_state(v);
                p.set_rate(v.str().and_then(|s| s.parse().ok()).unwrap_or(1.0));
            }
        }));
        w.add_action(&speed);
        let audio = gio::SimpleAction::new_stateful("audio", Some(glib::VariantTy::INT32), &0i32.to_variant());
        audio.connect_activate(glib::clone!(#[weak(rename_to = p)] self, move |a, v| {
            if let Some(n) = v.and_then(|v| v.get::<i32>()) {
                a.set_state(&n.to_variant());
                p.playbin.set_property("current-audio", n);
            }
        }));
        w.add_action(&audio);
        let subs = gio::SimpleAction::new_stateful("subtitle", Some(glib::VariantTy::INT32), &(-1i32).to_variant());
        subs.connect_activate(glib::clone!(#[weak(rename_to = p)] self, move |a, v| {
            if let Some(n) = v.and_then(|v| v.get::<i32>()) {
                a.set_state(&n.to_variant());
                set_flag(&p.playbin, "text", n >= 0);
                if n >= 0 {
                    p.playbin.set_property("current-text", n);
                }
            }
        }));
        w.add_action(&subs);
    }

    fn keys(self: &Rc<Self>) {
        let keys = gtk::EventControllerKey::new();
        // (before the focused button or slider: arrows seek and change the volume wherever the focus is)
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(glib::clone!(#[weak(rename_to = p)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, k, _, m| {
            if m.intersects(gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::ALT_MASK) {
                return glib::Propagation::Proceed;
            }
            p.wake();
            let shift = m.contains(gdk::ModifierType::SHIFT_MASK);
            match k {
                gdk::Key::space | gdk::Key::k | gdk::Key::AudioPlay | gdk::Key::AudioPause => p.play_pause(),
                gdk::Key::Left => p.seek_by(if shift { -60.0 } else { -5.0 }),
                gdk::Key::Right => p.seek_by(if shift { 60.0 } else { 5.0 }),
                gdk::Key::j => p.seek_by(-10.0),
                gdk::Key::l => p.seek_by(10.0),
                gdk::Key::Up => p.volume.set_value(p.volume.value() + 5.0),
                gdk::Key::Down => p.volume.set_value(p.volume.value() - 5.0),
                gdk::Key::m => p.set_mute(!p.playbin.property::<bool>("mute")),
                gdk::Key::f | gdk::Key::F11 => p.toggle_full(),
                gdk::Key::Escape if p.win.is_fullscreen() => p.win.unfullscreen(),
                gdk::Key::n | gdk::Key::Page_Down | gdk::Key::AudioNext => p.next(false),
                gdk::Key::p | gdk::Key::Page_Up | gdk::Key::AudioPrev => p.previous(),
                gdk::Key::Home => p.seek_to(0.0, true),
                gdk::Key::bracketright | gdk::Key::bracketleft => {
                    let i = SPEEDS.iter().position(|s| s.parse::<f64>().ok() == Some(p.rate.get())).unwrap_or(2) as isize;
                    let i = (i + if k == gdk::Key::bracketright { 1 } else { -1 }).clamp(0, SPEEDS.len() as isize - 1);
                    gtk::prelude::WidgetExt::activate_action(&p.win, "win.speed", Some(&SPEEDS[i as usize].to_variant())).ok();
                }
                _ => return glib::Propagation::Proceed,
            }
            glib::Propagation::Stop
        }));
        self.win.add_controller(keys);
    }

    /// Clicks on the picture: one plays or pauses, two go full screen; the pointer moving shows the controls again
    fn mouse(self: &Rc<Self>) {
        let click = gtk::GestureClick::new();
        click.connect_pressed(glib::clone!(#[weak(rename_to = p)] self, move |_, n, _, _| {
            if p.at.get().is_none() {
                return;
            }
            // (the second click undoes the first's pause: a double click only changes full screen)
            p.play_pause();
            if n == 2 {
                p.toggle_full();
            }
        }));
        self.video.add_controller(click);
        let motion = gtk::EventControllerMotion::new();
        let last = Rc::new(Cell::new((0.0, 0.0)));
        motion.connect_motion(glib::clone!(#[weak(rename_to = p)] self, move |_, x, y| {
            // (a window shown under a still pointer moves nothing: no wake for that)
            if last.replace((x, y)) != (x, y) {
                p.wake();
            }
        }));
        self.win.add_controller(motion);
    }

    /// Files or folders dropped on the window: queued (played, if nothing is)
    fn drops(self: &Rc<Self>) {
        let drop = gtk::DropTarget::new(gdk::FileList::static_type(), gdk::DragAction::COPY);
        drop.connect_drop(glib::clone!(#[weak(rename_to = p)] self, #[upgrade_or] false, move |_, v, _, _| {
            let Ok(list) = v.get::<gdk::FileList>() else { return false };
            p.add(&list.files());
            true
        }));
        self.win.add_controller(drop);
    }

    /// GStreamer's messages: a track's end, errors, its tags, its streams and state
    fn bus(self: &Rc<Self>) {
        let Some(bus) = self.playbin.bus() else { return };
        let w = Rc::downgrade(self);
        let watch = bus.add_watch_local(move |_, m| {
            let Some(p) = w.upgrade() else { return glib::ControlFlow::Break };
            match m.view() {
                gst::MessageView::Eos(_) => p.next(true),
                gst::MessageView::Error(e) => {
                    let _ = p.playbin.set_state(gst::State::Null);
                    let what = p.at.get().and_then(|i| p.queue.borrow().get(i).map(display_name)).unwrap_or_default();
                    p.say(&format!("Couldn't play {what}: {}", e.error()));
                    p.state_changed();
                }
                gst::MessageView::Tag(t) => p.tags(&t.tags()),
                gst::MessageView::AsyncDone(_) => {
                    p.streams();
                    p.duration();
                    if p.rate_due.take() && p.rate.get() != 1.0 {
                        p.seek_to(p.position(), true);
                    }
                }
                gst::MessageView::DurationChanged(_) => p.duration(),
                gst::MessageView::StateChanged(s) if m.src() == Some(p.playbin.upcast_ref()) && s.current() != s.old() => p.state_changed(),
                _ => {}
            }
            glib::ControlFlow::Continue
        });
        self.watch.replace(watch.ok());
    }

    // The queue

    /// Files (folders: the videos and music in them) in place of the queue, the first played
    fn replace(self: &Rc<Self>, files: &[gio::File]) {
        let q = media(files);
        let first = (!q.is_empty()).then_some(0);
        self.set_queue(q, first);
    }

    /// Files added at the queue's end; played, if nothing is
    fn add(self: &Rc<Self>, files: &[gio::File]) {
        let mut q = self.queue.borrow().clone();
        let from = q.len();
        q.extend(media(files));
        let idle = self.at.get().is_none() || self.playbin.current_state() <= gst::State::Ready;
        let at = self.at.get();
        self.set_queue(q, None);
        self.at.set(at);
        self.reorder();
        self.show_queue();
        if idle && self.queue.borrow().len() > from {
            self.start(from);
        }
    }

    fn set_queue(self: &Rc<Self>, q: Vec<gio::File>, play: Option<usize>) {
        self.queue.replace(q);
        self.at.set(None);
        if play.is_none() {
            let _ = self.playbin.set_state(gst::State::Null);
            self.state_changed();
        }
        self.reorder();
        self.show_queue();
        match play {
            Some(i) => self.start(i),
            None => self.shown(),
        }
    }

    /// The play order again (shuffle turned on or off, the queue changed)
    fn reorder(&self) {
        let len = self.queue.borrow().len();
        let o = queue::order(len, self.shuffle_btn.is_active(), self.at.get(), |n| glib::random_int_range(0, n as i32) as usize);
        self.order.replace(o);
        self.mpris_changed(&["Shuffle", "CanGoNext", "CanGoPrevious"]);
    }

    fn show_queue(self: &Rc<Self>) {
        self.list.remove_all();
        for (i, f) in self.queue.borrow().iter().enumerate() {
            let row = ui::hbox(8);
            let n = ui::label(&display_name(f), &[]);
            n.set_hexpand(true);
            n.set_ellipsize(gtk::pango::EllipsizeMode::End);
            n.set_tooltip_text(f.path().as_deref().and_then(|p| p.to_str()));
            let rm = ui::icon_button("close", "Take it out of the queue");
            rm.add_css_class("flat");
            rm.add_css_class("small");
            rm.connect_clicked(glib::clone!(#[weak(rename_to = p)] self, move |_| p.remove(i)));
            row.append(&n);
            row.append(&rm);
            let r = gtk::ListBoxRow::builder().child(&row).build();
            if Some(i) == self.at.get() {
                r.add_css_class("current");
            }
            self.list.append(&r);
        }
    }

    fn remove(self: &Rc<Self>, i: usize) {
        let mut q = self.queue.borrow().clone();
        if i >= q.len() {
            return;
        }
        q.remove(i);
        match self.at.get() {
            Some(a) if a == i => {
                self.set_queue(q, None);
            }
            Some(a) => {
                self.queue.replace(q);
                self.at.set(Some(if a > i { a - 1 } else { a }));
                self.reorder();
                self.show_queue();
            }
            None => {
                self.queue.replace(q);
                self.reorder();
                self.show_queue();
            }
        }
    }

    /// The open dialog: files (or a folder) played in place of the queue, or added to it
    fn pick(self: &Rc<Self>, folder: bool, replace: bool) {
        let filter = gtk::FileFilter::new();
        filter.set_name(Some("Videos and music"));
        filter.add_mime_type("video/*");
        filter.add_mime_type("audio/*");
        let filters = gio::ListStore::new::<gtk::FileFilter>();
        filters.append(&filter);
        let d = gtk::FileDialog::builder().title(if folder { "Add a folder" } else { "Open videos or music" }).modal(true).filters(&filters).build();
        if let Some(dir) = glib::user_special_dir(glib::UserDirectory::Videos) {
            d.set_initial_folder(Some(&gio::File::for_path(dir)));
        }
        let p = self.clone();
        let done = move |files: Vec<gio::File>| {
            if replace {
                p.replace(&files);
            } else {
                p.add(&files);
            }
        };
        if folder {
            d.select_folder(Some(&self.win), gio::Cancellable::NONE, move |r| {
                if let Ok(f) = r {
                    done(vec![f]);
                }
            });
        } else {
            d.open_multiple(Some(&self.win), gio::Cancellable::NONE, move |r| {
                if let Ok(m) = r {
                    done(m.iter::<gio::File>().filter_map(Result::ok).collect());
                }
            });
        }
    }

    // Playing

    /// The queue's item `i` played from its start
    fn start(self: &Rc<Self>, i: usize) {
        let Some(f) = self.queue.borrow().get(i).cloned() else { return };
        let _ = self.playbin.set_state(gst::State::Null);
        self.note.set_visible(false);
        self.at.set(Some(i));
        self.track.set(self.track.get() + 1);
        self.has_video.set(false);
        self.meta.replace(Meta { art_uri: None, ..Meta::default() });
        self.folder_cover(&f);
        self.playbin.set_property("uri", f.uri().as_str());
        self.playbin.set_property("suburi", subtitles_beside(&f).as_deref());
        self.rate_due.set(true);
        self.seek.set_value(0.0);
        self.seek.set_sensitive(false);
        self.pos.set_text("0:00");
        self.dur.set_text("0:00");
        if self.playbin.set_state(gst::State::Playing).is_err() {
            self.say(&format!("Couldn't play {}", display_name(&f)));
        }
        if self.shuffle_btn.is_active() && !self.order.borrow().contains(&i) {
            self.reorder();
        }
        self.show_queue();
        self.shown();
        self.mpris_changed(&["Metadata", "CanGoNext", "CanGoPrevious", "CanPlay", "CanSeek"]);
    }

    fn play_pause(self: &Rc<Self>) {
        match (self.at.get(), self.playbin.current_state()) {
            (None, _) if !self.queue.borrow().is_empty() => self.start(self.order.borrow().first().copied().unwrap_or(0)),
            (None, _) => self.pick(false, true),
            (Some(i), s) if s <= gst::State::Ready => self.start(i),
            (_, gst::State::Playing) => {
                let _ = self.playbin.set_state(gst::State::Paused);
            }
            _ => {
                let _ = self.playbin.set_state(gst::State::Playing);
            }
        }
    }

    pub fn set_playing(self: &Rc<Self>, play: bool) {
        let playing = self.playbin.current_state() == gst::State::Playing;
        if play != playing {
            self.play_pause();
        }
    }

    pub fn stop(&self) {
        let _ = self.playbin.set_state(gst::State::Ready);
        self.state_changed();
    }

    /// The next item (`ended`: this one played to its end, so repeat one plays it again); stopped at the queue's end
    fn next(self: &Rc<Self>, ended: bool) {
        let Some(at) = self.at.get() else { return };
        let n = queue::step(&self.order.borrow(), at, 1, self.repeat.get(), ended);
        match n {
            Some(i) => self.start(i),
            None => {
                // (the end: back to the start of the last, stopped, as Windows' player)
                let _ = self.playbin.set_state(gst::State::Ready);
                self.state_changed();
            }
        }
    }

    /// The one before; past its first seconds, this one from its start (as every player)
    fn previous(self: &Rc<Self>) {
        let Some(at) = self.at.get() else { return };
        if self.position() > 3.0 {
            self.seek_to(0.0, true);
            return;
        }
        let rep = if self.repeat.get() == Repeat::One { Repeat::All } else { self.repeat.get() };
        match queue::step(&self.order.borrow(), at, -1, rep, false) {
            Some(i) => self.start(i),
            None => self.seek_to(0.0, true),
        }
    }

    pub fn position(&self) -> f64 {
        self.playbin.query_position::<gst::ClockTime>().map(|t| t.nseconds() as f64 / 1e9).unwrap_or(0.0)
    }
    pub fn length(&self) -> Option<f64> {
        self.playbin.query_duration::<gst::ClockTime>().map(|t| t.nseconds() as f64 / 1e9)
    }

    /// To `secs` in (`accurate`: the exact frame, else the nearest key frame: quick while dragging)
    pub fn seek_to(&self, secs: f64, accurate: bool) {
        if self.playbin.current_state() < gst::State::Paused {
            return;
        }
        let secs = match self.length() {
            Some(l) => secs.clamp(0.0, l),
            None => secs.max(0.0),
        };
        let flags = gst::SeekFlags::FLUSH | if accurate { gst::SeekFlags::ACCURATE } else { gst::SeekFlags::KEY_UNIT | gst::SeekFlags::SNAP_NEAREST };
        let t = gst::ClockTime::from_nseconds((secs * 1e9) as u64);
        if self.playbin.seek(self.rate.get(), flags, gst::SeekType::Set, t, gst::SeekType::None, gst::ClockTime::NONE).is_ok() {
            self.seek.set_value(secs);
            self.pos.set_text(&queue::clock(secs as u64));
            if let Some(m) = self.mpris.borrow().as_ref() {
                m.seeked((secs * 1e6) as i64);
            }
        }
    }

    pub fn seek_by(&self, secs: f64) {
        self.seek_to(self.position() + secs, true);
    }

    fn set_rate(&self, r: f64) {
        self.rate.set(r);
        self.seek_to(self.position(), true);
        self.mpris_changed(&["Rate"]);
    }
    pub fn set_rate_from(&self, r: f64) {
        let s = SPEEDS.iter().min_by(|a, b| {
            let d = |x: &&str| (x.parse::<f64>().unwrap_or(1.0) - r).abs();
            d(a).total_cmp(&d(b))
        });
        if let Some(s) = s {
            gtk::prelude::WidgetExt::activate_action(&self.win, "win.speed", Some(&s.to_variant())).ok();
        }
    }

    fn set_repeat(&self, r: Repeat) {
        self.repeat.set(r);
        let (icon, tip) = match r {
            Repeat::Off => ("repeat", "Repeat: off"),
            Repeat::All => ("repeat", "Repeat: all"),
            Repeat::One => ("repeat_one", "Repeat: this one"),
        };
        self.repeat_btn.set_label(icon);
        self.repeat_btn.set_tooltip_text(Some(tip));
        if r == Repeat::Off {
            self.repeat_btn.remove_css_class("on");
        } else {
            self.repeat_btn.add_css_class("on");
        }
        self.mpris_changed(&["LoopStatus", "CanGoNext", "CanGoPrevious"]);
    }

    /// The slider's 0-100 as heard: cubic, as the system's own volume (a linear one's top half all sounds alike)
    fn volume_changed(&self, v: f64) {
        self.playbin.set_property("volume", (v / 100.0).powi(3));
        if v > 0.0 && self.playbin.property::<bool>("mute") {
            self.set_mute(false);
        }
        self.mute_icon();
        self.mpris_changed(&["Volume"]);
    }
    pub fn volume(&self) -> f64 {
        self.volume.value() / 100.0
    }
    pub fn set_volume(&self, v: f64) {
        self.volume.set_value(v.clamp(0.0, 1.0) * 100.0);
    }
    fn set_mute(&self, m: bool) {
        self.playbin.set_property("mute", m);
        self.mute_icon();
    }
    fn mute_icon(&self) {
        let v = self.volume.value();
        let icon = if self.playbin.property::<bool>("mute") || v == 0.0 {
            "volume_off"
        } else if v < 50.0 {
            "volume_down"
        } else {
            "volume_up"
        };
        self.mute.set_label(icon);
    }

    // What's shown

    /// Every 250 ms: where it is
    fn tick(&self) {
        if self.playbin.current_state() < gst::State::Paused {
            return;
        }
        if self.dragged.get().is_some_and(|t| t.elapsed() < Duration::from_millis(400)) {
            return;
        }
        let p = self.position();
        self.seek.set_value(p);
        self.pos.set_text(&queue::clock(p as u64));
    }

    fn duration(&self) {
        if let Some(l) = self.length() {
            self.seek.set_range(0.0, l.max(1.0));
            self.seek.set_sensitive(true);
            self.dur.set_text(&queue::clock(l as u64));
            self.mpris_changed(&["Metadata"]);
        }
    }

    /// Its tags merged into what's known (a cover, title, artist, album)
    fn tags(&self, t: &gst::TagList) {
        let mut m = self.meta.borrow_mut();
        let mut changed = false;
        if let Some(v) = t.get::<gst::tags::Title>() {
            m.title = Some(v.get().to_string());
            changed = true;
        }
        if let Some(v) = t.get::<gst::tags::Artist>() {
            m.artist = Some(v.get().to_string());
            changed = true;
        }
        if let Some(v) = t.get::<gst::tags::Album>() {
            m.album = Some(v.get().to_string());
            changed = true;
        }
        let image = t.get::<gst::tags::Image>().or_else(|| t.get::<gst::tags::PreviewImage>());
        if let Some(tex) = image.and_then(|s| s.get().buffer_owned()).and_then(|b| {
            let map = b.map_readable().ok()?;
            gdk::Texture::from_bytes(&glib::Bytes::from(map.as_slice())).ok()
        }) {
            m.art_uri = art_file(&tex, self.track.get());
            m.art = Some(tex);
            changed = true;
        }
        drop(m);
        if changed {
            self.shown();
            self.mpris_changed(&["Metadata"]);
        }
    }

    /// A cover in the file's folder (cover.jpg, folder.png...), until its tags bring one of its own
    fn folder_cover(&self, f: &gio::File) {
        let Some(dir) = f.parent().and_then(|d| d.path()) else { return };
        let found = ["cover", "folder", "Cover", "Folder", "front", "album"]
            .iter()
            .flat_map(|n| ["jpg", "jpeg", "png", "webp"].map(|e| dir.join(format!("{n}.{e}"))))
            .find(|p| p.is_file());
        if let Some(p) = found
            && let Ok(t) = gdk::Texture::from_filename(&p)
        {
            let mut m = self.meta.borrow_mut();
            m.art = Some(t);
            m.art_uri = Some(gio::File::for_path(&p).uri().to_string());
        }
    }

    /// Its video, or its cover and names; the window's title
    fn shown(&self) {
        let Some(f) = self.at.get().and_then(|i| self.queue.borrow().get(i).cloned()) else {
            self.stack.set_visible_child_name("empty");
            self.name.set_text("");
            self.win.set_title(Some("Media Player"));
            return;
        };
        let m = self.meta.borrow();
        let title = m.title.clone().filter(|t| !t.trim().is_empty() && !self.has_video.get()).unwrap_or_else(|| display_name(&f));
        let by: Vec<&str> = [m.artist.as_deref(), m.album.as_deref()].into_iter().flatten().collect();
        self.song.set_text(&title);
        self.by.set_text(&by.join(" · "));
        self.by.set_visible(!by.is_empty());
        self.art.set_paintable(m.art.as_ref());
        self.art.set_visible(m.art.is_some());
        self.art_none.set_visible(m.art.is_none());
        let line = if by.is_empty() || self.has_video.get() { title.clone() } else { format!("{title} — {}", by.join(" · ")) };
        self.name.set_text(&line);
        self.name.set_tooltip_text(Some(&line));
        self.win.set_title(Some(&format!("{title} - Media Player")));
        self.stack.set_visible_child_name(if self.has_video.get() { "video" } else { "music" });
    }

    /// Its streams known (it's started): video or not, and the audio tracks and subtitles to pick from
    fn streams(self: &Rc<Self>) {
        let v = self.playbin.property::<i32>("n-video") > 0;
        if v != self.has_video.get() {
            self.has_video.set(v);
            self.shown();
        }
        self.menu_rebuild();
        self.state_changed();
    }

    /// Speed, then the audio tracks (two or more) and subtitles (any)
    fn menu_rebuild(&self) {
        self.menu.remove_all();
        let speed = gio::Menu::new();
        for s in SPEEDS {
            let label = if *s == "1" { "Normal".to_string() } else { format!("{s}×") };
            let i = gio::MenuItem::new(Some(&label), None);
            i.set_action_and_target_value(Some("win.speed"), Some(&s.to_variant()));
            speed.append_item(&i);
        }
        self.menu.append_section(Some("Speed"), &speed);
        let tracks = |kind: &str, n: i32| -> Vec<String> {
            (0..n)
                .map(|i| {
                    let t = self.playbin.emit_by_name::<Option<gst::TagList>>(&format!("get-{kind}-tags"), &[&i]);
                    let title = t.as_ref().and_then(|t| t.get::<gst::tags::Title>().map(|v| v.get().to_string()));
                    let lang = t.as_ref().and_then(|t| t.get::<gst::tags::LanguageCode>().map(|v| v.get().to_string()));
                    match (title, lang) {
                        (Some(t), Some(l)) => format!("{t} ({l})"),
                        (Some(t), None) => t,
                        (None, Some(l)) => format!("Track {} ({l})", i + 1),
                        (None, None) => format!("Track {}", i + 1),
                    }
                })
                .collect()
        };
        let audio = tracks("audio", self.playbin.property::<i32>("n-audio"));
        if audio.len() > 1 {
            let m = gio::Menu::new();
            for (i, a) in audio.iter().enumerate() {
                let it = gio::MenuItem::new(Some(a), None);
                it.set_action_and_target_value(Some("win.audio"), Some(&(i as i32).to_variant()));
                m.append_item(&it);
            }
            self.menu.append_section(Some("Audio"), &m);
            if let Some(a) = self.win.lookup_action("audio") {
                a.change_state(&self.playbin.property::<i32>("current-audio").to_variant());
            }
        }
        let subs = tracks("text", self.playbin.property::<i32>("n-text"));
        if !subs.is_empty() {
            let m = gio::Menu::new();
            let off = gio::MenuItem::new(Some("Off"), None);
            off.set_action_and_target_value(Some("win.subtitle"), Some(&(-1i32).to_variant()));
            m.append_item(&off);
            for (i, a) in subs.iter().enumerate() {
                let it = gio::MenuItem::new(Some(a), None);
                it.set_action_and_target_value(Some("win.subtitle"), Some(&(i as i32).to_variant()));
                m.append_item(&it);
            }
            self.menu.append_section(Some("Subtitles"), &m);
            let on = has_flag(&self.playbin, "text");
            if let Some(a) = self.win.lookup_action("subtitle") {
                a.change_state(&(if on { self.playbin.property::<i32>("current-text") } else { -1 }).to_variant());
            }
        }
    }

    /// Playing or not: the button, the screen kept on while a video plays, MPRIS
    fn state_changed(&self) {
        let playing = self.playbin.current_state() == gst::State::Playing;
        self.play.set_label(if playing { "pause" } else { "play_arrow" });
        self.play.set_tooltip_text(Some(if playing { "Pause (Space)" } else { "Play (Space)" }));
        if playing && self.has_video.get() {
            if self.inhibit.get() == 0 {
                let app = self.win.application();
                let c = app.map(|a| a.inhibit(Some(&self.win), gtk::ApplicationInhibitFlags::IDLE, Some("Playing a video"))).unwrap_or(0);
                self.inhibit.set(c);
            }
        } else {
            self.uninhibit();
        }
        if !playing {
            self.wake();
        }
        self.mpris_changed(&["PlaybackStatus"]);
    }
    fn uninhibit(&self) {
        let c = self.inhibit.replace(0);
        if c != 0
            && let Some(app) = self.win.application()
        {
            app.uninhibit(c);
        }
    }

    pub fn status(&self) -> &'static str {
        match (self.at.get(), self.playbin.current_state()) {
            (Some(_), gst::State::Playing) => "Playing",
            (Some(_), gst::State::Paused) => "Paused",
            _ => "Stopped",
        }
    }

    fn say(&self, text: &str) {
        self.note.set_text(text);
        self.note.set_visible(true);
    }

    // Full screen

    fn toggle_full(&self) {
        if self.win.is_fullscreen() {
            self.win.unfullscreen();
        } else {
            self.win.fullscreen();
        }
    }

    /// Full screen: the picture edge to edge, the controls over it (hidden while it plays); back in the window, below
    fn fullscreen_changed(&self) {
        let fs = self.win.is_fullscreen();
        let m = if fs { 0 } else { 20 };
        self.content.set_margin_top(m);
        self.content.set_margin_bottom(m);
        self.content.set_margin_start(m);
        self.content.set_margin_end(m);
        self.bar.unparent();
        if fs {
            self.win.add_css_class("fullscreen");
            self.bar.set_valign(gtk::Align::End);
            self.overlay.add_overlay(&self.bar);
        } else {
            self.win.remove_css_class("fullscreen");
            self.bar.set_valign(gtk::Align::Fill);
            self.content.append(&self.bar);
        }
        // (the queue out of the way while watching, back after)
        self.side.set_visible(!fs);
        self.full.set_label(if fs { "fullscreen_exit" } else { "fullscreen" });
        self.full.set_tooltip_text(Some(if fs { "Leave full screen (F, Esc)" } else { "Full screen (F)" }));
        self.wake();
    }

    /// The controls (and pointer) shown; hidden again after 3 s in full screen while a video plays
    fn wake(&self) {
        self.bar.set_reveal_child(true);
        self.win.set_cursor(None);
        if let Some(s) = self.hide.take() {
            s.remove();
        }
        if !self.win.is_fullscreen() {
            return;
        }
        let me = PLAYER.with_borrow(|p| p.clone());
        let id = glib::timeout_add_local_once(Duration::from_secs(3), move || {
            let Some(p) = me.upgrade() else { return };
            p.hide.take();
            if p.win.is_fullscreen() && p.has_video.get() && p.playbin.current_state() == gst::State::Playing {
                p.bar.set_reveal_child(false);
                p.win.set_cursor_from_name(Some("none"));
            }
        });
        self.hide.replace(Some(id));
    }

    // MPRIS

    fn mpris_changed(&self, props: &[&str]) {
        if let Some(m) = self.mpris.borrow().as_ref() {
            m.changed(self, props);
        }
    }

    /// MPRIS's Metadata: the track (numbered as played), its length, names, file and cover
    pub fn metadata(&self) -> HashMap<String, glib::Variant> {
        let mut d = HashMap::new();
        let Some(f) = self.at.get().and_then(|i| self.queue.borrow().get(i).cloned()) else { return d };
        let m = self.meta.borrow();
        let id = format!("/org/agros/MediaPlayer/Track/{}", self.track.get());
        if let Ok(o) = glib::variant::ObjectPath::try_from(id) {
            d.insert("mpris:trackid".into(), o.to_variant());
        }
        if let Some(l) = self.length() {
            d.insert("mpris:length".into(), ((l * 1e6) as i64).to_variant());
        }
        let title = m.title.clone().filter(|t| !t.trim().is_empty()).unwrap_or_else(|| display_name(&f));
        d.insert("xesam:title".into(), title.to_variant());
        if let Some(a) = &m.artist {
            d.insert("xesam:artist".into(), vec![a.clone()].to_variant());
        }
        if let Some(a) = &m.album {
            d.insert("xesam:album".into(), a.to_variant());
        }
        d.insert("xesam:url".into(), f.uri().to_string().to_variant());
        if let Some(a) = &m.art_uri {
            d.insert("mpris:artUrl".into(), a.to_variant());
        }
        d
    }

    pub fn can_go(&self, step: isize) -> bool {
        self.at.get().is_some_and(|at| queue::step(&self.order.borrow(), at, step, self.repeat.get(), false).is_some())
    }
    pub fn repeat(&self) -> Repeat {
        self.repeat.get()
    }
    pub fn set_repeat_from(&self, r: Repeat) {
        self.set_repeat(r);
    }
    pub fn shuffle(&self) -> bool {
        self.shuffle_btn.is_active()
    }
    pub fn set_shuffle(&self, s: bool) {
        self.shuffle_btn.set_active(s);
    }
    pub fn rate(&self) -> f64 {
        self.rate.get()
    }
    pub fn has_track(&self) -> bool {
        self.at.get().is_some()
    }
    pub fn mpris_next(self: &Rc<Self>) {
        self.next(false);
    }
    pub fn mpris_previous(self: &Rc<Self>) {
        self.previous();
    }
    pub fn mpris_play_pause(self: &Rc<Self>) {
        self.play_pause();
    }
    pub fn open_uri(self: &Rc<Self>, uri: &str) {
        self.replace(&[gio::File::for_uri(uri)]);
    }
}

/// A file's name as shown: without its extension
fn display_name(f: &gio::File) -> String {
    let n = f.basename().map(|b| b.to_string_lossy().into_owned()).unwrap_or_else(|| f.uri().to_string());
    match n.rsplit_once('.') {
        Some((stem, ext)) if !stem.is_empty() && ext.len() <= 5 => stem.to_string(),
        _ => n,
    }
}

/// Is it a video or music (by its name, as the file dialog's filter)
fn is_media(name: &str) -> bool {
    let (t, _) = gio::content_type_guess(Some(name), None);
    let m = gio::content_type_get_mime_type(&t).map(|m| m.to_string()).unwrap_or_default();
    m.starts_with("video/") || m.starts_with("audio/")
}

/// Files as queued: folders' videos and music (by name, one level down) in their place
fn media(files: &[gio::File]) -> Vec<gio::File> {
    let mut out = Vec::new();
    for f in files {
        if f.query_file_type(gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE) != gio::FileType::Directory {
            out.push(f.clone());
            continue;
        }
        let Ok(e) = f.enumerate_children("standard::name,standard::type", gio::FileQueryInfoFlags::NONE, gio::Cancellable::NONE) else { continue };
        let mut inside: Vec<(glib::FilenameCollationKey, gio::File)> = e
            .filter_map(Result::ok)
            .filter(|i| i.file_type() == gio::FileType::Regular && is_media(&i.name().to_string_lossy()))
            .map(|i| (glib::FilenameCollationKey::from(i.name().to_string_lossy().as_ref()), f.child(i.name())))
            .collect();
        inside.sort_by(|a, b| a.0.cmp(&b.0));
        out.extend(inside.into_iter().map(|(_, f)| f));
    }
    out
}

/// A subtitles file beside the video, of the same name (.srt, .ass, .ssa, .vtt, .sub), as players pick up
fn subtitles_beside(f: &gio::File) -> Option<String> {
    let p = f.path()?;
    ["srt", "ass", "ssa", "vtt", "sub"].iter().map(|e| p.with_extension(e)).find(|s| s.is_file()).map(|s| gio::File::for_path(s).uri().to_string())
}

/// A cover from tags as a file for MPRIS (the shell shows it): in the runtime folder, one per track
fn art_file(t: &gdk::Texture, track: u32) -> Option<String> {
    let dir = glib::user_runtime_dir().join("agros-media-player");
    std::fs::create_dir_all(&dir).ok()?;
    for e in std::fs::read_dir(&dir).ok()?.flatten() {
        let _ = std::fs::remove_file(e.path());
    }
    let f = dir.join(format!("cover-{track}.png"));
    t.save_to_png(&f).ok()?;
    Some(gio::File::for_path(f).uri().to_string())
}

/// playbin's flags (GstPlayFlags) by nick: one turned on or off, the others kept
fn set_flag(e: &gst::Element, nick: &str, on: bool) {
    let v = e.property_value("flags");
    let Some(c) = glib::FlagsClass::with_type(v.type_()) else { return };
    let Some(b) = c.builder_with_value(v) else { return };
    let b = if on { b.set_by_nick(nick) } else { b.unset_by_nick(nick) };
    if let Some(v) = b.build() {
        e.set_property_from_value("flags", &v);
    }
}
fn has_flag(e: &gst::Element, nick: &str) -> bool {
    let v = e.property_value("flags");
    glib::FlagsClass::with_type(v.type_()).is_some_and(|c| c.is_set_by_nick(&v, nick))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_lose_their_extension_only() {
        assert_eq!(display_name(&gio::File::for_path("/m/01 Song.flac")), "01 Song");
        assert_eq!(display_name(&gio::File::for_path("/m/My.Movie.2024.mkv")), "My.Movie.2024");
        assert_eq!(display_name(&gio::File::for_path("/m/.hidden")), ".hidden");
        assert!(is_media("a.mkv") && is_media("b.flac") && is_media("c.mp3") && !is_media("d.txt") && !is_media("e.jpg"));
    }

    #[test]
    fn a_folder_queues_its_media_in_name_order_and_subtitles_are_found() {
        let d = std::env::temp_dir().join(format!("agros-media-test-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        for n in ["Episode 10.mkv", "Episode 2.mkv", "notes.txt", "Episode 2.srt"] {
            std::fs::write(d.join(n), b"").unwrap();
        }
        let q = media(&[gio::File::for_path(&d)]);
        let names: Vec<String> = q.iter().map(display_name).collect();
        assert_eq!(names, ["Episode 2", "Episode 10"]);
        assert!(subtitles_beside(&q[0]).unwrap().ends_with("Episode%202.srt"));
        assert!(subtitles_beside(&q[1]).is_none());
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn subtitles_turn_off_and_on_by_their_flag() {
        gst::init().unwrap();
        let p = gst::ElementFactory::make("playbin").build().unwrap();
        assert!(has_flag(&p, "text"));
        set_flag(&p, "text", false);
        assert!(!has_flag(&p, "text") && has_flag(&p, "audio") && has_flag(&p, "video"));
        set_flag(&p, "text", true);
        assert!(has_flag(&p, "text"));
    }
}
