//! What File Explorer does to files, as Windows' does it, through GIO (so a phone, the Recycle Bin or an sftp:// folder
//! work as a local one): copy and move, folders whole (GIO's own copy does one file), with a progress card after half a
//! second and Cancel; a name taken asked about (replace, skip or keep both, for the rest too), a copy into its own
//! folder named "name - Copy"; to the Recycle Bin, else (a drive with none) deleted for good once you say so; back
//! from it; renamed; new folders and files. Each one undoable (Ctrl+Z) and redoable (Ctrl+Y). And the clipboard: files
//! cut or copied as GNOME's apps and Thunar put them there (x-special/gnome-copied-files), so pasting works across them.

use crate::{dialogs, names};
use agros_theme::ui;
use futures_channel::oneshot;
use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    rc::Rc,
};

const PRIO: glib::Priority = glib::Priority::DEFAULT;
const NOFOLLOW: gio::FileQueryInfoFlags = gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS;

/// Something done, kept to undo and redo
pub enum Op {
    Copy { from: Vec<gio::File>, to: gio::File, made: Vec<gio::File> },
    Move { pairs: Vec<(gio::File, gio::File)> },
    Trash { orig: Vec<gio::File> },
    Rename { from: gio::File, to: gio::File },
    New { file: gio::File, dir: bool },
}

/// A job's card: what it's doing, its bar, Cancel; the bytes done of all
struct Job {
    card: gtk::Box,
    what: gtk::Label,
    bar: gtk::ProgressBar,
    cancel: gio::Cancellable,
    done: Cell<u64>,
    total: Cell<u64>,
}

impl Job {
    fn show(&self, at: u64) {
        if self.total.get() > 0 {
            self.bar.set_fraction((at as f64 / self.total.get() as f64).min(1.0));
        }
    }
}

pub struct Ops {
    win: gtk::Window,
    jobs: gtk::Box,
    toast: gtk::Label,
    toast_n: Cell<u32>,
    undo: RefCell<Vec<Op>>,
    redo: RefCell<Vec<Op>>,
}

pub fn name_of(f: &gio::File) -> String {
    f.basename().map(|b| b.to_string_lossy().into_owned()).unwrap_or_else(|| f.parse_name().to_string())
}

fn exists(f: &gio::File) -> bool {
    f.query_exists(gio::Cancellable::NONE)
}

async fn is_dir(f: &gio::File) -> bool {
    f.query_info_future("standard::type", NOFOLLOW, PRIO).await.is_ok_and(|i| i.file_type() == gio::FileType::Directory)
}

/// A folder's children's names
async fn children(dir: &gio::File) -> Result<Vec<String>, glib::Error> {
    let e = dir.enumerate_children_future("standard::name", NOFOLLOW, PRIO).await?;
    let mut out = Vec::new();
    loop {
        let batch = e.next_files_future(256, PRIO).await?;
        if batch.is_empty() {
            return Ok(out);
        }
        out.extend(batch.iter().map(|i| i.name().to_string_lossy().into_owned()));
    }
}

/// A file's bytes, a folder's all (links not followed)
async fn tree_size(f: &gio::File) -> u64 {
    let Ok(i) = f.query_info_future("standard::type,standard::size", NOFOLLOW, PRIO).await else { return 0 };
    if i.file_type() != gio::FileType::Directory {
        return i.size().max(0) as u64;
    }
    let mut sum = 0;
    for c in children(f).await.unwrap_or_default() {
        sum += Box::pin(tree_size(&f.child(c))).await;
    }
    sum
}

/// GIO's callback-style copy and move as futures, their progress to the job
async fn transfer_file(src: &gio::File, dst: &gio::File, flags: gio::FileCopyFlags, job: &Rc<Job>, mv: bool) -> Result<(), glib::Error> {
    let (tx, rx) = oneshot::channel();
    let (j, base) = (job.clone(), job.done.get());
    let progress: Box<dyn FnMut(i64, i64)> = Box::new(move |cur, _| j.show(base + cur.max(0) as u64));
    let done = move |r| {
        let _ = tx.send(r);
    };
    if mv {
        src.move_async(dst, flags, PRIO, Some(&job.cancel), Some(progress), done);
    } else {
        src.copy_async(dst, flags, PRIO, Some(&job.cancel), Some(progress), done);
    }
    rx.await.unwrap_or_else(|_| Err(glib::Error::new(gio::IOErrorEnum::Cancelled, "Cancelled")))
}

