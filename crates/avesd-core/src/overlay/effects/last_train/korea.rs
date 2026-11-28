use super::lettering;
use crate::overlay::frame::{Canvas, Ink::*, eased};

const DIGITS: [[u8; 5]; 10] = [
    [7, 5, 5, 5, 7],
    [2, 6, 2, 2, 7],
    [7, 1, 7, 4, 7],
    [7, 1, 7, 1, 7],
    [5, 5, 7, 1, 1],
    [7, 4, 7, 1, 7],
    [7, 4, 7, 5, 7],
    [7, 1, 2, 2, 2],
    [7, 5, 7, 5, 7],
    [7, 5, 7, 1, 7],
];

pub(super) fn icon(c: &mut Canvas, t: f64) {
    c.round_rect(-9., -7.7, 18., 15.4, 1.8);
    c.fill(Slate, 1.);
    c.stroke(Silver, 0.86, 0.8, true);
    lettering(c, "막차", (-4.1, -1.1), 8.5, 8.2, Brass);
    for (x, glow) in [
        (-3.4, 1.),
        (0., 1. - eased(t, 1.92, 2.14)),
        (3.4, 1. - eased(t, 1.56, 1.78)),
    ] {
        c.ellipse(x - 0.65, 4., 1.3, 1.3);
        c.fill(Brass, 0.16 + 0.84 * glow);
    }
}

pub(super) fn scenery(c: &mut Canvas, t: f64, time: &str) {
    c.round_rect(13., -10.7, 94., 21.4, 2.2);
    c.fill(Slate, 1.);
    c.stroke(Silver, 0.84, 0.8, true);
    lettering(c, "출발", (21., 0.), 8.7, 8.6, Ivory);
    c.round_rect(38., -8.5, 65.5, 17., 1.1);
    c.fill(Black, 0.53);

    const PITCH: f64 = 3.1;
    let mut column = 0;
    for ch in time.chars() {
        let (cells, width) = match ch.to_digit(10) {
            Some(digit) => (&DIGITS[digit as usize], 3),
            None => (&[0, 4, 0, 4, 0], 1),
        };
        for i in 0..width {
            let x = 43. + (column + i) as f64 * PITCH;
            let cutoff = 1.22 + (column + i) as f64 * 0.038;
            let light = 1. - eased(t, cutoff, cutoff + 0.09);
            let afterglow = 1. - eased(t, cutoff + 0.06, cutoff + 0.28);
            for (row, mask) in cells.iter().enumerate() {
                c.ellipse(x - 1.04, (row as f64 - 2.) * PITCH - 1.04, 2.08, 2.08);
                if mask & (4 >> i) != 0 {
                    c.fill(Brass, 0.10 + 0.20 * afterglow + 0.70 * light);
                } else {
                    c.fill(Brass, 0.10);
                }
            }
        }
        column += width + 1;
    }
}
