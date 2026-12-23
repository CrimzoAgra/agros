//! Weather's data: Open-Meteo's forecast and place search (no key, as Caelestia's dashboard uses them), read into
//! plain values; the places kept; the conditions' names and Caelestia's Material Symbols icons for them.

use serde_json::Value;

#[derive(Clone, Debug, PartialEq)]
pub struct Place {
    pub name: String,
    pub lat: f64,
    pub lon: f64,
}

#[derive(Debug, PartialEq)]
pub struct Now {
    pub temp: f64,
    pub feels: f64,
    pub humidity: f64,
    pub wind: f64,
    pub code: i64,
    pub day: bool,
}

#[derive(Debug, PartialEq)]
pub struct Hour {
    /// "14:00", the place's own time
    pub time: String,
    pub temp: f64,
    pub code: i64,
    pub rain: i64,
    pub day: bool,
}

#[derive(Debug, PartialEq)]
pub struct Day {
    /// "2026-12-22"
    pub date: String,
    pub code: i64,
    pub max: f64,
    pub min: f64,
    pub rain: i64,
    /// "07:57"
    pub sunrise: String,
    pub sunset: String,
}

#[derive(Debug, PartialEq)]
pub struct Forecast {
    pub now: Now,
    /// The next 24 hours from this one
    pub hours: Vec<Hour>,
    pub days: Vec<Day>,
    /// "°C" or "°F", and "km/h" or "mph", as Open-Meteo gave them
    pub temp_unit: String,
    pub wind_unit: String,
}

pub fn forecast_url(p: &Place, fahrenheit: bool) -> String {
    let units = if fahrenheit { "&temperature_unit=fahrenheit&wind_speed_unit=mph" } else { "" };
    format!(
        "https://api.open-meteo.com/v1/forecast?latitude={:.4}&longitude={:.4}\
         &current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day\
         &hourly=temperature_2m,weather_code,precipitation_probability,is_day\
         &daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max\
         &timezone=auto&forecast_days=10{units}",
        p.lat, p.lon
    )
}

pub fn search_url(query: &str, lang: &str) -> String {
    let q: String = escape(query);
    format!("https://geocoding-api.open-meteo.com/v1/search?name={q}&count=8&language={lang}&format=json")
}

/// Percent-encodes everything but letters, digits and -._~ (a place's name, typed: spaces, accents, &)
fn escape(s: &str) -> String {
    s.bytes()
        .map(|b| match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' => (b as char).to_string(),
            _ => format!("%{b:02X}"),
        })
        .collect()
}

fn num(v: &Value) -> Option<f64> {
    v.as_f64()
}
fn list<'a>(v: &'a Value, group: &str, key: &str) -> &'a [Value] {
    v.get(group).and_then(|g| g.get(key)).and_then(|a| a.as_array()).map(|a| a.as_slice()).unwrap_or(&[])
}
/// "2026-12-22T07:57" -> "07:57"
fn clock(t: &str) -> String {
    t.split_once('T').map(|(_, h)| h.to_string()).unwrap_or_default()
}

/// Open-Meteo's answer read; None when it isn't one (an error's JSON, a cut-off download)
pub fn parse_forecast(text: &str) -> Option<Forecast> {
    let v: Value = serde_json::from_str(text).ok()?;
    let c = v.get("current")?;
    let now = Now {
        temp: num(c.get("temperature_2m")?)?,
        feels: num(c.get("apparent_temperature")?)?,
        humidity: num(c.get("relative_humidity_2m")?)?,
        wind: num(c.get("wind_speed_10m")?)?,
        code: c.get("weather_code")?.as_i64()?,
        day: c.get("is_day").and_then(|d| d.as_i64()) != Some(0),
    };
    // (the hour now: the current reading's time, cut to the hour; the hourly list starts at midnight)
    let this_hour = format!("{}:00", c.get("time")?.as_str()?.get(..13)?);
    let times = list(&v, "hourly", "time");
    let start = times.iter().position(|t| t.as_str() == Some(this_hour.as_str())).unwrap_or(0);
    let (temps, codes, rains, days) = (
        list(&v, "hourly", "temperature_2m"),
        list(&v, "hourly", "weather_code"),
        list(&v, "hourly", "precipitation_probability"),
        list(&v, "hourly", "is_day"),
    );
    let hours = (start..times.len().min(start + 24))
        .filter_map(|i| {
            Some(Hour {
                time: clock(times[i].as_str()?),
                temp: num(temps.get(i)?)?,
                code: codes.get(i)?.as_i64()?,
                rain: rains.get(i).and_then(|r| r.as_i64()).unwrap_or(0),
                day: days.get(i).and_then(|d| d.as_i64()) != Some(0),
            })
        })
        .collect();
    let dates = list(&v, "daily", "time");
    let get = |k: &str, i: usize| list(&v, "daily", k).get(i).cloned().unwrap_or(Value::Null);
    let days = (0..dates.len())
        .filter_map(|i| {
            Some(Day {
                date: dates[i].as_str()?.to_string(),
                code: get("weather_code", i).as_i64()?,
                max: get("temperature_2m_max", i).as_f64()?,
                min: get("temperature_2m_min", i).as_f64()?,
                rain: get("precipitation_probability_max", i).as_i64().unwrap_or(0),
                sunrise: clock(get("sunrise", i).as_str().unwrap_or("")),
                sunset: clock(get("sunset", i).as_str().unwrap_or("")),
            })
        })
        .collect();
    let unit = |k: &str, d: &str| {
        v.pointer(&format!("/current_units/{k}")).and_then(|u| u.as_str()).unwrap_or(d).to_string()
    };
    Some(Forecast {
        now,
        hours,
        days,
        temp_unit: unit("temperature_2m", "°C"),
        wind_unit: unit("wind_speed_10m", "km/h"),
    })
}

