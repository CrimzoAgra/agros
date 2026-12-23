//! udisks2's objects (GetManagedObjects) read into what the Disks window shows: the disks (drives; disks udisks has no
//! drive for, as this PC's NVMe; disk images set up as loop devices), and each disk's volumes in order, the free space
//! between them too.

use gtk::glib::{self, Variant};
use std::collections::HashMap;

/// An object's interfaces ("Drive", "Block"... without org.freedesktop.UDisks2.), each its properties
pub type Ifaces = HashMap<String, HashMap<String, Variant>>;
/// Every object, by path
pub type Objects = HashMap<String, Ifaces>;

const PREFIX: &str = "org.freedesktop.UDisks2.";
const MIB: u64 = 1 << 20;

/// GetManagedObjects' answer, (a{oa{sa{sv}}})
pub fn read(reply: &Variant) -> Objects {
    let mut objs = Objects::new();
    let all = reply.child_value(0);
    for o in all.iter() {
        let path = o.child_value(0).str().unwrap_or_default().to_string();
        let mut ifaces = Ifaces::new();
        for i in o.child_value(1).iter() {
            let name = i.child_value(0).str().unwrap_or_default().trim_start_matches(PREFIX).to_string();
            let props = i.child_value(1).iter().map(|p| (p.child_value(0).str().unwrap_or_default().to_string(), p.child_value(1).as_variant().unwrap_or(p.child_value(1)))).collect();
            ifaces.insert(name, props);
        }
        objs.insert(path, ifaces);
    }
    objs
}

fn prop<'a>(o: &'a Objects, path: &str, iface: &str, name: &str) -> Option<&'a Variant> {
    o.get(path)?.get(iface)?.get(name)
}
fn s(o: &Objects, path: &str, iface: &str, name: &str) -> String {
    prop(o, path, iface, name).and_then(|v| v.str().map(str::to_string)).unwrap_or_default()
}
fn t(o: &Objects, path: &str, iface: &str, name: &str) -> u64 {
    prop(o, path, iface, name).and_then(|v| v.get::<u64>()).unwrap_or(0)
}
fn b(o: &Objects, path: &str, iface: &str, name: &str) -> bool {
    prop(o, path, iface, name).and_then(|v| v.get::<bool>()).unwrap_or(false)
}
/// A byte string (ay, NUL-ended) as text
fn bytes(v: &Variant) -> String {
    let b: Vec<u8> = v.fixed_array::<u8>().map(|b| b.to_vec()).unwrap_or_default();
    String::from_utf8_lossy(b.strip_suffix(&[0]).unwrap_or(&b)).into_owned()
}
fn has(o: &Objects, path: &str, iface: &str) -> bool {
    o.get(path).is_some_and(|i| i.contains_key(iface))
}

#[derive(Debug, Clone, PartialEq)]
pub struct Disk {
    /// The drive's object (none: a disk udisks has no drive for, or a disk image)
    pub drive: Option<String>,
    /// Its whole block device (none: a card reader with no card)
    pub block: Option<String>,
    pub name: String,
    pub sub: String,
    pub size: u64,
    pub icon: &'static str,
    pub eject: bool,
    pub power_off: bool,
    /// What its own check says (SMART): None if it can't say
    pub health: Option<String>,
    /// A disk image: its loop device can be detached
    pub image: bool,
}

