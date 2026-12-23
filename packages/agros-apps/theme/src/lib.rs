//! Caelestia's colours (~/.local/state/caelestia/scheme.json) and fonts (~/.config/caelestia/shell.json) as GTK 4 CSS
//! for AgrOS's apps, with the Settings app's AMOLED black (~/.config/dots/settings.json's look.amoled), followed live as
//! the shell's own windows follow them: call `install()` once GTK has started.
//!
//! Sizes are Caelestia's (Material 3) tokens: rounding, spacing and padding in steps of 4, 8, 12, 16, 20, 28, 32, 48.
//! Classes an app can use: `button.filled` (primary), `button.tonal` (secondary container), `button.flat`, `.card`,
//! `.dim` (secondary text), `.headline`, `.title`, `.mono`, `.icon` (a Material Symbols Rounded name as the label).

pub mod ui;

use gtk::{gdk, gio, glib, prelude::*};
use std::{cell::RefCell, collections::BTreeMap, path::PathBuf};

/// Caelestia's dark scheme, as the shell's other apps fall back to it (.config/quickshell/common/Scheme.qml): until
/// scheme.json exists (a new account's first login) or where it lacks a name
const FALLBACK: &[(&str, &str)] = &[
    ("background", "0d0e12"),
    ("error", "ffb4ab"),
    ("onError", "690005"),
    ("errorContainer", "8c1d18"),
    ("onErrorContainer", "f9dedc"),
    ("inverseSurface", "e5e4f0"),
    ("inverseOnSurface", "2b2c33"),
    ("onPrimary", "373e61"),
    ("onPrimaryContainer", "dee1ff"),
    ("onSecondaryContainer", "dfe1fa"),
    ("onSurface", "e5e4f0"),
    ("onSurfaceVariant", "aaaab5"),
    ("outline", "8f909a"),
    ("outlineVariant", "464750"),
    ("primary", "bdc4ee"),
    ("primaryContainer", "495074"),
    ("secondaryContainer", "3c4058"),
    ("surface", "0d0e12"),
    ("surfaceContainerLow", "131419"),
    ("surfaceContainer", "181920"),
    ("surfaceContainerHigh", "1e1f26"),
    ("surfaceContainerHighest", "24252e"),
    ("tertiary", "e2bbdb"),
];
/// AgrOS's font where shell.json names none (as Scheme.qml's defaultFont)
const DEFAULT_FONT: &str = "JetBrainsMono Nerd Font";

/// What the CSS is made from: every colour by its Material name (hex, no #), the three fonts, light or dark
#[derive(Clone, Debug, PartialEq)]
pub struct Look {
    pub colours: BTreeMap<String, String>,
    pub body: String,
    pub title: String,
    pub mono: String,
    pub light: bool,
    /// The Settings app's AMOLED black (on unless its settings say off): in dark mode, as the shell's
    pub amoled: bool,
}

/// AMOLED black, as the shell's (caelestia-overlay's amoled, Colours.qml) and amoled-apps': these black...
const BLACK: &[&str] = &["background", "surface", "surfaceDim", "surfaceContainerLowest", "surfaceContainerLow"];
/// ...and the surfaces on them darkened to match (Qt.darker(c, 1.7): the HSV value over 1.7)
const DARKER: &[&str] = &["surfaceContainer", "surfaceContainerHigh", "surfaceContainerHighest", "surfaceVariant", "surfaceBright"];

/// Qt.darker's: the colour's HSV value divided by `factor`, its hue and saturation kept (hex, no #)
fn darker(hex: &str, factor: f64) -> String {
    let c: Vec<f64> = (0..3).map(|i| u8::from_str_radix(&hex[i * 2..i * 2 + 2], 16).unwrap_or(0) as f64).collect();
    let max = c.iter().cloned().fold(0.0, f64::max);
    if max == 0.0 {
        return "000000".into();
    }
    // (the value scaled, hue and saturation kept: every channel scaled alike)
    let k = (max / factor) / max;
    c.iter().map(|x| format!("{:02x}", (x * k).round() as u8)).collect()
}

