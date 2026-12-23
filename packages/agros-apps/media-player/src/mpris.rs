//! MPRIS (org.mpris.MediaPlayer2): what the shell's media controls, playerctl and the media keys use to see and work
//! a player. Its properties read from the player when asked; changes sent as PropertiesChanged.

use crate::{Player, queue::Repeat};
use gtk::{gio, glib, prelude::*};
use std::{collections::HashMap, rc::Weak};

const PATH: &str = "/org/mpris/MediaPlayer2";
const ROOT: &str = "org.mpris.MediaPlayer2";
const PLAYER: &str = "org.mpris.MediaPlayer2.Player";
const XML: &str = r#"<node>
<interface name="org.mpris.MediaPlayer2">
  <method name="Raise"/><method name="Quit"/>
  <property name="CanQuit" type="b" access="read"/>
  <property name="CanRaise" type="b" access="read"/>
  <property name="HasTrackList" type="b" access="read"/>
  <property name="Identity" type="s" access="read"/>
  <property name="DesktopEntry" type="s" access="read"/>
  <property name="SupportedUriSchemes" type="as" access="read"/>
  <property name="SupportedMimeTypes" type="as" access="read"/>
</interface>
<interface name="org.mpris.MediaPlayer2.Player">
  <method name="Next"/><method name="Previous"/><method name="Pause"/><method name="PlayPause"/><method name="Stop"/><method name="Play"/>
  <method name="Seek"><arg direction="in" type="x" name="Offset"/></method>
  <method name="SetPosition"><arg direction="in" type="o" name="TrackId"/><arg direction="in" type="x" name="Position"/></method>
  <method name="OpenUri"><arg direction="in" type="s" name="Uri"/></method>
  <signal name="Seeked"><arg type="x" name="Position"/></signal>
  <property name="PlaybackStatus" type="s" access="read"/>
  <property name="LoopStatus" type="s" access="readwrite"/>
  <property name="Rate" type="d" access="readwrite"/>
  <property name="Shuffle" type="b" access="readwrite"/>
  <property name="Metadata" type="a{sv}" access="read"/>
  <property name="Volume" type="d" access="readwrite"/>
  <property name="Position" type="x" access="read"/>
  <property name="MinimumRate" type="d" access="read"/>
  <property name="MaximumRate" type="d" access="read"/>
  <property name="CanGoNext" type="b" access="read"/>
  <property name="CanGoPrevious" type="b" access="read"/>
  <property name="CanPlay" type="b" access="read"/>
  <property name="CanPause" type="b" access="read"/>
  <property name="CanSeek" type="b" access="read"/>
  <property name="CanControl" type="b" access="read"/>
</interface>
</node>"#;

pub struct Mpris {
    conn: gio::DBusConnection,
}

/// A property's value now (None: not one of ours)
fn get(p: &Player, name: &str) -> Option<glib::Variant> {
    Some(match name {
        "CanQuit" | "CanRaise" | "CanControl" | "CanPause" => true.to_variant(),
        "HasTrackList" => false.to_variant(),
        "Identity" => "Media Player".to_variant(),
        "DesktopEntry" => "org.agros.MediaPlayer".to_variant(),
        "SupportedUriSchemes" => vec!["file", "http", "https"].to_variant(),
        "SupportedMimeTypes" => vec!["video/*", "audio/*"].to_variant(),
        "PlaybackStatus" => p.status().to_variant(),
        "LoopStatus" => p.repeat().mpris().to_variant(),
        "Rate" => p.rate().to_variant(),
        "Shuffle" => p.shuffle().to_variant(),
        "Metadata" => p.metadata().to_variant(),
        "Volume" => p.volume().to_variant(),
        "Position" => ((p.position() * 1e6) as i64).to_variant(),
        "MinimumRate" => 0.5f64.to_variant(),
        "MaximumRate" => 2.0f64.to_variant(),
        "CanGoNext" => p.can_go(1).to_variant(),
        "CanGoPrevious" => p.can_go(-1).to_variant(),
        "CanPlay" | "CanSeek" => p.has_track().to_variant(),
        _ => return None,
    })
}

impl Mpris {
    /// Both interfaces on the app's session connection, and the name org.mpris.MediaPlayer2.agros-media-player
    pub fn register(app: &gtk::Application, player: Weak<Player>) -> Option<Mpris> {
        let conn = app.dbus_connection()?;
        let node = gio::DBusNodeInfo::for_xml(XML).ok()?;
        for iface in [ROOT, PLAYER] {
            let info = node.lookup_interface(iface)?;
            let (p1, p2, p3) = (player.clone(), player.clone(), player.clone());
            let app = app.clone();
            conn.register_object(PATH, &info)
                .method_call(move |_, _, _, _, method, params, call| {
                    if let Some(p) = p1.upgrade() {
                        match method {
                            "Raise" => p.win.present(),
                            "Quit" => app.quit(),
                            "Next" => p.mpris_next(),
                            "Previous" => p.mpris_previous(),
                            "Pause" => p.set_playing(false),
                            "Play" => p.set_playing(true),
                            "PlayPause" => p.mpris_play_pause(),
                            "Stop" => p.stop(),
                            "Seek" => {
                                if let Some((off,)) = params.get::<(i64,)>() {
                                    p.seek_by(off as f64 / 1e6);
                                }
                            }
                            "SetPosition" => {
                                if let Some(pos) = params.try_child_value(1).and_then(|v| v.get::<i64>()) {
                                    p.seek_to(pos as f64 / 1e6, true);
                                }
                            }
                            "OpenUri" => {
                                if let Some((uri,)) = params.get::<(String,)>() {
                                    p.open_uri(&uri);
                                }
                            }
                            _ => {}
                        }
                    }
                    call.return_value(None);
                })
                .property(move |_, _, _, _, name| {
                    p2.upgrade().and_then(|p| get(&p, name)).unwrap_or_else(|| false.to_variant())
                })
                .set_property(move |_, _, _, _, name, v| {
                    let Some(p) = p3.upgrade() else { return false };
                    match name {
                        "LoopStatus" => p.set_repeat_from(Repeat::from_mpris(v.str().unwrap_or(""))),
                        "Rate" => p.set_rate_from(v.get::<f64>().unwrap_or(1.0)),
                        "Shuffle" => p.set_shuffle(v.get::<bool>().unwrap_or(false)),
                        "Volume" => p.set_volume(v.get::<f64>().unwrap_or(1.0)),
                        _ => return false,
                    }
                    true
                })
                .build()
                .ok()?;
        }
        gio::bus_own_name_on_connection(
            &conn,
            "org.mpris.MediaPlayer2.agros-media-player",
            gio::BusNameOwnerFlags::NONE,
            |_, _| {},
            |_, _| {},
        );
        Some(Mpris { conn })
    }

    /// The player's properties that changed, told to whoever's watching
    pub fn changed(&self, p: &Player, names: &[&str]) {
        let d: HashMap<String, glib::Variant> = names.iter().filter_map(|n| get(p, n).map(|v| (n.to_string(), v))).collect();
        let body = (PLAYER, d, Vec::<String>::new()).to_variant();
        let _ = self.conn.emit_signal(None, PATH, "org.freedesktop.DBus.Properties", "PropertiesChanged", Some(&body));
    }

    pub fn seeked(&self, us: i64) {
        let _ = self.conn.emit_signal(None, PATH, PLAYER, "Seeked", Some(&(us,).to_variant()));
    }
}
