//! The crop frame's maths: which part of it the pointer took (a corner, a side, the inside), the frame dragged by it
//! (kept inside the picture, at a shape if one's picked), and the largest frame of a shape. In fractions of the
//! picture shown: [left, top, right, bottom].

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Handle {
    Move,
    N,
    S,
    E,
    W,
    NE,
    NW,
    SE,
    SW,
}

impl Handle {
    fn west(self) -> bool {
        matches!(self, Handle::W | Handle::NW | Handle::SW)
    }
    fn east(self) -> bool {
        matches!(self, Handle::E | Handle::NE | Handle::SE)
    }
    fn north(self) -> bool {
        matches!(self, Handle::N | Handle::NE | Handle::NW)
    }
    fn south(self) -> bool {
        matches!(self, Handle::S | Handle::SE | Handle::SW)
    }
}

/// The smallest frame: 3% of the picture each way
const MIN: f64 = 0.03;

/// What's under the pointer at (`x`, `y`), the frame drawn at `r` (in the same pixels); `grab` pixels round its edges
pub fn hit(r: [f64; 4], x: f64, y: f64, grab: f64) -> Option<Handle> {
    let [x0, y0, x1, y1] = r;
    let near = |a: f64, b: f64| (a - b).abs() <= grab;
    let within_x = x >= x0 - grab && x <= x1 + grab;
    let within_y = y >= y0 - grab && y <= y1 + grab;
    if !(within_x && within_y) {
        return None;
    }
    let (w, e, n, s) = (near(x, x0), near(x, x1), near(y, y0), near(y, y1));
    Some(match (n, s, w, e) {
        (true, _, true, _) => Handle::NW,
        (true, _, _, true) => Handle::NE,
        (_, true, true, _) => Handle::SW,
        (_, true, _, true) => Handle::SE,
        (true, ..) => Handle::N,
        (_, true, ..) => Handle::S,
        (.., true, _) => Handle::W,
        (.., true) => Handle::E,
        _ => Handle::Move,
    })
}

/// The frame `r` as `h` dragged by (`dx`, `dy`); `aspect`: its width over its height (in these fractions) kept. A
/// drag that would take it past the picture's edge stops there
pub fn drag(r: [f64; 4], h: Handle, dx: f64, dy: f64, aspect: Option<f64>) -> [f64; 4] {
    let [mut x0, mut y0, mut x1, mut y1] = r;
    if h == Handle::Move {
        let (w, ht) = (x1 - x0, y1 - y0);
        x0 = (x0 + dx).clamp(0.0, 1.0 - w);
        y0 = (y0 + dy).clamp(0.0, 1.0 - ht);
        return [x0, y0, x0 + w, y0 + ht];
    }
    if h.west() {
        x0 = (x0 + dx).clamp(0.0, x1 - MIN);
    }
    if h.east() {
        x1 = (x1 + dx).clamp(x0 + MIN, 1.0);
    }
    if h.north() {
        y0 = (y0 + dy).clamp(0.0, y1 - MIN);
    }
    if h.south() {
        y1 = (y1 + dy).clamp(y0 + MIN, 1.0);
    }
    if let Some(a) = aspect {
        if matches!(h, Handle::N | Handle::S) {
            // (a top or bottom: the width follows, round the middle)
            let (w, cx) = ((y1 - y0) * a, (x0 + x1) / 2.0);
            x0 = cx - w / 2.0;
            x1 = cx + w / 2.0;
        } else {
            let ht = (x1 - x0) / a;
            if h.north() {
                y0 = y1 - ht;
            } else if h.south() {
                y1 = y0 + ht;
            } else {
                let cy = (y0 + y1) / 2.0;
                y0 = cy - ht / 2.0;
                y1 = cy + ht / 2.0;
            }
        }
        let eps = 1e-9;
        if x0 < -eps || y0 < -eps || x1 > 1.0 + eps || y1 > 1.0 + eps || x1 - x0 < MIN - eps || y1 - y0 < MIN - eps {
            return r;
        }
    }
    [x0.max(0.0), y0.max(0.0), x1.min(1.0), y1.min(1.0)]
}

/// The largest frame of `aspect` (width over height, in fractions) in the middle
pub fn fit(aspect: f64) -> [f64; 4] {
    let (w, h) = if aspect >= 1.0 { (1.0, 1.0 / aspect) } else { (aspect, 1.0) };
    let (w, h) = if h > 1.0 { (w / h, 1.0) } else if w > 1.0 { (1.0, h / w) } else { (w, h) };
    [(1.0 - w) / 2.0, (1.0 - h) / 2.0, (1.0 + w) / 2.0, (1.0 + h) / 2.0]
}

#[cfg(test)]
mod tests {
    use super::*;

    fn close(a: [f64; 4], b: [f64; 4]) -> bool {
        a.iter().zip(b).all(|(x, y)| (x - y).abs() < 1e-9)
    }

    #[test]
    fn the_pointer_takes_corners_sides_or_the_inside() {
        let r = [100.0, 100.0, 300.0, 200.0];
        assert_eq!(hit(r, 102.0, 98.0, 12.0), Some(Handle::NW));
        assert_eq!(hit(r, 300.0, 205.0, 12.0), Some(Handle::SE));
        assert_eq!(hit(r, 200.0, 101.0, 12.0), Some(Handle::N));
        assert_eq!(hit(r, 295.0, 150.0, 12.0), Some(Handle::E));
        assert_eq!(hit(r, 200.0, 150.0, 12.0), Some(Handle::Move));
        assert_eq!(hit(r, 50.0, 150.0, 12.0), None);
    }

    #[test]
    fn a_drag_stays_in_the_picture_and_keeps_its_shape() {
        let full = [0.0, 0.0, 1.0, 1.0];
        assert!(close(drag(full, Handle::SE, -0.5, -0.25, None), [0.0, 0.0, 0.5, 0.75]));
        assert!(close(drag([0.2, 0.2, 0.6, 0.6], Handle::Move, 0.9, -0.9, None), [0.6, 0.0, 1.0, 0.4]));
        assert!(close(drag(full, Handle::W, 2.0, 0.0, None), [0.97, 0.0, 1.0, 1.0]));
        // (square: the corner dragged in, the height follows the width)
        let sq = drag(full, Handle::SE, -0.5, 0.0, Some(1.0));
        assert!(close(sq, [0.0, 0.0, 0.5, 0.5]), "{sq:?}");
        // (past the edge with a shape kept: not moved)
        assert_eq!(drag([0.0, 0.0, 0.5, 0.5], Handle::E, 0.6, 0.0, Some(1.0)), [0.0, 0.0, 0.5, 0.5]);
    }

    #[test]
    fn the_largest_frame_of_a_shape() {
        assert!(close(fit(2.0), [0.0, 0.25, 1.0, 0.75]));
        assert!(close(fit(0.5), [0.25, 0.0, 0.75, 1.0]));
        assert!(close(fit(1.0), [0.0, 0.0, 1.0, 1.0]));
    }
}