impl Default for Look {
    fn default() -> Self {
        Look {
            colours: FALLBACK.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect(),
            body: DEFAULT_FONT.into(),
            title: DEFAULT_FONT.into(),
            mono: DEFAULT_FONT.into(),
            light: false,
            amoled: true,
        }
    }
}

impl Look {
    /// scheme.json's colours over this look's (the fallback's names it lacks kept). None: not JSON (half-written while
    /// Caelestia saves it), the last good look stays. A name or value that isn't one is left out: it goes into CSS
    pub fn with_scheme(&self, json: &str) -> Option<Look> {
        let v: serde_json::Value = serde_json::from_str(json).ok()?;
        let mut look = self.clone();
        if let Some(c) = v.get("colours").and_then(|c| c.as_object()) {
            for (k, x) in c {
                if let Some(x) = x.as_str().filter(|x| x.len() == 6 && x.bytes().all(|b| b.is_ascii_hexdigit()))
                    && !k.is_empty()
                    && k.bytes().all(|b| b.is_ascii_alphanumeric())
                {
                    look.colours.insert(k.clone(), x.to_ascii_lowercase());
                }
            }
        }
        look.light = v.get("mode").and_then(|m| m.as_str()) == Some("light");
        Some(look)
    }

    /// shell.json's fonts (appearance.font.{body,title,mono}.family): each the default where it names none
    pub fn with_fonts(&self, json: &str) -> Option<Look> {
        let v: serde_json::Value = serde_json::from_str(json).ok()?;
        let family = |role: &str| {
            v.pointer(&format!("/appearance/font/{role}/family"))
                .and_then(|f| f.as_str())
                // (a quote or backslash would end the CSS string early: never in a font's name)
                .map(|f| f.chars().filter(|c| !matches!(c, '"' | '\\' | '\n' | '\r')).collect::<String>())
                .filter(|f| !f.trim().is_empty())
                .unwrap_or_else(|| DEFAULT_FONT.into())
        };
        Some(Look { body: family("body"), title: family("title"), mono: family("mono"), ..self.clone() })
    }

    /// The Settings app's settings (look.amoled: off only where it says false); None: not JSON, the last look stays
    pub fn with_settings(&self, json: &str) -> Option<Look> {
        let v: serde_json::Value = serde_json::from_str(json).ok()?;
        Some(Look { amoled: v.get("look.amoled").and_then(|a| a.as_bool()) != Some(false), ..self.clone() })
    }

    /// The colours as shown: AMOLED's black and darker surfaces in dark mode with it on, else the scheme's
    pub fn shown_colours(&self) -> BTreeMap<String, String> {
        let mut c = self.colours.clone();
        if self.amoled && !self.light {
            for (k, v) in c.iter_mut() {
                if BLACK.contains(&k.as_str()) {
                    *v = "000000".into();
                } else if DARKER.contains(&k.as_str()) {
                    *v = darker(v, 1.7);
                }
            }
        }
        c
    }

    /// The whole stylesheet: Caelestia's colours as @name, then every widget the apps use in its style. The fonts are set
    /// on windows and inherited (on every node, `*` would beat a class's own, as .icon's)
    pub fn css(&self) -> String {
        let mut css: String =
            self.shown_colours().iter().map(|(k, v)| format!("@define-color {k} #{v};\n")).collect();
        css += &format!(
            "window, popover, tooltip {{ font-family: \"{body}\"; }}\n\
             .title, .headline {{ font-family: \"{title}\"; }}\n\
             .mono {{ font-family: \"{mono}\"; }}\n",
            body = self.body,
            title = self.title,
            mono = self.mono
        );
        css + STYLE
    }
}

