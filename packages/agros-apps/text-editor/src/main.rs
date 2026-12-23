//! Text Editor: AgrOS's text editor (in GNOME Text Editor's place, Notepad's) in Caelestia's style. Plain text files in
//! tabs; open, save (over the old file only once the new one is whole, its permissions kept), save as; find and
//! replace; long lines wrapped or not; the cursor's line and column. Files open in the one window (a new tab each), as
//! Open With and the command line give them. Text that isn't UTF-8 is read as Latin-1 and saved as UTF-8.

mod text;

use agros_theme::ui;
use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::RefCell,
    path::{Path, PathBuf},
    rc::{Rc, Weak},
};

const APP_ID: &str = "org.agros.TextEditor";

thread_local! {
    // (the window's state, for files opened while it's open: one window, a tab each)
    static UI: RefCell<Weak<Ui>> = const { RefCell::new(Weak::new()) };
}

fn main() -> glib::ExitCode {
    let app = gtk::Application::builder().application_id(APP_ID).flags(gio::ApplicationFlags::HANDLES_OPEN).build();
    app.connect_startup(|_| agros_theme::install());
    app.connect_activate(|app| ui_for(app).win.present());
    app.connect_open(|app, files, _| {
        let ui = ui_for(app);
        for f in files {
            if let Some(p) = f.path() {
                ui.open(&p);
            }
        }
        ui.win.present();
    });
    app.run()
}

/// The window's state, the window made if there's none
fn ui_for(app: &gtk::Application) -> Rc<Ui> {
    if let Some(ui) = UI.with_borrow(|w| w.upgrade()) {
        return ui;
    }
    let ui = Ui::new(app);
    UI.with_borrow_mut(|w| *w = Rc::downgrade(&ui));
    ui
}

/// One open file (or a new one, no path yet)
struct Doc {
    path: RefCell<Option<PathBuf>>,
    buffer: gtk::TextBuffer,
    view: gtk::TextView,
    tab: gtk::Label,
    page: gtk::ScrolledWindow,
}

impl Doc {
    fn name(&self) -> String {
        self.path
            .borrow()
            .as_ref()
            .and_then(|p| p.file_name())
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "New document".into())
    }
    fn text(&self) -> String {
        let (a, b) = self.buffer.bounds();
        self.buffer.text(&a, &b, true).to_string()
    }
    /// The tab says the name, with a dot while there are changes not saved
    fn retitle(&self) {
        let n = self.name();
        self.tab.set_text(&if self.buffer.is_modified() { format!("• {n}") } else { n });
    }
}

struct Ui {
    win: gtk::ApplicationWindow,
    tabs: gtk::Notebook,
    docs: RefCell<Vec<Rc<Doc>>>,
    status: gtk::Label,
    note: gtk::Label,
    wrap: gtk::ToggleButton,
    find_bar: gtk::Revealer,
    find: gtk::SearchEntry,
    replace: gtk::Entry,
    case: gtk::ToggleButton,
}