/// A file copied, or a folder and all in it (into one already there when `replace`: merged)
async fn copy_tree(src: &gio::File, dst: &gio::File, replace: bool, job: &Rc<Job>) -> Result<(), glib::Error> {
    job.cancel.set_error_if_cancelled()?;
    let i = src.query_info_future("standard::type,standard::size", NOFOLLOW, PRIO).await?;
    if i.file_type() == gio::FileType::Directory {
        match dst.make_directory_future(PRIO).await {
            Err(e) if !(replace && e.matches(gio::IOErrorEnum::Exists)) => return Err(e),
            _ => {}
        }
        for c in children(src).await? {
            Box::pin(copy_tree(&src.child(&c), &dst.child(&c), replace, job)).await?;
        }
        return Ok(());
    }
    let flags = gio::FileCopyFlags::NOFOLLOW_SYMLINKS | if replace { gio::FileCopyFlags::OVERWRITE } else { gio::FileCopyFlags::NONE };
    transfer_file(src, dst, flags, job, false).await?;
    job.done.set(job.done.get() + i.size().max(0) as u64);
    Ok(())
}

/// A file or folder deleted for good, all in it first
async fn delete_tree(f: &gio::File, cancel: &gio::Cancellable) -> Result<(), glib::Error> {
    cancel.set_error_if_cancelled()?;
    if is_dir(f).await {
        for c in children(f).await? {
            Box::pin(delete_tree(&f.child(c), cancel)).await?;
        }
    }
    f.delete_future(PRIO).await
}

/// Moved: renamed in place on the same drive; else copied (with progress) and the original deleted, as a folder too
async fn move_one(src: &gio::File, dst: &gio::File, replace: bool, job: &Rc<Job>) -> Result<(), glib::Error> {
    let flags = gio::FileCopyFlags::NOFOLLOW_SYMLINKS | if replace { gio::FileCopyFlags::OVERWRITE } else { gio::FileCopyFlags::NONE };
    match transfer_file(src, dst, flags, job, true).await {
        Err(e) if e.matches(gio::IOErrorEnum::WouldRecurse) || e.matches(gio::IOErrorEnum::WouldMerge) => {
            copy_tree(src, dst, replace, job).await?;
            delete_tree(src, &job.cancel).await
        }
        r => r,
    }
}

/// Each trashed file's way back: the Recycle Bin's newest item from that place
async fn in_trash(orig: &[gio::File]) -> Vec<(gio::File, gio::File)> {
    let trash = gio::File::for_uri("trash:///");
    let Ok(e) = trash.enumerate_children_future("standard::name,trash::orig-path,trash::deletion-date", NOFOLLOW, PRIO).await else {
        return Vec::new();
    };
    let mut all = Vec::new();
    while let Ok(batch) = e.next_files_future(256, PRIO).await {
        if batch.is_empty() {
            break;
        }
        all.extend(batch);
    }
    orig.iter()
        .filter_map(|o| {
            let p = o.path()?;
            let best = all
                .iter()
                .filter(|i| i.attribute_byte_string("trash::orig-path").is_some_and(|q| std::path::Path::new(q.as_str()) == p))
                .max_by_key(|i| i.attribute_string("trash::deletion-date").map(|d| d.to_string()).unwrap_or_default())?;
            Some((trash.child(best.name()), o.clone()))
        })
        .collect()
}

impl Ops {
    pub fn new(win: &impl IsA<gtk::Window>, jobs: &gtk::Box, toast: &gtk::Label) -> Rc<Ops> {
        Rc::new(Ops {
            win: win.clone().upcast(),
            jobs: jobs.clone(),
            toast: toast.clone(),
            toast_n: Cell::new(0),
            undo: RefCell::new(Vec::new()),
            redo: RefCell::new(Vec::new()),
        })
    }

