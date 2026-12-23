//! What Maps asks OpenStreetMap's free services, and their answers read: places by name as you type and what's at a
//! point (Photon, komoot's, made for search-as-you-type, which Nominatim's rules forbid), a place's details (Nominatim:
//! opening hours, phone, website), routes by car, bike or on foot with their turns (OSRM, FOSSGIS's, as
//! openstreetmap.org's own directions), places of a kind nearby (Overpass). And the map's layers, how near to zoom to a
//! place, the view and the places you saved, kept between runs.

use gtk::glib;
use serde_json::{Value, json};

/// A place: found, clicked, saved
#[derive(Debug, Clone, PartialEq)]
pub struct Place {
    pub name: String,
    /// Its address (or the rest of it), one line
    pub sub: String,
    /// What it is ("Restaurant", "City")
    pub kind: String,
    pub lat: f64,
    pub lon: f64,
    pub zoom: f64,
    /// OpenStreetMap's object: N, W or R and its number (its details looked up by it)
    pub osm: Option<(char, u64)>,
}

/// A map's look: its id, name, tiles (libshumate's {z}/{x}/{y}), nearest zoom, and whose it is
pub struct Layer {
    pub id: &'static str,
    pub name: &'static str,
    pub url: &'static str,
    pub max: u32,
    pub license: &'static str,
    pub license_uri: &'static str,
}

/// The looks offered: OpenStreetMap's own first (libshumate's), then the free ones its wiki lists for apps' use
pub const LAYERS: [Layer; 5] = [
    Layer { id: "osm-mapnik", name: "Standard", url: "", max: 19, license: "", license_uri: "" },
    Layer {
        id: "agros-satellite",
        name: "Satellite",
        url: "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg",
        max: 15,
        license: "Sentinel-2 cloudless by EOX IT Services GmbH (contains modified Copernicus Sentinel data 2016)",
        license_uri: "https://s2maps.eu",
    },
    Layer {
        id: "agros-topo",
        name: "Terrain",
        url: "https://a.tile.opentopomap.org/{z}/{x}/{y}.png",
        max: 17,
        license: "Map data © OpenStreetMap contributors, SRTM; style © OpenTopoMap (CC-BY-SA)",
        license_uri: "https://opentopomap.org",
    },
    Layer {
        id: "agros-cycle",
        name: "Cycling",
        url: "https://a.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png",
        max: 20,
        license: "Map data © OpenStreetMap contributors; style CyclOSM, tiles OpenStreetMap France",
        license_uri: "https://www.cyclosm.org",
    },
    Layer {
        id: "agros-hot",
        name: "Humanitarian",
        url: "https://a.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png",
        max: 20,
        license: "Map data © OpenStreetMap contributors; style Humanitarian OpenStreetMap Team, tiles OpenStreetMap France",
        license_uri: "https://www.hotosm.org",
    },
];

fn esc(s: &str) -> String {
    glib::Uri::escape_string(s, None, false).to_string()
}

/// Photon speaks these; other languages get its default (each place's own names)
fn photon_lang(lang: &str) -> &str {
    if ["en", "de", "fr", "it"].contains(&lang) { lang } else { "default" }
}

/// Places by name, nearest `near` first (the map's middle)
pub fn search_url(q: &str, lang: &str, near: (f64, f64)) -> String {
    format!("https://photon.komoot.io/api/?q={}&limit=8&lang={}&lat={:.4}&lon={:.4}", esc(q), photon_lang(lang), near.0, near.1)
}

/// What's at a point
pub fn reverse_url(lat: f64, lon: f64, lang: &str) -> String {
    format!("https://photon.komoot.io/reverse?lat={lat:.6}&lon={lon:.6}&lang={}", photon_lang(lang))
}

/// "gas_station" → "Gas station"
fn words(s: &str) -> String {
    let s = s.replace('_', " ");
    let mut c = s.chars();
    c.next().map(|f| f.to_uppercase().chain(c).collect()).unwrap_or_default()
}

/// How near to zoom to a kind of place with no box of its own
fn zoom_of(kind: &str) -> f64 {
    match kind {
        "house" | "building" => 18.0,
        "street" => 17.0,
        "locality" | "district" => 14.0,
        "city" => 12.0,
        "county" => 9.0,
        "state" => 7.0,
        "country" => 5.0,
        _ => 17.0,
    }
}