/// The places a search found: "Porto, Porto, Portugal" (town, region, country, each once)
pub fn parse_search(text: &str) -> Vec<Place> {
    let Ok(v) = serde_json::from_str::<Value>(text) else { return vec![] };
    let Some(results) = v.get("results").and_then(|r| r.as_array()) else { return vec![] };
    results
        .iter()
        .filter_map(|r| {
            let mut parts: Vec<&str> = vec![];
            for k in ["name", "admin1", "country"] {
                if let Some(s) = r.get(k).and_then(|s| s.as_str()).filter(|s| !s.is_empty() && !parts.contains(s)) {
                    parts.push(s);
                }
            }
            Some(Place { name: parts.join(", "), lat: num(r.get("latitude")?)?, lon: num(r.get("longitude")?)? })
        })
        .filter(|p| !p.name.is_empty())
        .collect()
}

/// Caelestia's weather place (shell.json's services.weatherLocation): "41.18,-8.69", or a town's name (searched)
pub enum Home {
    At(f64, f64),
    Named(String),
    Unset,
}
pub fn caelestia_home(shell_json: &str) -> Home {
    let s = serde_json::from_str::<Value>(shell_json)
        .ok()
        .and_then(|v| v.pointer("/services/weatherLocation").and_then(|l| l.as_str()).map(str::to_string))
        .unwrap_or_default();
    let s = s.trim();
    if let Some((a, b)) = s.split_once(',')
        && let (Ok(lat), Ok(lon)) = (a.trim().parse::<f64>(), b.trim().parse::<f64>())
    {
        return Home::At(lat, lon);
    }
    if s.is_empty() { Home::Unset } else { Home::Named(s.to_string()) }
}
/// Caelestia's units (shell.json's services.weatherUnits): Fahrenheit, or Celsius
pub fn caelestia_fahrenheit(shell_json: &str) -> bool {
    serde_json::from_str::<Value>(shell_json)
        .ok()
        .and_then(|v| v.pointer("/services/weatherUnits").and_then(|u| u.as_str()).map(|u| u.eq_ignore_ascii_case("fahrenheit")))
        .unwrap_or(false)
}

/// The places you added (the first, Caelestia's own, isn't kept here): a JSON list of {name, lat, lon}
pub fn parse_places(text: &str) -> Vec<Place> {
    serde_json::from_str::<Value>(text)
        .ok()
        .and_then(|v| v.as_array().cloned())
        .unwrap_or_default()
        .iter()
        .filter_map(|p| {
            Some(Place { name: p.get("name")?.as_str()?.to_string(), lat: num(p.get("lat")?)?, lon: num(p.get("lon")?)? })
        })
        .collect()
}
pub fn places_json(places: &[Place]) -> String {
    let list: Vec<Value> = places
        .iter()
        .map(|p| serde_json::json!({ "name": p.name, "lat": p.lat, "lon": p.lon }))
        .collect();
    serde_json::to_string_pretty(&list).unwrap_or_else(|_| "[]".into())
}