/// Every disk: drives first (by name), then other disks and images
pub fn disks(o: &Objects) -> Vec<Disk> {
    let mut v = Vec::new();
    let blocks: Vec<&String> = o.keys().filter(|p| has(o, p, "Block") && !has(o, p, "Partition")).collect();
    let whole = |drive: &str| {
        blocks.iter().find(|p| s(o, p, "Block", "Drive") == drive && s(o, p, "Block", "CryptoBackingDevice") == "/").map(|p| p.to_string())
    };
    let mut drives: Vec<&String> = o.keys().filter(|p| has(o, p, "Drive")).collect();
    drives.sort();
    for d in drives {
        let block = whole(d);
        if block.is_none() && !b(o, d, "Drive", "MediaRemovable") {
            continue;
        }
        let name = [s(o, d, "Drive", "Vendor"), s(o, d, "Drive", "Model")].iter().filter(|x| !x.is_empty()).cloned().collect::<Vec<_>>().join(" ");
        let size = t(o, d, "Drive", "Size");
        let usb = s(o, d, "Drive", "ConnectionBus") == "usb";
        let icon = if b(o, d, "Drive", "Optical") { "album" } else if usb || b(o, d, "Drive", "Removable") { "usb" } else { "hard_drive" };
        let serial = s(o, d, "Drive", "Serial");
        let sub = if block.is_none() { "No media".to_string() } else { [agros_theme::ui::size(size), serial].iter().filter(|x| !x.is_empty()).cloned().collect::<Vec<_>>().join(" · ") };
        v.push(Disk {
            drive: Some(d.clone()),
            block,
            name: if name.is_empty() { "Disk".into() } else { name },
            sub,
            size,
            icon,
            eject: b(o, d, "Drive", "Ejectable"),
            power_off: b(o, d, "Drive", "CanPowerOff"),
            health: health(o, d),
            image: false,
        });
    }
    // (disks with no drive, and disk images: hidden ones, zram, and the insides of an unlocked disk left out)
    let mut rest: Vec<&&String> = blocks
        .iter()
        .filter(|p| s(o, p, "Block", "Drive") == "/" && !b(o, p, "Block", "HintIgnore") && t(o, p, "Block", "Size") > 0)
        .filter(|p| s(o, p, "Block", "CryptoBackingDevice") == "/")
        .collect();
    rest.sort();
    for p in rest {
        let dev = bytes(prop(o, p, "Block", "Device").unwrap_or(&Variant::from_none(glib::VariantTy::BYTE_STRING)));
        let size = t(o, p, "Block", "Size");
        let image = has(o, p, "Loop");
        let (name, icon) = if image {
            let f = prop(o, p, "Loop", "BackingFile").map(bytes).unwrap_or_default();
            (f.rsplit('/').next().unwrap_or(&f).to_string(), "save")
        } else {
            (dev.clone(), "hard_drive")
        };
        v.push(Disk { drive: None, block: Some(p.to_string()), name, sub: format!("{} · {dev}", agros_theme::ui::size(size)), size, icon, eject: false, power_off: false, health: None, image });
    }
    v
}

/// A drive's own check: ATA's SMART, NVMe's critical warnings; its temperature with it
fn health(o: &Objects, d: &str) -> Option<String> {
    let c = |k: f64| if k > 0.0 { format!(", {:.0} °C", k - 273.15) } else { String::new() };
    if b(o, d, "Drive.Ata", "SmartSupported") && b(o, d, "Drive.Ata", "SmartEnabled") {
        let k = prop(o, d, "Drive.Ata", "SmartTemperature").and_then(|v| v.get::<f64>()).unwrap_or(0.0);
        return Some(if b(o, d, "Drive.Ata", "SmartFailing") { "Failing: copy what's on it elsewhere now".into() } else { format!("Healthy{}", c(k)) });
    }
    if has(o, d, "NVMe.Controller") {
        let warn: Vec<String> = prop(o, d, "NVMe.Controller", "SmartCriticalWarning").and_then(|v| v.get::<Vec<String>>()).unwrap_or_default();
        let k = prop(o, d, "NVMe.Controller", "SmartTemperature").and_then(|v| v.get::<u16>()).unwrap_or(0) as f64;
        if prop(o, d, "NVMe.Controller", "SmartUpdated").and_then(|v| v.get::<u64>()).unwrap_or(0) == 0 {
            return None;
        }
        return Some(if warn.is_empty() { format!("Healthy{}", c(k)) } else { format!("Warning: {}", warn.join(", ")) });
    }
    None
}