/// Photon's GeoJSON read
pub fn parse_places(text: &str) -> Vec<Place> {
    let Ok(v) = serde_json::from_str::<Value>(text) else { return Vec::new() };
    let Some(fs) = v["features"].as_array() else { return Vec::new() };
    fs.iter()
        .filter_map(|f| {
            let p = &f["properties"];
            let c = f["geometry"]["coordinates"].as_array()?;
            let (lon, lat) = (c.first()?.as_f64()?, c.get(1)?.as_f64()?);
            let s = |k: &str| p[k].as_str().unwrap_or("").to_string();
            let street = [s("street"), s("housenumber")].iter().filter(|x| !x.is_empty()).cloned().collect::<Vec<_>>().join(" ");
            let name = [s("name"), street.clone(), s("city"), s("country")].into_iter().find(|x| !x.is_empty())?;
            let town = [s("postcode"), s("city")].iter().filter(|x| !x.is_empty()).cloned().collect::<Vec<_>>().join(" ");
            let sub = [if street == name { String::new() } else { street }, town, s("state"), s("country")]
                .into_iter()
                .filter(|x| !x.is_empty() && *x != name)
                .collect::<Vec<_>>()
                .join(", ");
            let kind = if s("osm_key") == "place" || s("osm_value").is_empty() { words(&s("type")) } else { words(&s("osm_value")) };
            let zoom = match p["extent"].as_array().map(|e| e.iter().filter_map(Value::as_f64).collect::<Vec<_>>()) {
                Some(e) if e.len() == 4 => zoom_for(e[3], e[1], e[0], e[2]),
                _ => zoom_of(&s("type")),
            };
            let osm = s("osm_type").chars().next().zip(p["osm_id"].as_u64());
            Some(Place { name, sub, kind, lat, lon, zoom, osm })
        })
        .collect()
}

/// A place's details by its OpenStreetMap object
pub fn details_url(osm: (char, u64), lang: &str) -> String {
    format!("https://nominatim.openstreetmap.org/lookup?osm_ids={}{}&format=jsonv2&extratags=1&accept-language={lang}", osm.0, osm.1)
}

/// What a place's page lists: (its icon, the line, a link it opens, if any)
pub fn parse_details(text: &str) -> Vec<(&'static str, String, Option<String>)> {
    let Ok(Value::Array(v)) = serde_json::from_str::<Value>(text) else { return Vec::new() };
    let Some(p) = v.first() else { return Vec::new() };
    let t = &p["extratags"];
    let tag = |k: &str| t[k].as_str().map(str::to_string);
    let mut out = Vec::new();
    if let Some(h) = tag("opening_hours") {
        out.push(("schedule", h.replace("; ", "\n"), None));
    }
    if let Some(ph) = tag("phone").or_else(|| tag("contact:phone")) {
        out.push(("call", ph.clone(), Some(format!("tel:{}", ph.replace(' ', "")))));
    }
    if let Some(w) = tag("website").or_else(|| tag("contact:website")) {
        let shown = w.trim_start_matches("https://").trim_start_matches("http://").trim_end_matches('/').to_string();
        out.push(("language", shown, Some(w)));
    }
    if let Some(c) = tag("cuisine") {
        out.push(("restaurant", words(&c.replace(';', ", ")), None));
    }
    if let Some(w) = tag("wheelchair") {
        out.push(("accessible", format!("Wheelchair: {w}"), None));
    }
    if let Some(wp) = tag("wikipedia")
        && let Some((l, title)) = wp.split_once(':')
    {
        out.push(("menu_book", format!("Wikipedia: {title}"), Some(format!("https://{l}.wikipedia.org/wiki/{}", esc(&title.replace(' ', "_"))))));
    }
    out
}

/// How you go
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Travel {
    Car,
    Bike,
    Foot,
}

pub fn route_url(by: Travel, from: (f64, f64), to: (f64, f64)) -> String {
    let p = match by {
        Travel::Car => "car",
        Travel::Bike => "bike",
        Travel::Foot => "foot",
    };
    format!(
        "https://routing.openstreetmap.de/routed-{p}/route/v1/driving/{:.6},{:.6};{:.6},{:.6}?overview=full&geometries=geojson&steps=true&alternatives=true",
        from.1, from.0, to.1, to.0
    )
}

