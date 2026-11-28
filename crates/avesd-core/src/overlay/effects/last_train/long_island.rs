use super::lettering;
use crate::overlay::frame::{Canvas, Ink::*, eased};

fn ticket(c: &mut Canvas, width: f64, height: f64, notch: f64) {
    let mid = height / 2.;
    c.begin();
    c.mov(2., 0.);
    c.to(width - 2., 0.);
    c.to(width, 2.);
    c.to(width, mid - notch);
    c.quad(width - notch, mid, width - notch, mid - notch);
    c.quad(width, mid + notch, width - notch, mid + notch);
    c.to(width, height - 2.);
    c.to(width - 2., height);
    c.to(2., height);
    c.to(0., height - 2.);
    c.to(0., 2.);
    c.close();
    c.fill(Brass, 1.);
    c.stroke(Ivory, 0.82, 0.7, false);
}

const CONTACT: f64 = 1.20;
const RELEASE: f64 = 1.38;
const EDGE: f64 = 96.;
const BITE: f64 = 3.2;

fn punched(t: f64) -> f64 {
    eased(t, CONTACT, CONTACT + 0.04)
}

pub(super) fn icon(c: &mut Canvas, t: f64) {
    c.rotate(-0.15);
    c.translate(-8.4, -5.7);
    ticket(c, 16.8, 11.4, 2.6 * punched(t));
    lettering(c, "NY", (5.1, 5.8), 6.3, 4.6, Slate);
}

pub(super) fn scenery(c: &mut Canvas, t: f64, time: &str) {
    let squeeze = eased(t, 0.84, CONTACT) * (1. - eased(t, RELEASE, 1.68));
    let pull = eased(t, 1.70, 2.40);
    let pivot = EDGE + 15. + 35. * eased(t, 1.76, 2.42);
    c.save();
    c.rect(12., -15., 117., 36.);
    c.clip();

    // The anvil is behind the stock. The moving die and rivet are in front.
    c.line((pivot - 15.9, 1.75), (pivot - 9., 2.2), Silver, 1., 2.3);
    c.line((pivot - 9., 2.2), (pivot, 0.), Silver, 1., 2.3);
    c.line((pivot, 0.), (pivot + 14., -2.2), Silver, 0.94, 2.6);

    let edge = EDGE - 10. * (1. - eased(t, 0.26, 0.70)) - 90. * pull;
    c.save();
    c.translate(edge, 0.);
    c.rotate(-0.028 * squeeze + 0.05 * pull);
    c.translate(-78., -9.8);
    ticket(c, 78., 19.6, BITE * punched(t));
    lettering(c, "NY", (9.6, 10.), 9., 6.2, Slate);
    c.line((4., 3.1), (20., 3.1), Slate, 0.65, 0.65);
    c.line((4., 16.5), (20., 16.5), Slate, 0.65, 0.65);
    for top in [1.4, 5.5, 9.6, 13.7, 17.8] {
        c.line((25., top), (25., top + 1.3), Slate, 0.72, 0.7);
    }
    lettering(c, time, (33.8, 10.), 10.4, 7.15, Slate);
    c.restore();

    if (CONTACT..2.10).contains(&t) {
        let fall = ((t - RELEASE) / (2.10 - RELEASE)).max(0.);
        let radius = BITE * punched(t);
        c.save();
        c.translate(EDGE + 3.7 * fall, 17. * fall * fall);
        c.rotate(-0.028 * squeeze - 1.65 * fall);
        c.begin();
        c.mov(0., -radius);
        c.quad(-radius, 0., -radius, -radius);
        c.quad(0., radius, -radius, radius);
        c.close();
        c.fill(Brass, 1. - eased(fall, 0.66, 1.));
        c.restore();
    }
    c.save();
    c.translate(pivot, 0.);
    c.rotate(0.36 * (1. - squeeze));
    c.line((-15.1, -1.0), (-8., -1.8), Ivory, 1., 2.1);
    c.line((-8., -1.8), (0., 0.), Ivory, 1., 2.1);
    c.line((0., 0.), (14., 1.2), Silver, 1., 2.8);
    c.round_rect(-16.4, -1.65, 2.6, 2.5, 0.45);
    c.fill(Ivory, 1.);
    c.restore();
    c.ellipse(pivot - 1.85, -1.85, 3.7, 3.7);
    c.fill(Slate, 1.);
    c.stroke(Silver, 1., 0.7, true);
    c.restore();
}