impl Ui {
    fn new(app: &gtk::Application) -> Rc<Ui> {
        let open = ui::icon_button("folder_open", "Open (Ctrl+O)");
        let new = ui::icon_button("add", "New (Ctrl+N)");
        let save = ui::icon_button("save", "Save (Ctrl+S)");
        let find_btn = ui::icon_button("search", "Find and replace (Ctrl+F)");
        let top = ui::hbox(8);
        top.append(&open);
        top.append(&new);
        top.append(&save);
        top.append(&gtk::Box::builder().hexpand(true).build());
        top.append(&find_btn);

        // Find and replace, under the buttons
        let find = gtk::SearchEntry::builder().placeholder_text("Find").hexpand(true).build();
        let replace = gtk::Entry::builder().placeholder_text("Replace with").hexpand(true).build();
        let case = gtk::ToggleButton::builder().label("Aa").tooltip_text("Match case").build();
        let prev = ui::icon_button("keyboard_arrow_up", "Previous (Shift+Enter)");
        let next = ui::icon_button("keyboard_arrow_down", "Next (Enter)");
        let one = ui::button("Replace", &[]);
        let all = ui::button("Replace all", &[]);
        let close_find = ui::icon_button("close", "Close (Esc)");
        close_find.add_css_class("flat");
        let fb = ui::hbox(8);
        for w in [find.upcast_ref::<gtk::Widget>(), case.upcast_ref(), prev.upcast_ref(), next.upcast_ref(), replace.upcast_ref(),
            one.upcast_ref(), all.upcast_ref(), close_find.upcast_ref()]
        {
            fb.append(w);
        }
        let find_bar = gtk::Revealer::builder().child(&fb).build();

        let tabs = gtk::Notebook::builder().scrollable(true).show_border(false).vexpand(true).build();
        let status = ui::label("", &["sub", "mono"]);
        let note = ui::label("", &["sub"]);
        note.set_hexpand(true);
        note.set_halign(gtk::Align::End);
        let wrap = gtk::ToggleButton::builder().label("wrap_text").tooltip_text("Wrap long lines").active(true).build();
        wrap.add_css_class("icon");
        wrap.add_css_class("flat");
        let bottom = ui::hbox(12);
        bottom.append(&status);
        bottom.append(&note);
        bottom.append(&wrap);

        let content = ui::vbox(12);
        content.append(&top);
        content.append(&find_bar);
        content.append(&tabs);
        content.append(&bottom);
        let win = ui::window(app, "Text Editor", 900, 680, &content);
        ui::app_css(&win, CSS);

        let ui = Rc::new(Ui { win, tabs, docs: RefCell::new(Vec::new()), status, note, wrap, find_bar, find, replace, case });

        open.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.open_dialog()));
        new.connect_clicked(glib::clone!(#[weak] ui, move |_| {
            ui.add(None, "");
        }));
        save.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.save(false)));
        find_btn.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.show_find()));
        close_find.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.hide_find()));
        ui.find.connect_activate(glib::clone!(#[weak] ui, move |_| ui.find_next(true)));
        ui.find.connect_search_changed(glib::clone!(#[weak] ui, move |_| ui.find_from_start()));
        next.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.find_next(true)));
        prev.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.find_next(false)));
        one.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.replace_one()));
        all.connect_clicked(glib::clone!(#[weak] ui, move |_| ui.replace_all()));
        ui.wrap.connect_toggled(glib::clone!(#[weak] ui, move |w| {
            for d in ui.docs.borrow().iter() {
                d.view.set_wrap_mode(if w.is_active() { gtk::WrapMode::WordChar } else { gtk::WrapMode::None });
            }
        }));
        ui.tabs.connect_switch_page(glib::clone!(#[weak] ui, move |_, _, n| {
            if let Some(d) = ui.docs.borrow().get(n as usize) {
                ui.win.set_title(Some(&format!("{} – Text Editor", d.name())));
                ui.show_cursor(d);
            }
        }));

        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(glib::clone!(#[weak] ui, #[upgrade_or] glib::Propagation::Proceed, move |_, key, _, mods| {
            let ctrl = mods.contains(gdk::ModifierType::CONTROL_MASK);
            let shift = mods.contains(gdk::ModifierType::SHIFT_MASK);
            match (ctrl, key.to_lower()) {
                (true, gdk::Key::n) => {
                    ui.add(None, "");
                }
                (true, gdk::Key::o) => ui.open_dialog(),
                (true, gdk::Key::s) => ui.save(shift),
                (true, gdk::Key::w) => ui.close_current(),
                (true, gdk::Key::q) => ui.win.close(),
                (true, gdk::Key::f) | (true, gdk::Key::h) => ui.show_find(),
                (false, gdk::Key::Escape) if ui.find_bar.reveals_child() => ui.hide_find(),
                (false, gdk::Key::Return) if shift && ui.find.has_focus() => ui.find_next(false),
                _ => return glib::Propagation::Proceed,
            }
            glib::Propagation::Stop
        }));
        ui.win.add_controller(keys);

        // Closing with changes not saved: asked first
        ui.win.connect_close_request(glib::clone!(#[weak] ui, #[upgrade_or] glib::Propagation::Proceed, move |win| {
            let unsaved: Vec<String> = ui.docs.borrow().iter().filter(|d| d.buffer.is_modified()).map(|d| d.name()).collect();
            if unsaved.is_empty() {
                return glib::Propagation::Proceed;
            }
            let w = win.clone();
            ui::confirm(win, "Close without saving?", &format!("Not saved: {}.", unsaved.join(", ")), "Close anyway", true, move || {
                for d in UI.with_borrow(|u| u.upgrade()).map(|u| u.docs.borrow().clone()).unwrap_or_default() {
                    d.buffer.set_modified(false);
                }
                w.close();
            });
            glib::Propagation::Stop
        }));

        ui.add(None, "");
        ui::keep_alive(&ui.win, ui.clone());
        ui
    }

    fn current(&self) -> Option<Rc<Doc>> {
        self.tabs.current_page().and_then(|n| self.docs.borrow().get(n as usize).cloned())
    }

    /// A tab for a file (or a new document), shown
    fn add(self: &Rc<Self>, path: Option<PathBuf>, content: &str) -> Rc<Doc> {
        let buffer = gtk::TextBuffer::new(None);
        buffer.set_text(content);
        buffer.set_modified(false);
        let view = gtk::TextView::builder().buffer(&buffer).monospace(true).top_margin(16).bottom_margin(16).left_margin(20)
            .right_margin(20).wrap_mode(if self.wrap.is_active() { gtk::WrapMode::WordChar } else { gtk::WrapMode::None }).build();
        view.add_css_class("editor");
        let page = gtk::ScrolledWindow::builder().child(&view).build();
        page.add_css_class("card");
        page.set_overflow(gtk::Overflow::Hidden);
        // The tab: its name, and a button that closes it
        let tab = gtk::Label::new(None);
        let close = ui::icon_button("close", "Close (Ctrl+W)");
        close.add_css_class("flat");
        close.add_css_class("tab-close");
        let tab_box = ui::hbox(4);
        tab_box.append(&tab);
        tab_box.append(&close);
        let doc = Rc::new(Doc { path: RefCell::new(path), buffer, view, tab, page });
        doc.retitle();
        doc.buffer.connect_modified_changed(glib::clone!(#[weak] doc, move |_| doc.retitle()));
        doc.buffer.connect_notify_local(Some("cursor-position"), glib::clone!(#[weak(rename_to = ui)] self, #[weak] doc, move |_, _| ui.show_cursor(&doc)));
        close.connect_clicked(glib::clone!(#[weak(rename_to = ui)] self, #[weak] doc, move |_| ui.close(&doc)));
        self.docs.borrow_mut().push(doc.clone());
        let n = self.tabs.append_page(&doc.page, Some(&tab_box));
        self.tabs.set_show_tabs(true);
        self.tabs.set_current_page(Some(n));
        doc.view.grab_focus();
        doc
    }

    /// A file opened: in its tab if it's open already; in the new document's place if that's empty and untouched
    fn open(self: &Rc<Self>, path: &Path) {
        let path = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
        if let Some(i) = self.docs.borrow().iter().position(|d| d.path.borrow().as_deref() == Some(path.as_path())) {
            self.tabs.set_current_page(Some(i as u32));
            return;
        }
        let bytes = match std::fs::read(&path) {
            Ok(b) => b,
            Err(e) => return ui::tell(&self.win, &format!("Couldn't open {}", path.display()), &e.to_string()),
        };
        let Some((content, latin1)) = text::decode(&bytes) else {
            return ui::tell(&self.win, &format!("{} isn't a text file", path.display()), "Text Editor opens text only.");
        };
        let blank = self.docs.borrow().len() == 1
            && self.docs.borrow()[0].path.borrow().is_none()
            && !self.docs.borrow()[0].buffer.is_modified()
            && self.docs.borrow()[0].text().is_empty();
        if blank {
            let d = self.docs.borrow_mut().remove(0);
            self.tabs.remove_page(Some(0));
            drop(d);
        }
        let doc = self.add(Some(path), &content);
        doc.buffer.place_cursor(&doc.buffer.start_iter());
        self.note.set_text(if latin1 { "Read as Latin-1: saved as UTF-8" } else { "" });
    }

    fn open_dialog(self: &Rc<Self>) {
        let d = gtk::FileDialog::builder().title("Open").modal(true).build();
        let ui = self.clone();
        d.open_multiple(Some(&self.win), gio::Cancellable::NONE, move |r| {
            if let Ok(files) = r {
                for f in files.iter::<gio::File>().flatten() {
                    if let Some(p) = f.path() {
                        ui.open(&p);
                    }
                }
            }
        });
    }

    /// Saved where it was (as: a new place asked for, as is a new document's); `then` once it's saved
    fn save_doc(self: &Rc<Self>, doc: &Rc<Doc>, as_new: bool, then: Option<Box<dyn Fn()>>) {
        let path = doc.path.borrow().clone();
        match path {
            Some(p) if !as_new => {
                match text::write(&p, &doc.text()) {
                    Ok(()) => {
                        doc.buffer.set_modified(false);
                        self.note.set_text("");
                        if let Some(t) = then {
                            t();
                        }
                    }
                    Err(e) => ui::tell(&self.win, &format!("Couldn't save {}", p.display()), &e.to_string()),
                }
            }
            _ => {
                let d = gtk::FileDialog::builder().title("Save as").modal(true).initial_name(doc.name()).build();
                if let Some(dir) = path.as_ref().and_then(|p| p.parent()) {
                    d.set_initial_folder(Some(&gio::File::for_path(dir)));
                }
                let (ui, doc) = (self.clone(), doc.clone());
                d.save(Some(&self.win), gio::Cancellable::NONE, move |r| {
                    if let Some(p) = r.ok().and_then(|f| f.path()) {
                        *doc.path.borrow_mut() = Some(p);
                        doc.retitle();
                        ui.win.set_title(Some(&format!("{} – Text Editor", doc.name())));
                        ui.save_doc(&doc, false, then);
                    }
                });
            }
        }
    }
    fn save(self: &Rc<Self>, as_new: bool) {
        if let Some(d) = self.current() {
            self.save_doc(&d, as_new, None);
        }
    }

    /// A tab closed (asked first if it has changes); the last one closed leaves a new document
    fn close(self: &Rc<Self>, doc: &Rc<Doc>) {
        if !doc.buffer.is_modified() {
            return self.drop_doc(doc);
        }
        let d = gtk::AlertDialog::builder()
            .message(format!("Save changes to {}?", doc.name()))
            .detail("They're lost if you don't.")
            .buttons(["Cancel", "Don't save", "Save"])
            .cancel_button(0)
            .default_button(2)
            .modal(true)
            .build();
        let (ui, doc) = (self.clone(), doc.clone());
        d.choose(Some(&self.win), gio::Cancellable::NONE, move |r| match r {
            Ok(1) => ui.drop_doc(&doc),
            Ok(2) => {
                let (u, dd) = (ui.clone(), doc.clone());
                ui.save_doc(&doc, false, Some(Box::new(move || u.drop_doc(&dd))));
            }
            _ => {}
        });
    }
    fn close_current(self: &Rc<Self>) {
        if let Some(d) = self.current() {
            self.close(&d);
        }
    }
    fn drop_doc(self: &Rc<Self>, doc: &Rc<Doc>) {
        let Some(i) = self.docs.borrow().iter().position(|d| Rc::ptr_eq(d, doc)) else { return };
        self.docs.borrow_mut().remove(i);
        self.tabs.remove_page(Some(i as u32));
        if self.docs.borrow().is_empty() {
            self.add(None, "");
        }
    }

    fn show_cursor(&self, doc: &Doc) {
        let it = doc.buffer.iter_at_mark(&doc.buffer.get_insert());
        self.status.set_text(&format!("Ln {}, Col {}", it.line() + 1, it.line_offset() + 1));
    }

    fn show_find(&self) {
        self.find_bar.set_reveal_child(true);
        // (what's selected, if anything, is what's looked for)
        if let Some(d) = self.current()
            && let Some((a, b)) = d.buffer.selection_bounds()
        {
            let s = d.buffer.text(&a, &b, false);
            if !s.contains('\n') {
                self.find.set_text(&s);
            }
        }
        self.find.grab_focus();
    }
    fn hide_find(&self) {
        self.find_bar.set_reveal_child(false);
        if let Some(d) = self.current() {
            d.view.grab_focus();
        }
    }
    fn flags(&self) -> gtk::TextSearchFlags {
        let f = gtk::TextSearchFlags::TEXT_ONLY | gtk::TextSearchFlags::VISIBLE_ONLY;
        if self.case.is_active() { f } else { f | gtk::TextSearchFlags::CASE_INSENSITIVE }
    }
    /// The next (or previous) match after the cursor selected and shown, from the other end if there's none before it
    fn find_next(&self, forward: bool) {
        let Some(d) = self.current() else { return };
        let q = self.find.text();
        if q.is_empty() {
            return;
        }
        let b = &d.buffer;
        let (sel_a, sel_b) = b.selection_bounds().unwrap_or_else(|| {
            let i = b.iter_at_mark(&b.get_insert());
            (i, i)
        });
        let found = if forward {
            sel_b.forward_search(&q, self.flags(), None).or_else(|| b.start_iter().forward_search(&q, self.flags(), None))
        } else {
            sel_a.backward_search(&q, self.flags(), None).or_else(|| b.end_iter().backward_search(&q, self.flags(), None))
        };
        match found {
            Some((mut s, e)) => {
                b.select_range(&s, &e);
                d.view.scroll_to_iter(&mut s, 0.1, false, 0.0, 0.0);
                self.find.remove_css_class("error");
            }
            None => self.find.add_css_class("error"),
        }
    }
    fn find_from_start(&self) {
        if let Some(d) = self.current() {
            let s = d.buffer.start_iter();
            d.buffer.place_cursor(&s);
        }
        self.find_next(true);
    }
    /// The selected match replaced, then the next one selected
    fn replace_one(&self) {
        let Some(d) = self.current() else { return };
        let b = &d.buffer;
        if let Some((mut a, mut e)) = b.selection_bounds() {
            let sel = b.text(&a, &e, false);
            let q = self.find.text();
            let same = if self.case.is_active() { sel == q } else { sel.to_lowercase() == q.to_lowercase() };
            if same {
                b.begin_user_action();
                b.delete(&mut a, &mut e);
                b.insert(&mut a, &self.replace.text());
                b.end_user_action();
            }
        }
        self.find_next(true);
    }
    /// Every match replaced, as one change (one Ctrl+Z undoes it)
    fn replace_all(&self) {
        let Some(d) = self.current() else { return };
        let (b, q, with) = (&d.buffer, self.find.text(), self.replace.text());
        if q.is_empty() {
            return;
        }
        let mut n = 0;
        b.begin_user_action();
        let mut from = b.start_iter();
        while let Some((mut s, mut e)) = from.forward_search(&q, self.flags(), None) {
            b.delete(&mut s, &mut e);
            b.insert(&mut s, &with);
            from = s;
            n += 1;
        }
        b.end_user_action();
        self.note.set_text(&format!("{n} replaced"));
    }
}

const CSS: &str = "notebook, notebook > stack { background: transparent; border: none; }\n\
    notebook > header { background: transparent; border: none; box-shadow: none; padding: 0 0 8px 0; }\n\
    notebook > header tabs > tab { background-color: @surfaceContainer; color: @onSurfaceVariant; border: none; box-shadow: none;\n\
        border-radius: 12px; min-height: 36px; padding: 0 4px 0 14px; margin-right: 4px; outline: none; }\n\
    notebook > header tabs > tab:checked { background-color: @secondaryContainer; color: @onSecondaryContainer; }\n\
    button.tab-close { min-height: 28px; min-width: 28px; padding: 0; font-size: 13pt; background: transparent; color: inherit; }\n\
    textview.editor, textview.editor > text { background: transparent; color: @onSurface; font-size: 12pt; }\n\
    togglebutton.icon.flat:checked, button.icon.flat:checked { background-color: @secondaryContainer; color: @onSecondaryContainer; }\n\
    searchentry.error, searchentry.error > text { color: @error; }\n";