#[derive(Debug, Clone, PartialEq)]
pub struct Step {
    pub icon: &'static str,
    pub text: String,
    pub metres: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Route {
    pub metres: f64,
    pub seconds: f64,
    /// The roads it takes most ("via A100")
    pub via: String,
    pub line: Vec<(f64, f64)>,
    pub steps: Vec<Step>,
}

/// A turn as words and its arrow
fn step(s: &Value) -> Step {
    let m = &s["maneuver"];
    let (kind, modifier) = (m["type"].as_str().unwrap_or(""), m["modifier"].as_str().unwrap_or(""));
    let name = s["name"].as_str().filter(|n| !n.is_empty()).or(s["ref"].as_str()).unwrap_or("");
    let onto = |verb: &str| if name.is_empty() { verb.to_string() } else { format!("{verb} onto {name}") };
    let way = match modifier {
        "left" => "left",
        "right" => "right",
        "slight left" => "slightly left",
        "slight right" => "slightly right",
        "sharp left" => "sharp left",
        "sharp right" => "sharp right",
        "uturn" => "around",
        _ => "",
    };
    let text = match kind {
        "depart" => if name.is_empty() { "Head off".into() } else { format!("Head off on {name}") },
        "arrive" => "You've arrived".into(),
        "roundabout" | "rotary" => {
            let n = m["exit"].as_u64().map(|e| format!(", exit {e}")).unwrap_or_default();
            if name.is_empty() { format!("At the roundabout{n}") } else { format!("At the roundabout{n}, onto {name}") }
        }
        "merge" => onto("Merge"),
        "on ramp" => onto("Take the ramp"),
        "off ramp" => onto("Take the exit"),
        "fork" => onto(&format!("Keep {}", if way.is_empty() { "on" } else { way })),
        _ if modifier == "straight" || way.is_empty() => onto("Go straight"),
        _ if modifier == "uturn" => onto("Turn around"),
        _ => onto(&format!("Turn {way}")),
    };
    let icon = match (kind, modifier) {
        ("arrive", _) => "flag",
        ("depart", _) => "trip_origin",
        ("roundabout" | "rotary", _) => "roundabout_right",
        (_, "left" | "sharp left") => "turn_left",
        (_, "right" | "sharp right") => "turn_right",
        (_, "slight left") => "turn_slight_left",
        (_, "slight right") => "turn_slight_right",
        (_, "uturn") => "u_turn_left",
        _ => "straight",
    };
    Step { icon, text, metres: s["distance"].as_f64().unwrap_or(0.0) }
}

/// OSRM's routes read, the quickest first
pub fn parse_routes(text: &str) -> Result<Vec<Route>, String> {
    let v = serde_json::from_str::<Value>(text).map_err(|_| "the routing server's answer couldn't be read".to_string())?;
    if v["code"] != "Ok" {
        return Err(match v["code"].as_str() {
            Some("NoRoute") => "There's no way there this way".into(),
            Some("NoSegment") => "One end is too far from any road".into(),
            _ => v["message"].as_str().unwrap_or("The routing server said no").to_string(),
        });
    }
    let rs = v["routes"].as_array().cloned().unwrap_or_default();
    Ok(rs
        .iter()
        .map(|r| {
            let line = r["geometry"]["coordinates"]
                .as_array()
                .map(|c| c.iter().filter_map(|p| Some((p.get(1)?.as_f64()?, p.get(0)?.as_f64()?))).collect())
                .unwrap_or_default();
            let legs = r["legs"].as_array().cloned().unwrap_or_default();
            let steps = legs.iter().flat_map(|l| l["steps"].as_array().cloned().unwrap_or_default()).map(|s| step(&s)).collect();
            let via = legs.iter().filter_map(|l| l["summary"].as_str()).filter(|s| !s.is_empty()).collect::<Vec<_>>().join(", ");
            Route { metres: r["distance"].as_f64().unwrap_or(0.0), seconds: r["duration"].as_f64().unwrap_or(0.0), via, line, steps }
        })
        .collect())
}

/// "1 h 5 min", "12 min"
pub fn duration(secs: f64) -> String {
    let m = (secs / 60.0).round() as u64;
    match (m / 60, m % 60) {
        (0, m) => format!("{} min", m.max(1)),
        (h, 0) => format!("{h} h"),
        (h, m) => format!("{h} h {m} min"),
    }
}

/// "850 m", "3.2 km", "120 km"
pub fn distance(m: f64) -> String {
    match m {
        m if m < 1000.0 => format!("{} m", ((m / 10.0).round() * 10.0) as u64),
        m if m < 100_000.0 => format!("{:.1} km", m / 1000.0),
        m => format!("{:.0} km", m / 1000.0),
    }
}

/// The kinds of place found nearby (Google's chips): its name, icon, and OpenStreetMap's tag
pub const NEARBY: [(&str, &str, &str); 8] = [
    ("Restaurants", "restaurant", "amenity=restaurant"),
    ("Cafés", "local_cafe", "amenity=cafe"),
    ("Groceries", "local_grocery_store", "shop=supermarket"),
    ("Fuel", "local_gas_station", "amenity=fuel"),
    ("Pharmacies", "local_pharmacy", "amenity=pharmacy"),
    ("Hotels", "hotel", "tourism=hotel"),
    ("Parking", "local_parking", "amenity=parking"),
    ("ATMs", "atm", "amenity=atm"),
];

/// Places of that kind in the box (south, west, north, east), all of them: Overpass's
pub fn nearby_url(tag: &str, bbox: (f64, f64, f64, f64)) -> String {
    let (k, v) = tag.split_once('=').unwrap_or((tag, ""));
    let q = format!("[out:json][timeout:15];nwr[\"{k}\"=\"{v}\"]({:.5},{:.5},{:.5},{:.5});out center 60;", bbox.0, bbox.1, bbox.2, bbox.3);
    format!("https://overpass-api.de/api/interpreter?data={}", esc(&q))
}

/// The same from Photon when Overpass's busy (it often is): only those with the kind's word in their name
pub fn nearby_fallback_url(tag: &str, bbox: (f64, f64, f64, f64)) -> String {
    let (k, v) = tag.split_once('=').unwrap_or((tag, ""));
    format!("https://photon.komoot.io/api/?q={v}&osm_tag={k}:{v}&bbox={:.5},{:.5},{:.5},{:.5}&limit=50", bbox.1, bbox.0, bbox.3, bbox.2)
}

/// Overpass's answer read (nameless ones left out: a car park's often unnamed, called by its kind then)
pub fn parse_nearby(text: &str, kind: &str) -> Vec<Place> {
    let Ok(v) = serde_json::from_str::<Value>(text) else { return Vec::new() };
    v["elements"]
        .as_array()
        .map(|es| {
            es.iter()
                .filter_map(|e| {
                    let (lat, lon) = match (e["lat"].as_f64(), e["lon"].as_f64()) {
                        (Some(a), Some(b)) => (a, b),
                        _ => (e["center"]["lat"].as_f64()?, e["center"]["lon"].as_f64()?),
                    };
                    let t = &e["tags"];
                    let tag = |k: &str| t[k].as_str().unwrap_or("").to_string();
                    let name = Some(tag("name")).filter(|n| !n.is_empty()).or_else(|| (kind == "Parking" || kind == "ATMs").then(|| kind.trim_end_matches('s').to_string()))?;
                    let sub = [[tag("addr:street"), tag("addr:housenumber")].join(" ").trim().to_string(), tag("addr:city")]
                        .into_iter()
                        .filter(|x| !x.is_empty())
                        .collect::<Vec<_>>()
                        .join(", ");
                    let osm = e["type"].as_str().and_then(|t| t.chars().next()).map(|c| c.to_ascii_uppercase()).zip(e["id"].as_u64());
                    Some(Place { name, sub, kind: kind.trim_end_matches('s').to_string(), lat, lon, zoom: 18.0, osm })
                })
                .collect()
        })
        .unwrap_or_default()
}

/// The zoom that fits a box (south, north, west, east) in a window: a country far, a street near. A zoom's 256 px
/// tile spans 360°/2^zoom; a window's about four tiles wide, two high
pub fn zoom_for(s: f64, n: f64, w: f64, e: f64) -> f64 {
    let (lat, lon) = ((n - s).abs().max(1e-6), (e - w).abs().max(1e-6));
    ((4.0 * 360.0 / lon).log2().min((2.0 * 170.0 / lat).log2())).clamp(2.0, 18.0).floor()
}

/// A line's middle and the zoom that fits it
pub fn fit(line: &[(f64, f64)]) -> Option<(f64, f64, f64)> {
    let s = line.iter().map(|p| p.0).fold(f64::INFINITY, f64::min);
    let n = line.iter().map(|p| p.0).fold(f64::NEG_INFINITY, f64::max);
    let w = line.iter().map(|p| p.1).fold(f64::INFINITY, f64::min);
    let e = line.iter().map(|p| p.1).fold(f64::NEG_INFINITY, f64::max);
    (!line.is_empty()).then(|| ((s + n) / 2.0, (w + e) / 2.0, zoom_for(s, n, w, e) - 1.0))
}

/// openstreetmap.org's link to a point
pub fn link(lat: f64, lon: f64, zoom: f64) -> String {
    format!("https://www.openstreetmap.org/?mlat={lat:.6}&mlon={lon:.6}#map={}/{lat:.5}/{lon:.5}", zoom.round())
}

/// The view kept: "lat lon zoom [layer]"
pub fn read_view(s: &str) -> Option<(f64, f64, f64, String)> {
    let f: Vec<&str> = s.split_whitespace().collect();
    let num = |i: usize| f.get(i).and_then(|x| x.parse::<f64>().ok());
    let (lat, lon, z) = (num(0)?, num(1)?, num(2)?);
    (lat.abs() <= 90.0 && lon.abs() <= 180.0).then(|| (lat, lon, z, f.get(3).unwrap_or(&"osm-mapnik").to_string()))
}

/// The places you saved, as kept
pub fn read_saved(text: &str) -> Vec<Place> {
    let Ok(Value::Array(v)) = serde_json::from_str::<Value>(text) else { return Vec::new() };
    v.iter()
        .filter_map(|p| {
            Some(Place {
                name: p["name"].as_str()?.to_string(),
                sub: p["sub"].as_str().unwrap_or("").to_string(),
                kind: p["kind"].as_str().unwrap_or("").to_string(),
                lat: p["lat"].as_f64()?,
                lon: p["lon"].as_f64()?,
                zoom: p["zoom"].as_f64().unwrap_or(17.0),
                osm: p["osm"].as_str().and_then(|o| Some((o.chars().next()?, o[1..].parse().ok()?))),
            })
        })
        .collect()
}

pub fn write_saved(places: &[Place]) -> String {
    let v: Vec<Value> = places
        .iter()
        .map(|p| {
            json!({"name": p.name, "sub": p.sub, "kind": p.kind, "lat": p.lat, "lon": p.lon, "zoom": p.zoom,
                   "osm": p.osm.map(|(t, i)| format!("{t}{i}"))})
        })
        .collect();
    serde_json::to_string_pretty(&v).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn places_are_read_and_zoomed_to_their_size() {
        let j = r#"{"features":[
          {"properties":{"osm_type":"W","osm_id":518071791,"osm_key":"building","osm_value":"gate","type":"house",
           "housenumber":"1","name":"Brandenburger Tor","street":"Pariser Platz","city":"Berlin","country":"Deutschland",
           "postcode":"10117","extent":[13.3775798,52.5164328,13.3778251,52.516117]},"geometry":{"coordinates":[13.3777,52.5162]}},
          {"properties":{"osm_type":"R","osm_id":62422,"osm_key":"place","osm_value":"city","type":"city","name":"Berlin",
           "country":"Deutschland","extent":[13.0883,52.6755,13.7611,52.3382]},"geometry":{"coordinates":[13.39,52.51]}},
          {"properties":{"type":"street","street":"Unter den Linden","city":"Berlin"},"geometry":{"coordinates":[13.38,52.517]}},
          {"properties":{"name":"no point"}}]}"#;
        let p = parse_places(j);
        assert_eq!(p.len(), 3);
        assert_eq!((p[0].name.as_str(), p[0].sub.as_str(), p[0].kind.as_str()), ("Brandenburger Tor", "Pariser Platz 1, 10117 Berlin, Deutschland", "Gate"));
        assert_eq!((p[0].zoom, p[0].osm), (18.0, Some(('W', 518071791))));
        assert_eq!((p[1].kind.as_str(), p[1].zoom), ("City", 9.0));
        assert_eq!((p[2].name.as_str(), p[2].sub.as_str(), p[2].zoom), ("Unter den Linden", "Berlin", 17.0));
        assert!(parse_places("junk").is_empty());
        assert!(search_url("São Paulo & co", "pt", (1.0, 2.0)).contains("q=S%C3%A3o%20Paulo%20%26%20co&limit=8&lang=default&lat=1.0000"));
        assert_eq!(zoom_for(36.0, 71.0, -10.0, 40.0), 3.0);
    }

    #[test]
    fn a_places_details_and_whats_near() {
        let d = r#"[{"extratags":{"opening_hours":"Mo-Fr 08:00-18:00; Sa 09:00-14:00","phone":"+49 30 123",
                   "website":"https://example.org/","wikipedia":"de:Brandenburger Tor"}}]"#;
        let d = parse_details(d);
        assert_eq!(d[0], ("schedule", "Mo-Fr 08:00-18:00\nSa 09:00-14:00".into(), None));
        assert_eq!(d[1].2.as_deref(), Some("tel:+4930123"));
        assert_eq!(d[2].1, "example.org");
        assert_eq!(d[3].2.as_deref(), Some("https://de.wikipedia.org/wiki/Brandenburger_Tor"));
        let o = r#"{"elements":[{"type":"node","id":1,"lat":52.5,"lon":13.4,"tags":{"name":"Zur Linde","addr:street":"Hauptstr.","addr:housenumber":"5"}},
                                {"type":"way","id":2,"center":{"lat":52.51,"lon":13.41},"tags":{}},
                                {"type":"node","id":3,"lat":52.52,"lon":13.42,"tags":{}}]}"#;
        let n = parse_nearby(o, "Restaurants");
        assert_eq!(n.len(), 1);
        assert_eq!((n[0].name.as_str(), n[0].sub.as_str(), n[0].osm), ("Zur Linde", "Hauptstr. 5", Some(('N', 1))));
        assert_eq!(parse_nearby(o, "Parking").len(), 3);
        assert!(nearby_url("amenity=cafe", (1.0, 2.0, 3.0, 4.0)).contains("nwr%5B%22amenity%22%3D%22cafe%22%5D%281.00000%2C2.00000%2C3.00000%2C4.00000%29"));
        assert!(nearby_fallback_url("amenity=cafe", (1.0, 2.0, 3.0, 4.0)).ends_with("q=cafe&osm_tag=amenity:cafe&bbox=2.00000,1.00000,4.00000,3.00000&limit=50"));
    }

    #[test]
    fn routes_read_with_their_turns() {
        let r = r#"{"code":"Ok","routes":[{"distance":3250.0,"duration":3900,"geometry":{"coordinates":[[13.37,52.51],[13.40,52.52]]},
          "legs":[{"summary":"Unter den Linden","steps":[
            {"maneuver":{"type":"depart"},"name":"Pariser Platz","distance":36.9},
            {"maneuver":{"type":"turn","modifier":"right"},"name":"Ebertstraße","distance":24.4},
            {"maneuver":{"type":"roundabout","exit":2},"name":"","distance":100},
            {"maneuver":{"type":"arrive"},"name":"","distance":0}]}]}]}"#;
        let r = parse_routes(r).unwrap();
        assert_eq!((r[0].via.as_str(), r[0].line[1]), ("Unter den Linden", (52.52, 13.40)));
        let t: Vec<&str> = r[0].steps.iter().map(|s| s.text.as_str()).collect();
        assert_eq!(t, ["Head off on Pariser Platz", "Turn right onto Ebertstraße", "At the roundabout, exit 2", "You've arrived"]);
        assert_eq!(r[0].steps[1].icon, "turn_right");
        assert_eq!(parse_routes(r#"{"code":"NoRoute"}"#), Err("There's no way there this way".into()));
        assert_eq!((duration(3900.0), duration(20.0), duration(7200.0)), ("1 h 5 min".into(), "1 min".into(), "2 h".into()));
        assert_eq!((distance(847.0), distance(3250.0), distance(123_456.0)), ("850 m".into(), "3.2 km".into(), "123 km".into()));
        assert!(route_url(Travel::Bike, (52.5, 13.3), (52.6, 13.4)).starts_with("https://routing.openstreetmap.de/routed-bike/route/v1/driving/13.300000,52.500000;13.400000,52.600000?"));
        assert_eq!(fit(&[(52.0, 13.0), (53.0, 14.0)]).map(|f| (f.0, f.1)), Some((52.5, 13.5)));
    }

    #[test]
    fn the_view_and_saved_places_are_kept() {
        assert_eq!(read_view("52.5 13.4 11"), Some((52.5, 13.4, 11.0, "osm-mapnik".into())));
        assert_eq!(read_view("52.5 13.4 11 agros-topo").map(|v| v.3), Some("agros-topo".into()));
        assert_eq!(read_view("99 0 3"), None);
        let p = Place { name: "Home".into(), sub: "x".into(), kind: "House".into(), lat: 1.5, lon: 2.5, zoom: 18.0, osm: Some(('N', 7)) };
        assert_eq!(read_saved(&write_saved(std::slice::from_ref(&p))), [p]);
        assert!(link(52.5, 13.4, 15.2).ends_with("#map=15/52.50000/13.40000"));
    }
}
