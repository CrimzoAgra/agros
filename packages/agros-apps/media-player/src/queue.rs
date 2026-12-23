//! What plays next: the queue's order (shuffled or not), repeat's three ways, and times as players show them.

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Repeat {
    Off,
    All,
    One,
}

impl Repeat {
    pub fn next(self) -> Repeat {
        match self {
            Repeat::Off => Repeat::All,
            Repeat::All => Repeat::One,
            Repeat::One => Repeat::Off,
        }
    }
    /// MPRIS's LoopStatus
    pub fn mpris(self) -> &'static str {
        match self {
            Repeat::Off => "None",
            Repeat::All => "Playlist",
            Repeat::One => "Track",
        }
    }
    pub fn from_mpris(s: &str) -> Repeat {
        match s {
            "Playlist" => Repeat::All,
            "Track" => Repeat::One,
            _ => Repeat::Off,
        }
    }
}

/// The order the queue's items play in: 0..len, or shuffled with `at` first (the one playing stays where it is)
pub fn order(len: usize, shuffle: bool, at: Option<usize>, mut random: impl FnMut(usize) -> usize) -> Vec<usize> {
    let mut o: Vec<usize> = (0..len).collect();
    if shuffle {
        // (Fisher-Yates)
        for i in (1..len).rev() {
            o.swap(i, random(i + 1));
        }
        if let Some(p) = at.and_then(|a| o.iter().position(|&x| x == a)) {
            o.remove(p);
            o.insert(0, at.unwrap_or(0));
        }
    }
    o
}

/// The item after `at` in `order` (`step` 1) or before it (-1): None at an end without repeat; repeat one plays it
/// again only when a track ends by itself (`ended`), the buttons still move
pub fn step(order: &[usize], at: usize, step: isize, repeat: Repeat, ended: bool) -> Option<usize> {
    if ended && repeat == Repeat::One {
        return Some(at);
    }
    let i = order.iter().position(|&x| x == at)? as isize + step;
    let n = order.len() as isize;
    if (0..n).contains(&i) {
        Some(order[i as usize])
    } else if repeat != Repeat::Off && n > 0 {
        Some(order[i.rem_euclid(n) as usize])
    } else {
        None
    }
}

/// A time as players show it: 3:07, 1:02:03
pub fn clock(seconds: u64) -> String {
    let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60);
    if h > 0 { format!("{h}:{m:02}:{s:02}") } else { format!("{m}:{s:02}") }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn times_read_as_players_show_them() {
        assert_eq!(clock(0), "0:00");
        assert_eq!(clock(187), "3:07");
        assert_eq!(clock(3723), "1:02:03");
    }

    #[test]
    fn the_queue_ends_or_wraps_as_repeat_says() {
        let o = order(3, false, None, |_| 0);
        assert_eq!(o, [0, 1, 2]);
        assert_eq!(step(&o, 1, 1, Repeat::Off, true), Some(2));
        assert_eq!(step(&o, 2, 1, Repeat::Off, true), None);
        assert_eq!(step(&o, 2, 1, Repeat::All, true), Some(0));
        assert_eq!(step(&o, 0, -1, Repeat::All, false), Some(2));
        assert_eq!(step(&o, 0, -1, Repeat::Off, false), None);
        // (repeat one: the track again when it ends, the next one when asked for)
        assert_eq!(step(&o, 1, 1, Repeat::One, true), Some(1));
        assert_eq!(step(&o, 1, 1, Repeat::One, false), Some(2));
    }

    #[test]
    fn shuffling_keeps_every_item_once_and_the_playing_one_first() {
        let mut seed = 7usize;
        let o = order(10, true, Some(4), |n| {
            seed = seed.wrapping_mul(1103515245).wrapping_add(12345);
            seed % n
        });
        assert_eq!(o[0], 4);
        let mut s = o.clone();
        s.sort();
        assert_eq!(s, (0..10).collect::<Vec<_>>());
    }
}