#[derive(Debug, Clone, PartialEq)]
pub enum Kind {
    /// A partition (its number; an extended one holds others)
    Partition { number: u32, container: bool },
    /// The disk itself (no partition table: a filesystem on all of it, or nothing)
    Whole,
    /// Space no partition uses
    Free,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Vol {
    /// Its block device (Free: the disk's)
    pub block: String,
    pub kind: Kind,
    pub offset: u64,
    pub size: u64,
    pub label: String,
    /// Its filesystem ("ext4", "crypto_LUKS"...)
    pub fs: String,
    /// Locked (None) or unlocked (its unlocked block) when it's encrypted
    pub crypt: Option<Option<String>>,
    /// The block whose filesystem is mounted (itself, or its unlocked block)
    pub fs_block: String,
    /// Has a filesystem udisks can mount
    pub mountable: bool,
    pub mounts: Vec<String>,
}

impl Vol {
    pub fn name(&self) -> String {
        match (&self.kind, self.label.is_empty()) {
            (Kind::Free, _) => "Free space".into(),
            (_, false) => self.label.clone(),
            (Kind::Partition { number, container: true }, _) => format!("Extended partition {number}"),
            (Kind::Partition { number, .. }, _) => format!("Partition {number}"),
            (Kind::Whole, _) => if self.fs.is_empty() { "Empty".into() } else { "Filesystem".into() },
        }
    }
}

fn vol(o: &Objects, p: &str, kind: Kind) -> Vol {
    let clear = o.keys().find(|c| s(o, c, "Block", "CryptoBackingDevice") == p).cloned();
    let crypt = has(o, p, "Encrypted").then(|| clear.clone());
    let fs_block = clear.unwrap_or_else(|| p.to_string());
    let mounts = prop(o, &fs_block, "Filesystem", "MountPoints").map(|v| v.iter().map(|m| bytes(&m)).collect()).unwrap_or_default();
    let label = [s(o, &fs_block, "Block", "IdLabel"), s(o, p, "Block", "IdLabel"), s(o, p, "Partition", "Name")].into_iter().find(|l| !l.is_empty()).unwrap_or_default();
    let fs = if fs_block != p { s(o, &fs_block, "Block", "IdType") } else { s(o, p, "Block", "IdType") };
    Vol {
        block: p.to_string(),
        kind,
        offset: t(o, p, "Partition", "Offset"),
        size: t(o, p, "Block", "Size"),
        label,
        fs,
        crypt,
        mountable: has(o, &fs_block, "Filesystem"),
        fs_block,
        mounts,
    }
}

/// A disk's volumes in order, free space between them (more than 4 MiB: less is alignment)
pub fn volumes(o: &Objects, disk: &str) -> Vec<Vol> {
    if !has(o, disk, "PartitionTable") {
        return vec![vol(o, disk, Kind::Whole)];
    }
    let mut parts: Vec<Vol> = o
        .keys()
        .filter(|p| s(o, p, "Partition", "Table") == disk)
        .map(|p| vol(o, p, Kind::Partition { number: t32(o, p), container: b(o, p, "Partition", "IsContainer") }))
        .collect();
    parts.sort_by_key(|v| v.offset);
    let size = t(o, disk, "Block", "Size");
    let mut out = Vec::new();
    // (GPT's and MBR's own first MiB, and GPT's backup at the end)
    let mut at = MIB;
    let free = |from: u64, to: u64| Vol { block: disk.to_string(), kind: Kind::Free, offset: from, size: to - from, label: String::new(), fs: String::new(), crypt: None, fs_block: String::new(), mountable: false, mounts: Vec::new() };
    for p in parts {
        // (an extended partition's logical ones are inside it: not free space)
        let inside = b(o, &p.block, "Partition", "IsContained");
        if !inside {
            if p.offset > at + 4 * MIB {
                out.push(free(at, p.offset));
            }
            at = at.max(p.offset + p.size);
        }
        out.push(p);
    }
    let end = size.saturating_sub(MIB);
    if end > at + 4 * MIB {
        out.push(free(at, end));
    }
    out
}

fn t32(o: &Objects, p: &str) -> u32 {
    prop(o, p, "Partition", "Number").and_then(|v| v.get::<u32>()).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use glib::{prelude::*, variant::ObjectPath};

    fn obj(ifaces: &[(&str, Vec<(&str, Variant)>)]) -> HashMap<String, HashMap<String, Variant>> {
        ifaces.iter().map(|(i, p)| (format!("{PREFIX}{i}"), p.iter().map(|(k, v)| (k.to_string(), v.clone())).collect())).collect()
    }
    fn o(p: &str) -> Variant {
        ObjectPath::try_from(p.to_string()).unwrap().to_variant()
    }
    fn ay(s: &str) -> Variant {
        let mut b = s.as_bytes().to_vec();
        b.push(0);
        Variant::array_from_fixed_array(&b)
    }

    #[test]
    fn disks_their_volumes_and_the_space_between() {
        let g = 1u64 << 30;
        let drive = "/org/freedesktop/UDisks2/drives/USB_Stick";
        let sdb = "/org/freedesktop/UDisks2/block_devices/sdb";
        let mut m: HashMap<ObjectPath, HashMap<String, HashMap<String, Variant>>> = HashMap::new();
        let mut put = |p: &str, v| {
            m.insert(ObjectPath::try_from(p.to_string()).unwrap(), v);
        };
        put(drive, obj(&[("Drive", vec![("Vendor", "Kingston".to_variant()), ("Model", "DataTraveler".to_variant()), ("Size", (16 * g).to_variant()),
            ("ConnectionBus", "usb".to_variant()), ("Ejectable", true.to_variant()), ("Serial", "".to_variant())])]));
        put(sdb, obj(&[("Block", vec![("Drive", o(drive)), ("Size", (16 * g).to_variant()), ("CryptoBackingDevice", o("/")), ("Device", ay("/dev/sdb"))]),
            ("PartitionTable", vec![("Type", "gpt".to_variant())])]));
        put("/org/freedesktop/UDisks2/block_devices/sdb1", obj(&[
            ("Block", vec![("Drive", o(drive)), ("Size", (4 * g).to_variant()), ("IdType", "exfat".to_variant()), ("IdLabel", "STICK".to_variant()), ("CryptoBackingDevice", o("/"))]),
            ("Partition", vec![("Table", o(sdb)), ("Offset", MIB.to_variant()), ("Number", 1u32.to_variant())]),
            ("Filesystem", vec![("MountPoints", Variant::array_from_iter_with_type(glib::VariantTy::BYTE_STRING, [ay("/run/media/u/STICK")]))])]));
        put("/org/freedesktop/UDisks2/block_devices/sdb2", obj(&[
            ("Block", vec![("Drive", o(drive)), ("Size", (8 * g).to_variant()), ("IdType", "crypto_LUKS".to_variant()), ("CryptoBackingDevice", o("/"))]),
            ("Partition", vec![("Table", o(sdb)), ("Offset", (6 * g).to_variant()), ("Number", 2u32.to_variant())]),
            ("Encrypted", vec![])]));
        put("/org/freedesktop/UDisks2/block_devices/zram0", obj(&[("Block", vec![("Drive", o("/")), ("Size", g.to_variant()), ("HintIgnore", true.to_variant())])]));
        put("/org/freedesktop/UDisks2/block_devices/nvme0n1", obj(&[("Block", vec![("Drive", o("/")), ("Size", (900 * g).to_variant()), ("CryptoBackingDevice", o("/")), ("Device", ay("/dev/nvme0n1"))])]));
        let objs = read(&(m,).to_variant());

        let d = disks(&objs);
        assert_eq!(d.iter().map(|d| d.name.as_str()).collect::<Vec<_>>(), ["Kingston DataTraveler", "/dev/nvme0n1"]);
        assert_eq!((d[0].icon, d[0].eject, d[0].block.as_deref()), ("usb", true, Some(sdb)));
        let v = volumes(&objs, sdb);
        let kinds: Vec<(String, u64)> = v.iter().map(|v| (v.name(), v.size / MIB)).collect();
        assert_eq!(kinds, [("STICK".into(), 4096), ("Free space".into(), 2047), ("Partition 2".into(), 8192), ("Free space".into(), 2047)]);
        assert_eq!(v[0].mounts, ["/run/media/u/STICK"]);
        assert!(v[0].mountable && v[2].crypt == Some(None) && !v[2].mountable);
        assert_eq!(volumes(&objs, "/org/freedesktop/UDisks2/block_devices/nvme0n1")[0].name(), "Empty");
    }
}
