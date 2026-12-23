//! A picture's pixels: loaded (turned as its camera says), and the editor's changes made to them: turned and flipped,
//! cropped, its light and colour adjusted, resized, saved. Pure but for gdk-pixbuf, so tested without a window.

use gtk::{gdk, gdk_pixbuf::{Colorspace, InterpType, Pixbuf, PixbufRotation}, glib, prelude::*};
use std::path::Path;

/// A picture's pixels as they cross threads (a Pixbuf can't): RGB(A), 8 bits each
#[derive(Clone)]
pub struct Raw {
    pub bytes: glib::Bytes,
    pub w: i32,
    pub h: i32,
    pub stride: i32,
    pub alpha: bool,
}

impl Raw {
    pub fn of(pb: &Pixbuf) -> Raw {
        Raw { bytes: pb.read_pixel_bytes(), w: pb.width(), h: pb.height(), stride: pb.rowstride(), alpha: pb.has_alpha() }
    }
    pub fn pixbuf(&self) -> Pixbuf {
        Pixbuf::from_bytes(&self.bytes, Colorspace::Rgb, self.alpha, 8, self.w, self.h, self.stride)
    }
    pub fn texture(&self) -> gdk::Texture {
        let f = if self.alpha { gdk::MemoryFormat::R8g8b8a8 } else { gdk::MemoryFormat::R8g8b8 };
        gdk::MemoryTexture::new(self.w, self.h, f, &self.bytes, self.stride as usize).upcast()
    }
}

/// A picture from its file, turned as its camera said it was held (EXIF's orientation)
pub fn load(path: &Path) -> Result<Pixbuf, String> {
    let pb = Pixbuf::from_file(path).map_err(|e| e.message().to_string())?;
    Ok(pb.apply_embedded_orientation().unwrap_or(pb))
}

/// The sliders, each -100 to 100 (0: unchanged)
#[derive(Clone, Copy, Default, PartialEq, Debug)]
pub struct Adjust {
    pub exposure: f64,
    pub brightness: f64,
    pub contrast: f64,
    pub saturation: f64,
    pub warmth: f64,
}

/// Every change the editor makes, in the order they're made to the pixels: turned (clockwise quarter turns), flipped,
/// cropped (its corners as fractions of the turned picture), adjusted, resized (None: the crop's own size)
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Edits {
    pub turns: u8,
    pub flip_h: bool,
    pub flip_v: bool,
    pub crop: [f64; 4],
    pub adjust: Adjust,
    pub size: Option<(i32, i32)>,
}

impl Default for Edits {
    fn default() -> Self {
        Edits { turns: 0, flip_h: false, flip_v: false, crop: [0.0, 0.0, 1.0, 1.0], adjust: Adjust::default(), size: None }
    }
}

impl Edits {
    pub fn is_none(&self) -> bool {
        *self == Edits::default()
    }

    /// A quarter turn of what's shown; the crop turns with it. (A flip then a turn is the turn then the other flip: the
    /// flips kept as made after the turns)
    pub fn rotate(&mut self, clockwise: bool) {
        let [x0, y0, x1, y1] = self.crop;
        if clockwise {
            self.turns = (self.turns + 1) % 4;
            self.crop = [1.0 - y1, x0, 1.0 - y0, x1];
        } else {
            self.turns = (self.turns + 3) % 4;
            self.crop = [y0, 1.0 - x1, y1, 1.0 - x0];
        }
        std::mem::swap(&mut self.flip_h, &mut self.flip_v);
        self.size = None;
    }

    /// A mirror of what's shown, left to right (`horizontal`) or top to bottom; the crop mirrored with it
    pub fn flip(&mut self, horizontal: bool) {
        let [x0, y0, x1, y1] = self.crop;
        if horizontal {
            self.flip_h = !self.flip_h;
            self.crop = [1.0 - x1, y0, 1.0 - x0, y1];
        } else {
            self.flip_v = !self.flip_v;
            self.crop = [x0, 1.0 - y1, x1, 1.0 - y0];
        }
    }

    /// The crop in pixels of a turned picture `w`×`h`: x, y, width, height (at least one pixel, inside it)
    pub fn crop_px(&self, w: i32, h: i32) -> (i32, i32, i32, i32) {
        let [x0, y0, x1, y1] = self.crop;
        let x = ((x0 * w as f64).round() as i32).clamp(0, w - 1);
        let y = ((y0 * h as f64).round() as i32).clamp(0, h - 1);
        let cw = ((x1 * w as f64).round() as i32 - x).clamp(1, w - x);
        let ch = ((y1 * h as f64).round() as i32 - y).clamp(1, h - y);
        (x, y, cw, ch)
    }
}