    pub fn toast(self: &Rc<Self>, text: &str) {
        self.toast.set_text(text);
        self.toast.set_visible(true);
        let n = self.toast_n.get() + 1;
        self.toast_n.set(n);
        glib::timeout_add_local_once(std::time::Duration::from_secs(5), glib::clone!(#[weak(rename_to = o)] self, move || {
            if o.toast_n.get() == n {
                o.toast.set_visible(false);
            }
        }));
    }

    fn record(&self, op: Op) {
        self.undo.borrow_mut().push(op);
        self.redo.borrow_mut().clear();
    }

    /// A card for a job, shown if it's still going after half a second
    fn job(&self, title: &str) -> Rc<Job> {
        let card = ui::vbox(6);
        card.add_css_class("job");
        card.set_visible(false);
        card.append(&ui::label(title, &[]));
        let what = ui::label("", &["sub"]);
        what.set_ellipsize(gtk::pango::EllipsizeMode::Middle);
        card.append(&what);
        let row = ui::hbox(8);
        let bar = gtk::ProgressBar::builder().hexpand(true).valign(gtk::Align::Center).build();
        let cancel = ui::icon_button("close", "Cancel");
        row.append(&bar);
        row.append(&cancel);
        card.append(&row);
        self.jobs.append(&card);
        let job = Rc::new(Job { card, what, bar, cancel: gio::Cancellable::new(), done: Cell::new(0), total: Cell::new(0) });
        let c = job.cancel.clone();
        cancel.connect_clicked(move |_| c.cancel());
        glib::timeout_add_local_once(std::time::Duration::from_millis(500), glib::clone!(#[weak(rename_to = card)] job.card, move || card.set_visible(true)));
        job
    }

    fn end(&self, job: &Rc<Job>) {
        self.jobs.remove(&job.card);
    }

    /// Copied or moved into `dest`: what each became
    async fn run_transfer(self: &Rc<Self>, srcs: &[gio::File], dest: &gio::File, mv: bool) -> Vec<(gio::File, gio::File)> {
        let verb = if mv { "Moving" } else { "Copying" };
        let job = self.job(&format!("{verb} {} to {}", names::items(srcs.len()), name_of(dest)));
        let mut total = 0;
        for s in srcs {
            total += tree_size(s).await;
        }
        job.total.set(total);
        let mut every: Option<dialogs::Choice> = None;
        let mut out = Vec::new();
        for (i, src) in srcs.iter().enumerate() {
            if job.cancel.is_cancelled() {
                break;
            }
            let name = name_of(src);
            if dest.equal(src) || dest.has_prefix(src) {
                self.toast(&format!("“{name}” can't go into a folder inside itself"));
                continue;
            }
            let dir = is_dir(src).await;
            let mut target = dest.child(&name);
            let mut replace = false;
            if target.equal(src) {
                if mv {
                    continue;
                }
                target = dest.child(names::copy_name(&name, dir, |c| exists(&dest.child(c))));
            } else if exists(&target) {
                let choice = match every {
                    Some(c) => c,
                    None => {
                        let (c, all) = dialogs::conflict(&self.win, &name, dir && is_dir(&target).await, srcs.len() - i - 1).await;
                        if all {
                            every = Some(c);
                        }
                        c
                    }
                };
                match choice {
                    dialogs::Choice::Cancel => break,
                    dialogs::Choice::Skip => continue,
                    dialogs::Choice::Both => target = dest.child(names::unique(&name, dir, |c| exists(&dest.child(c)))),
                    dialogs::Choice::Replace => replace = true,
                }
            }
            job.what.set_text(&name);
            let r = if mv { move_one(src, &target, replace, &job).await } else { copy_tree(src, &target, replace, &job).await };
            match r {
                Ok(()) => out.push((src.clone(), target)),
                Err(e) if e.matches(gio::IOErrorEnum::Cancelled) => break,
                Err(e) => self.toast(&format!("Couldn't {} “{name}”: {}", if mv { "move" } else { "copy" }, e.message())),
            }
        }
        self.end(&job);
        out
    }

    /// Copied or moved into `dest`, undoably: what it made
    pub async fn transfer(self: &Rc<Self>, srcs: Vec<gio::File>, dest: gio::File, mv: bool) -> Vec<gio::File> {
        let pairs = self.run_transfer(&srcs, &dest, mv).await;
        let made: Vec<gio::File> = pairs.iter().map(|p| p.1.clone()).collect();
        if !pairs.is_empty() {
            self.record(if mv { Op::Move { pairs } } else { Op::Copy { from: srcs, to: dest, made: made.clone() } });
        }
        made
    }

    /// To the Recycle Bin: what went
    async fn trash_quiet(self: &Rc<Self>, files: &[gio::File]) -> Vec<gio::File> {
        let mut gone = Vec::new();
        let mut cannot = Vec::new();
        for f in files {
            match f.trash_future(PRIO).await {
                Ok(()) => gone.push(f.clone()),
                Err(e) if e.matches(gio::IOErrorEnum::NotSupported) => cannot.push(f.clone()),
                Err(e) => self.toast(&format!("Couldn't delete “{}”: {}", name_of(f), e.message())),
            }
        }
        if !cannot.is_empty() {
            let o = self.clone();
            ui::confirm(
                &self.win,
                "Delete permanently?",
                &format!("{} can't go to the Recycle Bin (its drive has none). Delete for good?", names::items(cannot.len())),
                "Delete",
                true,
                move || {
                    let (o, c) = (o.clone(), cannot.clone());
                    glib::spawn_future_local(async move { o.delete(c).await });
                },
            );
        }
        gone
    }

    pub async fn trash(self: &Rc<Self>, files: Vec<gio::File>) {
        let gone = self.trash_quiet(&files).await;
        if !gone.is_empty() {
            self.record(Op::Trash { orig: gone });
        }
    }

    /// Deleted for good (asked about by the caller)
    pub async fn delete(self: &Rc<Self>, files: Vec<gio::File>) {
        let job = self.job(&format!("Deleting {}", names::items(files.len())));
        job.bar.set_pulse_step(0.2);
        for f in &files {
            job.what.set_text(&name_of(f));
            job.bar.pulse();
            match delete_tree(f, &job.cancel).await {
                Err(e) if e.matches(gio::IOErrorEnum::Cancelled) => break,
                Err(e) => self.toast(&format!("Couldn't delete “{}”: {}", name_of(f), e.message())),
                Ok(()) => {}
            }
        }
        self.end(&job);
    }

    /// Recycle Bin items back where they were: what came back
    pub async fn restore(self: &Rc<Self>, items: Vec<(gio::File, gio::File)>) -> Vec<gio::File> {
        let job = self.job(&format!("Restoring {}", names::items(items.len())));
        let mut back = Vec::new();
        for (t, o) in items {
            if exists(&o) {
                self.toast(&format!("“{}” is already back in {}", name_of(&o), o.parent().map(|p| p.parse_name().to_string()).unwrap_or_default()));
                continue;
            }
            if let Some(p) = o.parent() {
                let _ = p.make_directory_with_parents(gio::Cancellable::NONE);
            }
            match transfer_file(&t, &o, gio::FileCopyFlags::NOFOLLOW_SYMLINKS, &job, true).await {
                Ok(()) => back.push(o),
                Err(e) => self.toast(&format!("Couldn't restore “{}”: {}", name_of(&o), e.message())),
            }
        }
        self.end(&job);
        back
    }

    pub async fn empty_trash(self: &Rc<Self>) {
        let trash = gio::File::for_uri("trash:///");
        let items: Vec<gio::File> = children(&trash).await.unwrap_or_default().into_iter().map(|n| trash.child(n)).collect();
        for f in items {
            if let Err(e) = f.delete_future(PRIO).await {
                self.toast(&format!("Couldn't empty the Recycle Bin: {}", e.message()));
                break;
            }
        }
    }

    pub async fn rename(self: &Rc<Self>, f: &gio::File, name: &str) -> Option<gio::File> {
        match f.set_display_name_future(name, PRIO).await {
            Ok(n) => {
                self.record(Op::Rename { from: f.clone(), to: n.clone() });
                Some(n)
            }
            Err(e) => {
                self.toast(&format!("Couldn't rename “{}”: {}", name_of(f), e.message()));
                None
            }
        }
    }

    /// A new folder or empty file in `dir`, named `name` or "name (2)"...
    pub async fn create(self: &Rc<Self>, dir: &gio::File, name: &str, folder: bool) -> Option<gio::File> {
        let f = dir.child(names::unique(name, folder, |c| exists(&dir.child(c))));
        let r = if folder { f.make_directory_future(PRIO).await } else { f.create_future(gio::FileCreateFlags::NONE, PRIO).await.map(|_| ()) };
        match r {
            Ok(()) => {
                self.record(Op::New { file: f.clone(), dir: folder });
                Some(f)
            }
            Err(e) => {
                self.toast(&format!("Couldn't make it here: {}", e.message()));
                None
            }
        }
    }

    pub async fn undo(self: &Rc<Self>) -> Vec<gio::File> {
        let Some(op) = self.undo.borrow_mut().pop() else {
            self.toast("Nothing to undo");
            return Vec::new();
        };
        let job = self.job("Undoing");
        let files = match &op {
            Op::Copy { made, .. } => {
                self.trash_quiet(made).await;
                Vec::new()
            }
            Op::Move { pairs } => {
                let mut back = Vec::new();
                for (a, b) in pairs {
                    match move_one(b, a, false, &job).await {
                        Ok(()) => back.push(a.clone()),
                        Err(e) => self.toast(&format!("Couldn't move “{}” back: {}", name_of(b), e.message())),
                    }
                }
                back
            }
            Op::Trash { orig } => self.restore(in_trash(orig).await).await,
            Op::Rename { from, to } => self.rename_quiet(to, &name_of(from)).await,
            Op::New { file, .. } => {
                self.trash_quiet(std::slice::from_ref(file)).await;
                Vec::new()
            }
        };
        self.end(&job);
        self.redo.borrow_mut().push(op);
        files
    }

    pub async fn redo(self: &Rc<Self>) -> Vec<gio::File> {
        let Some(op) = self.redo.borrow_mut().pop() else {
            self.toast("Nothing to redo");
            return Vec::new();
        };
        let job = self.job("Redoing");
        let (op, files) = match op {
            Op::Copy { from, to, .. } => {
                let made: Vec<gio::File> = self.run_transfer(&from, &to, false).await.into_iter().map(|p| p.1).collect();
                (Op::Copy { from, to, made: made.clone() }, made)
            }
            Op::Move { pairs } => {
                for (a, b) in &pairs {
                    if let Err(e) = move_one(a, b, false, &job).await {
                        self.toast(&format!("Couldn't move “{}”: {}", name_of(a), e.message()));
                    }
                }
                let files = pairs.iter().map(|p| p.1.clone()).collect();
                (Op::Move { pairs }, files)
            }
            Op::Trash { orig } => {
                self.trash_quiet(&orig).await;
                (Op::Trash { orig }, Vec::new())
            }
            Op::Rename { from, to } => {
                let files = self.rename_quiet(&from, &name_of(&to)).await;
                (Op::Rename { from, to }, files)
            }
            Op::New { file, dir } => {
                let r = if dir { file.make_directory_future(PRIO).await } else { file.create_future(gio::FileCreateFlags::NONE, PRIO).await.map(|_| ()) };
                if let Err(e) = r {
                    self.toast(e.message());
                }
                let files = vec![file.clone()];
                (Op::New { file, dir }, files)
            }
        };
        self.end(&job);
        self.undo.borrow_mut().push(op);
        files
    }

    async fn rename_quiet(self: &Rc<Self>, f: &gio::File, name: &str) -> Vec<gio::File> {
        match f.set_display_name_future(name, PRIO).await {
            Ok(n) => vec![n],
            Err(e) => {
                self.toast(&format!("Couldn't rename “{}”: {}", name_of(f), e.message()));
                Vec::new()
            }
        }
    }
}

/// Files on the clipboard, cut or copied, for this app, Thunar, GNOME's apps and anything taking files or text
pub fn set_clipboard(w: &impl IsA<gtk::Widget>, files: &[gio::File], cut: bool) {
    let uris: Vec<String> = files.iter().map(|f| f.uri().to_string()).collect();
    let gnome = glib::Bytes::from_owned(names::copied_files(cut, &uris).into_bytes());
    let text = glib::Bytes::from_owned(files.iter().map(|f| f.parse_name().to_string()).collect::<Vec<_>>().join("\n").into_bytes());
    let p = gdk::ContentProvider::new_union(&[
        gdk::ContentProvider::for_bytes("x-special/gnome-copied-files", &gnome),
        gdk::ContentProvider::for_value(&gdk::FileList::from_array(files).to_value()),
        gdk::ContentProvider::for_bytes("text/plain;charset=utf-8", &text),
    ]);
    let _ = w.clipboard().set_content(Some(&p));
}

async fn read_all(s: &gio::InputStream) -> String {
    let mut out = Vec::new();
    while let Ok(b) = s.read_bytes_future(65536, PRIO).await {
        if b.is_empty() {
            break;
        }
        out.extend_from_slice(&b);
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// The clipboard's files: cut (to move) or copied
pub async fn read_clipboard(w: &impl IsA<gtk::Widget>) -> Option<(bool, Vec<gio::File>)> {
    let cb = w.clipboard();
    let formats = cb.formats();
    if formats.contain_mime_type("x-special/gnome-copied-files")
        && let Ok((s, _)) = cb.read_future(&["x-special/gnome-copied-files"], PRIO).await
        && let Some((cut, uris)) = names::parse_copied(&read_all(&s).await)
    {
        return Some((cut, uris.iter().map(|u| gio::File::for_uri(u)).collect()));
    }
    if formats.contain_mime_type("text/uri-list")
        && let Ok((s, _)) = cb.read_future(&["text/uri-list"], PRIO).await
    {
        let uris = names::parse_uri_list(&read_all(&s).await);
        return (!uris.is_empty()).then(|| (false, uris.iter().map(|u| gio::File::for_uri(u)).collect()));
    }
    None
}
