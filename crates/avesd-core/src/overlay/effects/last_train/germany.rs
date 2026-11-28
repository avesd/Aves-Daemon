use super::lettering;
use crate::overlay::frame::{Canvas, Ink::*, eased};

pub(super) fn icon(c: &mut Canvas) {
    for x in [-5., 5.] {
        c.line((x, -9.), (x, -5.8), Silver, 1., 1.);
    }
    c.round_rect(-8.5, -6., 17., 13.8, 1.3);
    c.fill(Slate, 1.);
    c.stroke(Ivory, 0.95, 1., true);
    lettering(c, "A", (0., 0.8), 11., 0., Ivory);
}

fn carriage(c: &mut Canvas, x: f64, cab: bool, door_gap: f64) {
    c.save();
    c.translate(x, 0.);
    for axle in [4.2, 18.2] {
        c.ellipse(axle - 1.45, 5.8, 2.9, 2.9);
        c.fill(Silver, 0.94);
    }
    if cab {
        c.begin();
        c.mov(0., -1.8);
        c.to(15., -1.8);
        c.quad(26.5, 3.7, 20., -1.8);
        c.quad(27.2, 6.6, 28., 5.6);
        c.to(0., 6.6);
        c.close();
    } else {
        c.round_rect(0., -1.8, 23.5, 8.4, 1.7);
    }
    c.fill(Ivory, 1.);
    c.line(
        (1.2, 4.35),
        (if cab { 24.8 } else { 22.3 }, 4.35),
        Brick,
        1.,
        1.1,
    );
    for window in [2.3, 7.1, 11.9] {
        c.round_rect(window, -0.5, 3.75, 2.6, 0.6);
        c.fill(Slate, 1.);
    }
    if cab {
        c.face(
            &[(17.1, -0.4), (19.4, 0.1), (23.4, 2.6), (17.1, 2.2)],
            Slate,
            1.,
            None,
        );
        c.line((24.4, 3.5), (26., 4.), Brass, 1., 0.9);
    } else {
        c.round_rect(17.3, -0.7, 4.25, 6.6, 0.55);
        c.fill(Silver, 1.);
        c.rect(19.4 - door_gap / 2., -0.5, door_gap, 6.3);
        c.fill(Slate, 1.);
    }
    c.restore();
}

pub(super) fn scenery(c: &mut Canvas, t: f64) {
    c.line((12., -3.5), (132., -3.5), Silver, 0.68, 0.75);
    for (edge, label) in [(45., "B"), (87., "C")] {
        c.line((edge, -11.), (edge, -3.5), Silver, 0.68, 0.75);
        lettering(c, label, (edge + 19., -8.4), 8.1, 0., Ivory);
    }
    c.line((12., 9.), (132., 9.), Silver, 0.83, 1.);

    // Doors close at the platform. The train is still accelerating as its tail exits.
    let door_gap = 0.48 + 2.45 * (1. - eased(t, 0.68, 1.02));
    let departure = ((t - 1.04) / 1.28).clamp(0., 1.);
    c.save();
    c.rect(12., -2.6, 120., 12.);
    c.clip();
    c.translate(124. * departure * departure, 0.);
    c.line((35., 4.), (70., 4.), Silver, 0.82, 1.5);
    for (x, cab) in [(15., false), (41., false), (67., true)] {
        carriage(c, x, cab, door_gap);
    }
    c.ellipse(15.3, 2.2, 1.8, 1.8);
    c.fill(Brick, 1.);
    c.restore();
}