/// Turned and flipped as `e` says
pub fn oriented(pb: &Pixbuf, e: &Edits) -> Pixbuf {
    let mut p = pb.clone();
    let turn = match e.turns {
        1 => Some(PixbufRotation::Clockwise),
        2 => Some(PixbufRotation::Upsidedown),
        3 => Some(PixbufRotation::Counterclockwise),
        _ => None,
    };
    if let Some(t) = turn {
        p = p.rotate_simple(t).unwrap_or(p);
    }
    if e.flip_h {
        p = p.flip(true).unwrap_or(p);
    }
    if e.flip_v {
        p = p.flip(false).unwrap_or(p);
    }
    p
}

/// Every change made: what's saved
pub fn render(pb: &Pixbuf, e: &Edits) -> Pixbuf {
    let o = oriented(pb, e);
    let (x, y, w, h) = e.crop_px(o.width(), o.height());
    let c = if (x, y, w, h) == (0, 0, o.width(), o.height()) { o } else { o.new_subpixbuf(x, y, w, h) };
    let a = adjusted(&c, &e.adjust);
    match e.size {
        Some((w, h)) if (w, h) != (a.width(), a.height()) && w > 0 && h > 0 => a.scale_simple(w, h, InterpType::Hyper).unwrap_or(a),
        _ => a,
    }
}

/// The sliders' changes made to a copy (the same picture back if there are none)
pub fn adjusted(pb: &Pixbuf, a: &Adjust) -> Pixbuf {
    if *a == Adjust::default() {
        return pb.clone();
    }
    let mut data = pb.read_pixel_bytes().to_vec();
    let ch = pb.n_channels() as usize;
    adjust_bytes(&mut data, pb.width() as usize, pb.height() as usize, pb.rowstride() as usize, ch, a);
    Pixbuf::from_bytes(&glib::Bytes::from_owned(data), Colorspace::Rgb, pb.has_alpha(), 8, pb.width(), pb.height(), pb.rowstride())
}

/// Exposure (up to two stops either way), brightness, contrast (a curve through mid-grey), then saturation (from
/// each pixel's luma) and warmth (red up, blue down, or the other way); alpha untouched
pub fn adjust_bytes(data: &mut [u8], w: usize, h: usize, stride: usize, ch: usize, a: &Adjust) {
    let gain = 2f64.powf(a.exposure / 50.0);
    let k = if a.contrast >= 0.0 { 1.0 + a.contrast / 50.0 } else { 1.0 + a.contrast / 100.0 };
    let lut: Vec<f64> = (0..256)
        .map(|i| {
            let v = i as f64 / 255.0 * gain + a.brightness / 400.0;
            ((v - 0.5) * k + 0.5).clamp(0.0, 1.0) * 255.0
        })
        .collect();
    let sat = 1.0 + a.saturation / 100.0;
    let warm = a.warmth / 1000.0;
    for row in 0..h {
        let line = &mut data[row * stride..];
        for px in line[..w * ch].chunks_exact_mut(ch) {
            let (r, g, b) = (lut[px[0] as usize], lut[px[1] as usize], lut[px[2] as usize]);
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            let (r, g, b) = (l + (r - l) * sat, l + (g - l) * sat, l + (b - l) * sat);
            px[0] = (r * (1.0 + warm)).round().clamp(0.0, 255.0) as u8;
            px[1] = g.round().clamp(0.0, 255.0) as u8;
            px[2] = (b * (1.0 - warm)).round().clamp(0.0, 255.0) as u8;
        }
    }
}

/// gdk-pixbuf's name for saving a file of this extension, with its options (None: it can't write those)
pub fn writer(path: &Path) -> Option<(&'static str, Vec<(&'static str, &'static str)>)> {
    let ext = path.extension()?.to_str()?.to_ascii_lowercase();
    let (name, opts): (&str, Vec<(&str, &str)>) = match ext.as_str() {
        "jpg" | "jpeg" | "jpe" | "jfif" => ("jpeg", vec![("quality", "92")]),
        "png" => ("png", vec![]),
        "tif" | "tiff" => ("tiff", vec![]),
        "bmp" => ("bmp", vec![]),
        "ico" => ("ico", vec![]),
        "webp" => ("webp", vec![("quality", "92")]),
        _ => return None,
    };
    Pixbuf::formats().iter().any(|f| f.name().as_deref() == Some(name) && f.is_writable()).then_some((name, opts))
}

