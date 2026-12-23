//! Thumbnails, as Thunar's (the same cache, ~/.cache/thumbnails, so each file's made once for both): one already made
//! loaded off the main loop's way; else asked of tumbler (the freedesktop thumbnailer, over D-Bus: photos, videos
//! through ffmpegthumbnailer, PDFs through poppler) in batches, and shown when it says it's ready. A picture remembers
//! which file it's for (its widget name), so a recycled one isn't given another's.

use gtk::{gdk, gio, glib, prelude::*};
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
    path::PathBuf,
};

const NAME: &str = "org.freedesktop.thumbnails.Thumbnailer1";
const PATH: &str = "/org/freedesktop/thumbnails/Thumbnailer1";

thread_local! {
    static WAITING: RefCell<HashMap<String, Vec<glib::WeakRef<gtk::Picture>>>> = RefCell::default();
    static QUEUE: RefCell<Vec<(String, String)>> = const { RefCell::new(Vec::new()) };
    static SUBSCRIBED: Cell<bool> = const { Cell::new(false) };
}

pub fn thumbnailable(mime: &str) -> bool {
    mime.starts_with("image/") || mime.starts_with("video/") || mime == "application/pdf"
}

/// Where tumbler puts a file's large (256 px) thumbnail: the freedesktop spec's MD5 of its URI
fn cached(uri: &str) -> PathBuf {
    let md5 = glib::compute_checksum_for_string(glib::ChecksumType::Md5, uri).unwrap_or_default();
    glib::user_cache_dir().join(format!("thumbnails/large/{md5}.png"))
}

fn load(path: PathBuf, pic: &gtk::Picture, uri: &str) {
    let (pic, uri) = (pic.downgrade(), uri.to_string());
    glib::spawn_future_local(async move {
        let Ok((bytes, _)) = gio::File::for_path(path).load_bytes_future().await else { return };
        let Ok(t) = gdk::Texture::from_bytes(&bytes) else { return };
        if let Some(p) = pic.upgrade()
            && p.widget_name() == uri
        {
            p.set_paintable(Some(&t));
        }
    });
}

/// `pic` shows the file's thumbnail once there is one (what it shows till then is the caller's)
pub fn show(pic: &gtk::Picture, info: &gio::FileInfo, uri: &str) {
    pic.set_widget_name(uri);
    let mime = info.content_type().map(|c| c.to_string()).unwrap_or_default();
    if let Some(p) = info.attribute_byte_string("thumbnail::path")
        && (!info.has_attribute("thumbnail::is-valid") || info.boolean("thumbnail::is-valid"))
    {
        load(PathBuf::from(p.as_str()), pic, uri);
        return;
    }
    if !thumbnailable(&mime) || info.boolean("thumbnail::failed") || !uri.starts_with("file://") {
        return;
    }
    WAITING.with_borrow_mut(|w| w.entry(uri.to_string()).or_default().push(pic.downgrade()));
    let first = QUEUE.with_borrow_mut(|q| {
        q.push((uri.to_string(), mime));
        q.len() == 1
    });
    if first {
        // (a batch: the files a view's first draw binds, asked for at once)
        glib::timeout_add_local_once(std::time::Duration::from_millis(150), flush);
    }
}

fn ready(uris: Vec<String>) {
    for uri in uris {
        let pics = WAITING.with_borrow_mut(|w| w.remove(&uri)).unwrap_or_default();
        for p in pics.iter().filter_map(|p| p.upgrade()) {
            if p.widget_name() == uri {
                load(cached(&uri), &p, &uri);
            }
        }
    }
}

fn flush() {
    let batch = QUEUE.with_borrow_mut(std::mem::take);
    if batch.is_empty() {
        return;
    }
    glib::spawn_future_local(async move {
        let Ok(bus) = gio::bus_get_future(gio::BusType::Session).await else { return };
        if !SUBSCRIBED.replace(true) {
            #[allow(deprecated)]
            bus.signal_subscribe(None, Some(NAME), Some("Ready"), Some(PATH), None, gio::DBusSignalFlags::NONE, |_, _, _, _, _, params| {
                if let Some((_, uris)) = params.get::<(u32, Vec<String>)>() {
                    ready(uris);
                }
            });
        }
        let (uris, mimes): (Vec<String>, Vec<String>) = batch.into_iter().unzip();
        let args = (uris, mimes, "large", "default", 0u32).to_variant();
        let _ = bus.call_future(Some(NAME), PATH, NAME, "Queue", Some(&args), None, gio::DBusCallFlags::NONE, 30_000).await;
    });
}
