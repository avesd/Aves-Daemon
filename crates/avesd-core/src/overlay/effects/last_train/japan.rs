use crate::overlay::frame::{Canvas, Ink::*, eased};
use std::f64::consts::PI;

fn flap(c: &mut Canvas, old: Option<char>, new: Option<char>, turn: f64, main: bool) {
    let (w, h, size) = if main {
        (17.2, 17.4, 12.)
    } else {
        (14.3, 15.8, 12.6)
    };
    let ink = if main { Brass } else { Ivory };
    c.round_rect(-w / 2., -h / 2., w, h, 1.6);
    c.fill(Slate, 1.);
    c.rect(-w / 2. + 0.6, 0., w - 1.2, h / 2. - 0.6);
    c.fill(Black, 0.18);

    if turn <= 0. || turn >= 1. {
        if let Some(ch) = if turn <= 0. { old } else { new } {
            c.glyph(ch, size, ink);
        }
    } else {
        let half = |c: &mut Canvas, ch, upper: bool, scale, moving| {
            c.save();
            c.scale(1., scale);
            c.rect(
                -w / 2. + 0.5,
                if upper { -h / 2. + 0.5 } else { 0. },
                w - 1.,
                h / 2. - 0.5,
            );
            c.clip();
            if moving {
                c.fill(Slate, 1.);
                c.fill(Black, (1. - scale) * 0.46 + if upper { 0. } else { 0.18 });
            }
            if let Some(ch) = ch {
                c.glyph(ch, size, ink);
            }
            c.restore();
        };
        half(c, new, true, 1., false);
        half(c, old, false, 1., false);

        // The leaf reaches the lower stop, then lifts a fraction before seating.
        let tilt = if turn < 0.80 {
            (PI * turn / 0.80).cos()
        } else {
            -1. + 0.11 * (PI * (turn - 0.80) / 0.20).sin()
        };
        if tilt.abs() > 0.02 {
            half(
                c,
                if tilt > 0. { old } else { new },
                tilt > 0.,
                tilt.abs(),
                true,
            );
        }
        let edge = -(h / 2. - 0.7) * tilt;
        c.line(
            (-w / 2. + 1., edge),
            (w / 2. - 1., edge),
            Silver,
            0.66 * (1. - tilt.abs()),
            0.8,
        );
    }
    c.round_rect(-w / 2., -h / 2., w, h, 1.6);
    c.stroke(
        if main { Brass } else { Silver },
        if main { 0.86 } else { 0.58 },
        0.75,
        false,
    );
    c.line((-w / 2. + 0.5, 0.), (w / 2. - 0.5, 0.), Black, 0.64, 0.65);
}

pub(super) fn board_name(destination: &str) -> &str {
    let full = destination.trim();
    // The Tokyo feed pairs local names with romanizations, e.g. "浅草 Asakusa".
    let japanese =
        |ch: char| matches!(ch, '々' | '\u{3040}'..='\u{30ff}' | '\u{3400}'..='\u{9fff}');
    let name = match full.split_once(char::is_whitespace) {
        Some((local, spelling))
            if local.chars().all(japanese) && !spelling.chars().any(japanese) =>
        {
            local
        }
        _ => full,
    };
    if name.chars().count() <= 4 { name } else { "" }
}

pub(super) fn icon(c: &mut Canvas, t: f64) {
    flap(c, Some('発'), Some('終'), eased(t, 1.10, 1.48), true);
}

pub(super) fn scenery(c: &mut Canvas, t: f64, variation: f64, destination: &str, local_time: &str) {
    const PITCH: f64 = 16.;
    let name_len = destination.chars().count();
    let time_x = 21. + name_len as f64 * PITCH + if name_len > 0 { 3.5 } else { 0. };
    let colon_x = time_x + 1.5 * PITCH + 2.25;
    let right = time_x + 3. * PITCH + 4.5 + 9.5;
    c.round_rect(11.5, -10.4, right - 11.5, 20.8, 2.2);
    c.fill(Slate, 1.);
    c.fill(Black, 0.55);
    c.stroke(Silver, 0.56, 0.75, true);

    let digits = local_time.chars().filter(char::is_ascii_digit);
    for (i, ch) in destination.chars().chain(digits).enumerate() {
        let x = if i < name_len {
            21. + i as f64 * PITCH
        } else {
            let digit = i - name_len;
            time_x + digit as f64 * PITCH + if digit >= 2 { 4.5 } else { 0. }
        };
        let start =
            1.36 + i as f64 * (0.064 + 0.006 * variation) + if i >= name_len { 0.09 } else { 0. };
        c.save();
        c.translate(x, 0.);
        flap(c, Some(ch), None, eased(t, start, start + 0.29), false);
        c.restore();
    }
    let colon = 1.
        - eased(
            t,
            1.45 + (name_len + 1) as f64 * 0.064,
            1.68 + (name_len + 1) as f64 * 0.064,
        );
    for y in [-2., 2.] {
        c.ellipse(colon_x - 0.65, y - 0.65, 1.3, 1.3);
        c.fill(Ivory, colon);
    }
}