/// The widgets, in Caelestia's look: rounded-full buttons whose corners tighten while pressed, filled containers
/// instead of borders, the state layers Material uses (8% on hover, 12% pressed)
// (the sizes are Caelestia's tokens, as its Settings app (Nexus) uses them: text in points as its fonts, rounding,
// padding and spacing in its steps; its rows grouped as ConnectedRect: 4 px apart, 28 px round at a group's ends)
const STYLE: &str = r#"
/* Nexus: the window a surfaceContainerLow frame round the page, which is surface, 16 px round */
window, window.background { background-color: @surfaceContainerLow; color: @onSurface; font-size: 12pt; }
/* hyprbars draws the frame and buttons: no GTK shadow or rounding round it */
window.csd, window.solid-csd { box-shadow: none; border-radius: 0; margin: 0; }
/* the empty title bar the apps set (hyprbars has the title) would still take a 46 px band */
window > .titlebar { min-height: 0; padding: 0; margin: 0; }
.page { background-color: @surface; border-radius: 16px; margin: 12px; }
label.dim { color: @onSurfaceVariant; }
.sub { color: @outline; font-size: 11pt; }
.headline { font-size: 32pt; font-weight: 500; }
.title { font-size: 22pt; font-weight: 500; }
.section { color: @onSurfaceVariant; font-size: 12pt; font-weight: 500; margin: 0 8px 4px 8px; }
.icon { font-family: "Material Symbols Rounded"; font-size: 18pt; font-weight: normal; font-variation-settings: "FILL" 1; }
.row > .icon { color: @onSurfaceVariant; }

/* A group of rows (ConnectedRect): each surfaceContainer, its corners 4 px, the group's outer ones 28 px */
.card, .group > *, list.group > row { background-color: @surfaceContainer; border-radius: 28px; }
.group.vertical > *, list.group > row { border-radius: 4px; }
.group.vertical > :first-child, list.group > row:first-child { border-top-left-radius: 28px; border-top-right-radius: 28px; }
.group.vertical > :last-child, list.group > row:last-child { border-bottom-left-radius: 28px; border-bottom-right-radius: 28px; }
.group.horizontal > * { border-radius: 4px; }
.group.horizontal > :first-child { border-top-left-radius: 28px; border-bottom-left-radius: 28px; }
.group.horizontal > :last-child { border-top-right-radius: 28px; border-bottom-right-radius: 28px; }
list.group > row { margin-bottom: 4px; }
list.group > row:last-child { margin-bottom: 0; }
.row, list.group > row { padding: 12px 20px; }

/* Buttons: Caelestia's (IconButton's tonal: surfaceContainerHigh, round; a state layer on hover and press) */
button {
    background: @surfaceContainerHigh; color: @onSurfaceVariant; border: none; box-shadow: none; outline: none;
    border-radius: 9999px; min-height: 40px; min-width: 40px; padding: 0 16px; font-weight: 500;
    transition: background-color 150ms ease, border-radius 250ms cubic-bezier(0.2, 0, 0, 1);
}
button.icon { padding: 0 8px; }
button:hover { background-image: image(alpha(@onSurface, 0.08)); }
button:active { background-image: image(alpha(@onSurface, 0.12)); border-radius: 12px; }
button:focus-visible { box-shadow: inset 0 0 0 2px @primary; }
button:disabled { opacity: 0.38; }
button.filled { background-color: @primary; color: @onPrimary; }
button.filled:hover { background-image: image(alpha(@onPrimary, 0.08)); }
button.filled:active { background-image: image(alpha(@onPrimary, 0.12)); }
button.tonal { background-color: @secondaryContainer; color: @onSecondaryContainer; }
button.flat { background-color: transparent; color: @onSurface; }
menubutton.flat > button { background-color: transparent; color: @onSurface; }
button.danger { background-color: @errorContainer; color: @onErrorContainer; }

/* A few choices side by side (Calculator's modes, Clocks' pages): a group of buttons, the chosen one tonal */
.modes > button { min-height: 40px; padding: 0 8px; background-color: @surfaceContainer; color: @onSurfaceVariant; }
.modes > button:checked { background-color: @secondaryContainer; color: @onSecondaryContainer; }