/// Edits made to the picture at `from`, saved as `to` (in a file beside it first, then moved over it: a failure leaves
/// whatever was there whole)
pub fn save(from: &Path, e: &Edits, to: &Path) -> Result<(), String> {
    let (kind, opts) = writer(to).ok_or("This kind of picture can't be saved: save a copy as PNG or JPEG")?;
    let out = render(&load(from)?, e);
    // (JPEG has no transparency: the picture over white, not black)
    let out = if kind == "jpeg" && out.has_alpha() {
        out.composite_color_simple(out.width(), out.height(), InterpType::Nearest, 255, 8, 0xffffff, 0xffffff).unwrap_or(out)
    } else {
        out
    };
    let name = to.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let tmp = to.with_file_name(format!(".{name}.agros-photos"));
    let r = out.savev(&tmp, kind, &opts).map_err(|e| e.message().to_string()).and_then(|_| std::fs::rename(&tmp, to).map_err(|e| e.to_string()));
    if r.is_err() {
        let _ = std::fs::remove_file(&tmp);
    }
    r
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A 4×2 picture: its left half red, right half blue
    fn picture() -> Pixbuf {
        let pb = Pixbuf::new(Colorspace::Rgb, false, 8, 4, 2).unwrap();
        pb.fill(0x0000ffff);
        pb.new_subpixbuf(0, 0, 2, 2).fill(0xff0000ff);
        pb
    }
    fn at(pb: &Pixbuf, x: usize, y: usize) -> [u8; 3] {
        let b = pb.read_pixel_bytes();
        let i = y * pb.rowstride() as usize + x * pb.n_channels() as usize;
        [b[i], b[i + 1], b[i + 2]]
    }

    #[test]
    fn turns_and_flips_land_where_they_were_shown() {
        let pb = picture();
        let mut e = Edits::default();
        e.rotate(true);
        let o = oriented(&pb, &e);
        assert_eq!((o.width(), o.height()), (2, 4));
        // (a clockwise turn: the left half on top)
        assert_eq!(at(&o, 0, 0), [255, 0, 0]);
        assert_eq!(at(&o, 0, 3), [0, 0, 255]);
        // (flipped top to bottom as shown, then turned back: red on the right, as a left-right mirror of the start)
        e.flip(false);
        e.rotate(false);
        let o = oriented(&pb, &e);
        assert_eq!((o.width(), o.height()), (4, 2));
        assert_eq!(at(&o, 0, 0), [0, 0, 255]);
        assert_eq!(at(&o, 3, 0), [255, 0, 0]);
    }

    #[test]
    fn the_crop_turns_with_the_picture() {
        let mut e = Edits { crop: [0.0, 0.0, 0.5, 1.0], ..Edits::default() };
        e.rotate(true);
        assert_eq!(e.crop, [0.0, 0.0, 1.0, 0.5]);
        let out = render(&picture(), &e);
        assert_eq!((out.width(), out.height()), (2, 2));
        assert_eq!(at(&out, 1, 1), [255, 0, 0]);
        for _ in 0..3 {
            e.rotate(true);
        }
        assert_eq!(e.crop, [0.0, 0.0, 0.5, 1.0]);
        e.flip(true);
        assert_eq!(e.crop, [0.5, 0.0, 1.0, 1.0]);
    }

    #[test]
    fn sliders_brighten_grey_out_and_leave_alone_at_zero() {
        let mut px = vec![200u8, 100, 50, 255];
        adjust_bytes(&mut px, 1, 1, 4, 4, &Adjust::default());
        assert_eq!(px, [200, 100, 50, 255]);
        adjust_bytes(&mut px, 1, 1, 4, 4, &Adjust { saturation: -100.0, ..Adjust::default() });
        assert!(px[0] == px[1] && px[1] == px[2] && px[3] == 255, "{px:?}");
        let mut px = vec![100u8, 100, 100];
        adjust_bytes(&mut px, 1, 1, 3, 3, &Adjust { exposure: 50.0, ..Adjust::default() });
        assert_eq!(px, [200, 200, 200]);
        let mut px = vec![100u8, 100, 100];
        adjust_bytes(&mut px, 1, 1, 3, 3, &Adjust { warmth: 100.0, ..Adjust::default() });
        assert!(px[0] > 100 && px[2] < 100);
    }

    #[test]
    fn an_edit_saved_over_the_file_and_resized() {
        let d = std::env::temp_dir().join(format!("agros-photos-test-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        let f = d.join("a.png");
        picture().savev(&f, "png", &[]).unwrap();
        let e = Edits { size: Some((8, 2)), crop: [0.0, 0.0, 1.0, 0.5], ..Edits::default() };
        save(&f, &e, &f).unwrap();
        let back = load(&f).unwrap();
        assert_eq!((back.width(), back.height()), (8, 2));
        let j = d.join("b.jpg");
        save(&f, &Edits::default(), &j).unwrap();
        assert!(load(&j).is_ok());
        assert!(save(&f, &Edits::default(), &d.join("c.gif")).is_err());
        assert_eq!(std::fs::read_dir(&d).unwrap().count(), 2, "no temporary file left");
        std::fs::remove_dir_all(&d).unwrap();
    }
}
