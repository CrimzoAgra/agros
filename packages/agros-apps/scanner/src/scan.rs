//! SANE's scanimage, as the scanner app drives it: the scanners it finds (`-L`), a scanner's modes, resolutions and
//! sources (`-A`), and a scan's arguments (one page, or every page in the feeder).

/// `scanimage -L`: each scanner's name for -d, and what it is
pub fn devices(out: &str) -> Vec<(String, String)> {
    out.lines()
        .filter_map(|l| {
            let rest = l.trim().strip_prefix("device `")?;
            let (id, what) = rest.split_once("' is a ")?;
            Some((id.to_string(), what.trim().to_string()))
        })
        .collect()
}

#[derive(Debug, Default, PartialEq)]
pub struct Choice {
    pub values: Vec<String>,
    pub default: Option<String>,
}

#[derive(Debug, Default, PartialEq)]
pub struct Options {
    pub modes: Choice,
    pub resolutions: Choice,
    pub sources: Choice,
}

/// The resolutions offered when a scanner takes any in a range
const STANDARD_DPI: [u32; 6] = [75, 150, 200, 300, 600, 1200];

/// `scanimage -A`: "--mode Gray|Color [Gray]", "--resolution 75|150|300dpi [75]" or "--resolution 1..1200dpi (in
/// steps of 1) [50]", "--source Flatbed|Automatic Document Feeder [Flatbed]". A value can hold brackets of its own
/// ("24bit Color[Fast]"): the default's the last " [...]"
pub fn options(out: &str) -> Options {
    let mut o = Options::default();
    for l in out.lines() {
        let l = l.trim();
        let (key, rest) = match l.strip_prefix("--").and_then(|l| l.split_once(' ')) {
            Some(x) => x,
            None => continue,
        };
        let (values, default) = match rest.rfind(" [") {
            Some(i) if rest.ends_with(']') => (&rest[..i], Some(rest[i + 2..rest.len() - 1].to_string())),
            _ => (rest, None),
        };
        // (a range's "(in steps of 1)" off)
        let values = values.split(" (").next().unwrap_or(values);
        let list = |v: &str| v.split('|').map(|s| s.trim().to_string()).filter(|s| !s.is_empty()).collect::<Vec<_>>();
        match key {
            "mode" => o.modes = Choice { values: list(values), default },
            "source" => o.sources = Choice { values: list(values), default },
            "resolution" => {
                let v = values.trim_end_matches("dpi");
                let values = match v.split_once("..") {
                    Some((a, b)) => {
                        let (a, b) = (a.parse().unwrap_or(1), b.parse().unwrap_or(1200));
                        STANDARD_DPI.iter().filter(|d| (a..=b).contains(*d)).map(u32::to_string).collect()
                    }
                    None => list(v),
                };
                let default = default.map(|d| d.trim_end_matches("dpi").to_string());
                o.resolutions = Choice { values, default };
            }
            _ => {}
        }
    }
    o
}

/// A feeder, by its name: every page in it scanned
pub fn is_feeder(source: &str) -> bool {
    let s = source.to_lowercase();
    s.contains("feeder") || s.contains("adf") || s.contains("duplex")
}

/// Black and white kinds: kept as PNG (a JPEG smudges them)
pub fn is_lineart(mode: &str) -> bool {
    let m = mode.to_lowercase();
    ["lineart", "black", "halftone", "binary"].iter().any(|k| m.contains(k))
}

/// A scan's command: into `out` (one page), or, from a feeder, every page as `out`'s folder/page-N
pub fn scan_args(device: &str, mode: &str, dpi: &str, source: &str, dir: &str, n: usize) -> Vec<String> {
    let fmt = if is_lineart(mode) { "png" } else { "jpeg" };
    let ext = if fmt == "png" { "png" } else { "jpg" };
    let mut v = vec!["scanimage".into(), "-d".into(), device.into(), format!("--format={fmt}")];
    for (k, val) in [("--mode", mode), ("--resolution", dpi), ("--source", source)] {
        if !val.is_empty() {
            v.extend([k.into(), val.into()]);
        }
    }
    if is_feeder(source) {
        v.extend([format!("--batch={dir}/page-%03d.{ext}"), format!("--batch-start={n}")]);
    } else {
        v.extend(["-o".into(), format!("{dir}/page-{n:03}.{ext}")]);
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scanners_and_their_choices_are_read() {
        let l = "device `test:0' is a Noname frontend-tester virtual device\n\
                 device `airscan:e0:Canon MF' is a eSCL Canon MF ip=192.168.1.2\n";
        assert_eq!(devices(l)[1], ("airscan:e0:Canon MF".into(), "eSCL Canon MF ip=192.168.1.2".into()));
        let a = "  Scan Mode:\n    --mode Black & White|Gray[Error Diffusion]|24bit Color[Fast] [24bit Color[Fast]]\n\
                 \x20       Selects the scan mode.\n    --resolution 1..1200dpi (in steps of 1) [50]\n\
                 \x20   --source Flatbed|Automatic Document Feeder [Flatbed]\n";
        let o = options(a);
        assert_eq!(o.modes.values, ["Black & White", "Gray[Error Diffusion]", "24bit Color[Fast]"]);
        assert_eq!(o.modes.default.as_deref(), Some("24bit Color[Fast]"));
        assert_eq!(o.resolutions.values, ["75", "150", "200", "300", "600", "1200"]);
        assert_eq!(o.resolutions.default.as_deref(), Some("50"));
        assert_eq!(options("    --resolution 100|200|300dpi [200]\n").resolutions.values, ["100", "200", "300"]);
        assert!(is_feeder(&o.sources.values[1]) && is_lineart("Black & White"));
    }

    #[test]
    fn a_feeder_scans_every_page() {
        let one = scan_args("test:0", "Color", "300", "", "/r", 2);
        assert_eq!(one, ["scanimage", "-d", "test:0", "--format=jpeg", "--mode", "Color", "--resolution", "300", "-o", "/r/page-002.jpg"]);
        let all = scan_args("d", "Lineart", "", "ADF Front", "/r", 4);
        assert_eq!(&all[all.len() - 2..], ["--batch=/r/page-%03d.png", "--batch-start=4"]);
    }
}