/* Switches: Caelestia's StyledSwitch (30 px tall, 1.7 times as wide; on: the track primary, its knob onPrimary) */
switch {
    min-width: 51px; min-height: 30px; padding: 2px; border-radius: 9999px; border: none; box-shadow: none; outline: none;
    background-color: @surfaceContainerHighest;
}
switch:checked { background-color: @primary; }
switch slider { min-width: 26px; min-height: 26px; margin: 0; border-radius: 9999px; border: none; box-shadow: none; background-color: @outline; }
switch:checked slider { background-color: @onPrimary; }
switch image { color: transparent; }
switch:disabled { opacity: 0.38; }

/* Text fields: Caelestia's filled StyledTextField (8 px round on top, a line under it, primary while typing) */
entry, text { background-color: transparent; color: @onSurface; caret-color: @primary; }
entry {
    background-color: @surfaceContainerHigh; border: none; outline: none; box-shadow: inset 0 -1px @outline;
    border-radius: 8px 8px 0 0; min-height: 48px; padding: 0 16px;
}
entry:focus-within { background-color: @surfaceContainerHighest; box-shadow: inset 0 -2px @primary; }
entry > image { color: @onSurfaceVariant; }
selection, text selection, entry selection { background-color: @primary; color: @onPrimary; }

scrolledwindow, viewport, list, listview { background: transparent; }
list > row, listview > row { border-radius: 12px; padding: 8px 12px; background: transparent; }
list > row:hover, listview > row:hover, list.group > row:hover { background-image: image(alpha(@onSurface, 0.08)); }
list > row:selected, listview > row:selected { background-color: @secondaryContainer; color: @onSecondaryContainer; }
scrollbar { background: transparent; border: none; }
scrollbar slider { background-color: @outline; border-radius: 9999px; min-width: 4px; min-height: 4px; margin: 0; border: none; }

popover > contents { background-color: @surfaceContainer; color: @onSurface; border-radius: 16px; box-shadow: none; padding: 8px; }
popover list.group > row { background-color: @surfaceContainerHigh; }
/* a menu's section headings (GTK gives them .title: the page title's 22 pt otherwise) */
popover label.title { font-size: 11pt; font-weight: 500; color: @onSurfaceVariant; }

/* Sliders: Caelestia's StyledSlider (the part done primary, the rest surfaceContainerHighest, a round primary handle) */
scale { padding: 8px 0; }
scale trough { background-color: @surfaceContainerHighest; border: none; border-radius: 9999px; min-height: 4px; min-width: 4px; }
scale highlight { background-color: @primary; border: none; border-radius: 9999px; margin: 0; min-width: 0; min-height: 0; }
scale slider { background-color: @primary; border: none; box-shadow: none; outline: none; border-radius: 9999px; min-width: 16px; min-height: 16px; margin: -6px; }
scale slider:hover { box-shadow: 0 0 0 6px alpha(@primary, 0.12); }
scale:disabled { opacity: 0.38; }
scale marks indicator { background-color: @outline; min-width: 1px; min-height: 4px; }
tooltip { background-color: @inverseSurface; color: @inverseOnSurface; border-radius: 8px; }
"#;

fn scheme_path() -> PathBuf {
    std::env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| glib::home_dir().join(".local/state"))
        .join("caelestia/scheme.json")
}
fn shell_path() -> PathBuf {
    glib::user_config_dir().join("caelestia/shell.json")
}
fn settings_path() -> PathBuf {
    glib::user_config_dir().join("dots/settings.json")
}

thread_local! {
    // (the provider, the files' monitors and the last good look: alive as long as the app)
    static STATE: RefCell<Option<(gtk::CssProvider, Vec<gio::FileMonitor>, Look)>> = const { RefCell::new(None) };
}