/// The WMO weather code's name, as Caelestia's dashboard names it
pub fn condition(code: i64) -> &'static str {
    match code {
        0 | 1 => "Clear",
        2 => "Partly cloudy",
        3 => "Overcast",
        45 | 48 => "Fog",
        51 | 53 | 55 => "Drizzle",
        56 | 57 => "Freezing drizzle",
        61 | 66 | 80 => "Light rain",
        63 | 81 => "Rain",
        65 | 67 | 82 => "Heavy rain",
        71 => "Light snow",
        73 | 77 => "Snow",
        75 => "Heavy snow",
        85 => "Light snow showers",
        86 => "Heavy snow showers",
        95 => "Thunderstorm",
        96 | 99 => "Thunderstorm with hail",
        _ => "Unknown",
    }
}

/// Caelestia's icon for it (Material Symbols Rounded), the night's for a clear or partly cloudy sky after dark
pub fn icon(code: i64, day: bool) -> &'static str {
    match code {
        0 | 1 if !day => "clear_night",
        2 if !day => "partly_cloudy_night",
        0 | 1 => "clear_day",
        2 => "partly_cloudy_day",
        3 => "cloud",
        45 | 48 => "foggy",
        51..=67 | 80..=82 => "rainy",
        71 | 73 | 77 | 85 => "cloudy_snowing",
        75 | 86 => "snowing_heavy",
        95..=99 => "thunderstorm",
        _ => "air",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ANSWER: &str = r#"{"current":{"time":"2026-12-22T11:45","temperature_2m":13.5,"apparent_temperature":11.1,
        "relative_humidity_2m":72,"wind_speed_10m":14.2,"weather_code":3,"is_day":1},
        "current_units":{"temperature_2m":"°C","wind_speed_10m":"km/h"},
        "hourly":{"time":["2026-12-22T10:00","2026-12-22T11:00","2026-12-22T12:00"],"temperature_2m":[13.0,13.4,14.1],
        "weather_code":[3,3,61],"precipitation_probability":[50,null,80],"is_day":[1,1,1]},
        "daily":{"time":["2026-12-22","2026-12-23"],"weather_code":[3,45],"temperature_2m_max":[15.3,14.3],
        "temperature_2m_min":[12.1,9.2],"sunrise":["2026-12-22T07:57","2026-12-23T07:57"],
        "sunset":["2026-12-22T17:09","2026-12-23T17:10"],"precipitation_probability_max":[93,null]}}"#;

    #[test]
    fn reads_a_forecast_from_this_hour_on() {
        let f = parse_forecast(ANSWER).unwrap();
        assert_eq!(f.now.temp, 13.5);
        assert!(f.now.day);
        assert_eq!(f.hours.len(), 2);
        assert_eq!(f.hours[0], Hour { time: "11:00".into(), temp: 13.4, code: 3, rain: 0, day: true });
        assert_eq!(f.days[1].rain, 0);
        assert_eq!(f.days[0].sunset, "17:09");
        assert_eq!(f.temp_unit, "°C");
        assert!(parse_forecast(r#"{"error":true,"reason":"x"}"#).is_none());
        assert!(parse_forecast("{\"current\":").is_none());
    }

    #[test]
    fn search_results_and_kept_places() {
        let s = r#"{"results":[{"name":"Porto","latitude":41.15,"longitude":-8.61,"admin1":"Porto","country":"Portugal"},
            {"name":"X"},{"name":"Lisboa","latitude":38.7,"longitude":-9.1,"country":"Portugal"}]}"#;
        let found = parse_search(s);
        assert_eq!(found.len(), 2);
        assert_eq!(found[0].name, "Porto, Portugal");
        assert_eq!(parse_places(&places_json(&found)), found);
        assert!(parse_search("{}").is_empty() && parse_places("nonsense").is_empty());
        assert!(search_url("São Paulo & co", "en").contains("name=S%C3%A3o%20Paulo%20%26%20co&"));
    }

    #[test]
    fn caelestias_place_and_units() {
        assert!(matches!(caelestia_home(r#"{"services":{"weatherLocation":"41.1821, -8.6891"}}"#), Home::At(a, b) if a == 41.1821 && b == -8.6891));
        assert!(matches!(caelestia_home(r#"{"services":{"weatherLocation":"Braga"}}"#), Home::Named(n) if n == "Braga"));
        assert!(matches!(caelestia_home("{}"), Home::Unset));
        assert!(caelestia_fahrenheit(r#"{"services":{"weatherUnits":"Fahrenheit"}}"#));
        assert!(!caelestia_fahrenheit(r#"{"services":{"weatherUnits":"Celsius"}}"#));
        assert_eq!(icon(0, false), "clear_night");
        assert_eq!(icon(63, true), "rainy");
    }
}
