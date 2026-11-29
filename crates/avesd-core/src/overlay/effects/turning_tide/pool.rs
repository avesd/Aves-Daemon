use crate::overlay::{
    effects::illustration::{Moment, TextLineScene, unmasked},
    frame::{Canvas, Ink::*, eased, mix, oval},
};

pub(super) const ART: TextLineScene = TextLineScene {
    seconds: 5.,
    fields,
    mask: unmasked,
    scene,
    mark,
};

const SILL: f64 = 13.5;

fn sea(m: Moment) -> f64 {
    mix(22., 5., m.level())
}

fn fields(m: Moment) -> [f64; 3] {
    let depth = SILL - sea(m);
    let crossing = if m.rising { depth } else { -depth };
    [
        eased(m.p, 0.12, 0.24),
        eased(crossing, 0., 2.4),
        eased(crossing, 1.7, 4.1),
    ]
}

fn seabed(c: &mut Canvas, sill: f64, end: f64) {
    c.begin();
    c.mov(-4., 2.4);
    c.to(4., 9.3);
    c.to(11., 19.4);
    c.quad(sill - 12., 21.5, sill * 0.56, 30.);
    c.to(sill - 3., SILL);
    c.to(sill + 3., SILL);
    c.to(sill + 12., 21.);
    c.quad(end, 23.4, sill + (end - sill) * 0.50, 29.1);
}

fn water(c: &mut Canvas, left: f64, right: f64, y: f64, lap: f64, seaward: f64) {
    let span = right - left;
    let surface = |c: &mut Canvas| {
        c.begin();
        c.mov(left, y);
        c.quad(right, y, left + span * 0.48, y + lap);
    };
    surface(c);
    c.to(right, 30.);
    c.to(left, 30.);
    c.close();
    c.gradient(
        (seaward - 24., y),
        (seaward, y),
        &[(Sky, 0.16), (Sage, 0.09), (Sky, 0.)],
    );
    c.fill_gradient();
    surface(c);
    c.gradient(
        (seaward - 15., y),
        (seaward, y),
        &[(Sky, 0.93), (Sky, 0.72), (Sky, 0.06)],
    );
    c.stroke_gradient(1.14);
}

fn scene(c: &mut Canvas, m: Moment) {
    let p = m.p;
    let sill = m.line.joint;
    let end = m.line.end + 5.;
    let sea = sea(m);
    let depth = SILL - sea;
    let lap = 0.90 * (p * 15. + m.variation).sin();
    c.save();
    c.opacity(eased(p, 0., 0.12) * (1. - eased(p, 0.80, 0.98)));

    seabed(c, sill, end);
    c.quad(end - 24., 28., end - 9., 26.5);
    c.quad(sill + 2., 26.4, sill + 18., 30.8);
    c.quad(6., 28., sill * 0.54, 31.7);
    c.to(-4., 12.);
    c.close();
    c.gradient(
        (0., 12.),
        (0., 31.),
        &[(Slate, 0.98), (Slate, 0.58), (Slate, 0.)],
    );
    c.fill_gradient();
    seabed(c, sill, end);
    c.stroke(Silver, 0.85, 1.12, true);
    for (x, y) in [(sill * 0.52, 24.), (end - 14., 25.)] {
        oval(c, x, y, 1.65, 0.70, Brass, 0.72);
    }
    c.line(
        (sill - 2.6, SILL),
        (sill + 2.6, SILL),
        Brass,
        0.90 - 0.45 * eased(depth, 0., 3.),
        1.14,
    );

    c.save();
    seabed(c, sill, end);
    c.to(end, -9.);
    c.to(-4., -9.);
    c.close();
    c.clip();
    // Calm at the sill: both surfaces meet at exactly the same height and slope.
    if depth > 0. {
        water(c, -4., end, sea, lap * eased(depth, 0., 4.), end);
    } else {
        water(c, -4., sill, SILL, -0.38 * lap * eased(-depth, 0., 4.), end);
        water(c, sill, end, sea, lap * eased(-depth, 0., 4.), end);
    }
    let age = if m.rising {
        depth / 6.
    } else {
        1. - depth / 6.
    };
    if (0.0..1.).contains(&age) {
        let direction = if m.rising { -1. } else { 1. };
        let x = sill + direction * mix(-15., 18., age);
        let wake = (std::f64::consts::PI * age).sin();
        let y = sea + 0.25 * lap * eased(depth, 0., 4.);
        c.begin();
        c.mov(x - 4., y);
        c.quad(x + 4., y, x, y - 1.9 * wake);
        c.stroke(Ivory, 0.90 * wake, 1.22, true);
        oval(
            c,
            x - direction * 5.6,
            y + 0.76,
            0.85,
            0.56,
            Ivory,
            0.82 * wake,
        );
    }
    c.restore();
    c.restore();
}

fn mark(c: &mut Canvas, m: Moment) {
    let rock = |c: &mut Canvas| {
        c.begin();
        c.mov(-8.3, -3.5);
        c.quad(-1.5, 5.1, -7., 7.6);
        c.to(1.8, 0.);
        c.to(3.8, 0.);
        c.to(6., 5.3);
        c.to(8.5, 5.);
    };
    rock(c);
    c.stroke(Silver, 1., 1.45, true);
    c.save();
    rock(c);
    c.to(8.5, -7.);
    c.to(-8.3, -7.);
    c.close();
    c.clip();
    let y = (sea(m) - SILL) * 0.36;
    if y < 0. {
        c.line((-8.3, y), (8.5, y), Sky, 1., 1.45);
    } else {
        c.line((-8.3, 0.), (1.8, 0.), Sky, 1., 1.45);
        c.line((3.8, y), (8.5, y), Sky, 1., 1.28);
    }
    c.restore();
}