/// Reads both files (a missing or half-written one keeps what was there) and loads the CSS again
fn reload() {
    STATE.with_borrow_mut(|s| {
        let Some((provider, _, look)) = s else { return };
        let mut next = look.clone();
        if let Ok(j) = std::fs::read_to_string(scheme_path()) {
            next = next.with_scheme(&j).unwrap_or(next);
        }
        if let Ok(j) = std::fs::read_to_string(shell_path()) {
            next = next.with_fonts(&j).unwrap_or(next);
        }
        match std::fs::read_to_string(settings_path()) {
            Ok(j) => next = next.with_settings(&j).unwrap_or(next),
            // (no settings file: AMOLED's default, on)
            Err(_) => next.amoled = true,
        }
        provider.load_from_string(&next.css());
        if let Some(settings) = gtk::Settings::default() {
            settings.set_gtk_interface_color_scheme(if next.light {
                gtk::InterfaceColorScheme::Light
            } else {
                gtk::InterfaceColorScheme::Dark
            });
        }
        *look = next;
    });
}

/// Caelestia's look on every window of this app, and again whenever the wallpaper's scheme or the fonts change
pub fn install() {
    let Some(display) = gdk::Display::default() else { return };
    let provider = gtk::CssProvider::new();
    gtk::style_context_add_provider_for_display(&display, &provider, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION);
    // (a missing file is watched too: GIO tells when Caelestia first writes it)
    let monitors = [scheme_path(), shell_path(), settings_path()]
        .iter()
        .filter_map(|p| gio::File::for_path(p).monitor_file(gio::FileMonitorFlags::NONE, gio::Cancellable::NONE).ok())
        .inspect(|m| {
            m.connect_changed(|_, _, _, event| {
                if matches!(
                    event,
                    gio::FileMonitorEvent::ChangesDoneHint | gio::FileMonitorEvent::Created | gio::FileMonitorEvent::MovedIn
                        | gio::FileMonitorEvent::Renamed
                ) {
                    reload();
                }
            });
        })
        .collect();
    STATE.with_borrow_mut(|s| *s = Some((provider, monitors, Look::default())));
    reload();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scheme_colours_replace_the_fallback_and_bad_ones_are_dropped() {
        let j = r#"{"mode":"light","colours":{"primary":"ABCDEF","surface":"12345","x;}":"000000","onSurface":"zzzzzz"}}"#;
        let l = Look::default().with_scheme(j).unwrap();
        assert_eq!(l.colours["primary"], "abcdef");
        assert_eq!(l.colours["surface"], "0d0e12"); // (5 digits: the fallback kept)
        assert_eq!(l.colours["onSurface"], "e5e4f0");
        assert!(!l.colours.contains_key("x;}"));
        assert!(l.light);
        assert!(l.css().contains("@define-color primary #abcdef;"));
    }

    #[test]
    fn amoled_blackens_dark_mode_as_the_shell_does() {
        let on = Look::default();
        let c = on.shown_colours();
        assert_eq!(c["surface"], "000000");
        assert_eq!(c["surfaceContainerLow"], "000000");
        // (amoled-apps' darker("181920") gives the same: the shell's Qt.darker)
        assert_eq!(c["surfaceContainer"], "0e0f13");
        assert_eq!(c["primary"], "bdc4ee");
        let off = on.with_settings(r#"{"look.amoled": false}"#).unwrap();
        assert_eq!(off.shown_colours()["surface"], "0d0e12");
        let light = on.with_scheme(r#"{"mode":"light","colours":{}}"#).unwrap();
        assert_eq!(light.shown_colours()["surface"], "0d0e12");
        assert!(on.with_settings(r#"{"other": 1}"#).unwrap().amoled);
    }

    #[test]
    fn half_written_files_keep_the_last_look() {
        assert!(Look::default().with_scheme("{\"colours\": {").is_none());
        assert!(Look::default().with_fonts("").is_none());
    }

    #[test]
    fn fonts_default_where_unnamed_and_cannot_break_the_css() {
        let l = Look::default()
            .with_fonts(r#"{"appearance":{"font":{"body":{"family":"Rubik"},"mono":{"family":"A\"; } * { color: red; \""}}}}"#)
            .unwrap();
        assert_eq!(l.body, "Rubik");
        assert_eq!(l.title, DEFAULT_FONT);
        assert!(!l.mono.contains('"'));
        assert!(l.css().contains("window, popover, tooltip { font-family: \"Rubik\"; }"));
    }
}
