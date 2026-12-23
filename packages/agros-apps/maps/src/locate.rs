//! Where you are, from geoclue (the system's location service, as GNOME Maps and the night light ask it): a client
//! asked for, told who's asking (AgrOS's geoclue config lets Maps in) and how near it needs it, started, its first fix
//! read, stopped. Wi-Fi's or the IP's fix, as near as geoclue can tell.

use gtk::{gio, glib, prelude::*};

const GC: &str = "org.freedesktop.GeoClue2";

async fn call(bus: &gio::DBusConnection, path: &str, iface: &str, method: &str, args: Option<glib::Variant>) -> Result<glib::Variant, String> {
    bus.call_future(Some(GC), path, iface, method, args.as_ref(), None, gio::DBusCallFlags::NONE, 10_000)
        .await
        .map_err(|e| e.message().to_string())
}

fn prop(iface: &str, name: &str) -> glib::Variant {
    (iface, name).to_variant()
}

/// Your latitude, longitude and how near that is (metres), within 20 seconds
pub async fn locate() -> Result<(f64, f64, f64), String> {
    let bus = gio::bus_get_future(gio::BusType::System).await.map_err(|e| e.message().to_string())?;
    let client = call(&bus, "/org/freedesktop/GeoClue2/Manager", &format!("{GC}.Manager"), "GetClient", None).await?;
    let client = client.child_value(0).str().ok_or("geoclue gave no client")?.to_string();
    let set = |name: &str, v: glib::Variant| (format!("{GC}.Client"), name.to_string(), v).to_variant();
    let props = "org.freedesktop.DBus.Properties";
    call(&bus, &client, props, "Set", Some(set("DesktopId", "org.agros.Maps".to_variant()))).await?;
    // (8: exact, as near as it can)
    call(&bus, &client, props, "Set", Some(set("RequestedAccuracyLevel", 8u32.to_variant()))).await?;
    call(&bus, &client, &format!("{GC}.Client"), "Start", None).await?;
    let mut at = None;
    for _ in 0..40 {
        glib::timeout_future(std::time::Duration::from_millis(500)).await;
        let l = call(&bus, &client, props, "Get", Some(prop(&format!("{GC}.Client"), "Location"))).await?;
        let path = l.child_value(0).as_variant().and_then(|v| v.str().map(str::to_string)).unwrap_or_default();
        if !path.is_empty() && path != "/" {
            at = Some(path);
            break;
        }
    }
    let read = async |path: &str| -> Result<(f64, f64, f64), String> {
        let all = call(&bus, path, props, "GetAll", Some((format!("{GC}.Location"),).to_variant())).await?;
        let d = glib::VariantDict::new(Some(&all.child_value(0)));
        let f = |k: &str| d.lookup::<f64>(k).ok().flatten().ok_or(format!("geoclue's fix had no {k}"));
        Ok((f("Latitude")?, f("Longitude")?, f("Accuracy")?))
    };
    let fix = match &at {
        Some(p) => read(p).await,
        None => Err("geoclue found nothing in 20 seconds".into()),
    };
    let _ = call(&bus, &client, &format!("{GC}.Client"), "Stop", None).await;
    fix
}
