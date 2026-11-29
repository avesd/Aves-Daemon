use crate::overlay::{
    effects::illustration::{Moment, TextLineScene, bead, captions, ring, unmasked},
    frame::{Canvas, Ink::*, eased, mix, oval},
};

pub(super) const ART: TextLineScene = TextLineScene {
    seconds: 3.35,
    fields,
    mask: unmasked,
    scene,
    mark,
};
fn canopy(c: &mut Canvas, flex: f64) {
    c.line((0., -18. + flex), (0., 17.), Brass, 1., 1.75);
    c.begin();
    c.mov(0., 16.5);
    c.quad(-7., 16.6, -3.1, 24.);
    c.stroke(Brass, 1., 2., true);
    c.begin();
    c.mov(-28., 1. + flex);
    c.quad(28., 1. + flex, 0., -35. + flex);
    c.quad(9., 3. + flex, 17., -4. + flex);
    c.quad(-9., 3. + flex, 0., -3. + flex);
    c.quad(-28., 1. + flex, -17., -4. + flex);
    c.close();
    c.gradient(
        (0., -18. + flex),
        (0., 3. + flex),
        &[(Coral, 1.), (Brick, 1.)],
    );
    c.fill_gradient();
    c.stroke(Ivory, 0.93, 1.45, true);
    for side in [-1., 1.] {
        c.begin();
        c.mov(0., -16.7 + flex);
        c.quad(9. * side, 2.5 + flex, 8. * side, -10. + flex);
        c.stroke(Brass, 0.95, 1., true);
    }
    c.begin();
    c.mov(-21., -5. + flex);
    c.quad(-11., -13.3 + flex, -17., -10.8 + flex);
    c.stroke(Ivory, 0.75, 1.15, true);
    oval(c, 0., -17.8 + flex, 1.3, 1.55, Brass, 1.);
}

const IMPACT: f64 = 0.22;
const FIRST: f64 = 0.455;
const SECOND: f64 = 0.665;
const EDGE: f64 = 0.813;
const LAND: f64 = 0.913;

fn fields(m: Moment) -> [f64; 3] {
    captions(m.p, [IMPACT, FIRST, SECOND], 0.095)
}

fn arc(t: f64, a: (f64, f64), b: (f64, f64), height: f64) -> (f64, f64) {
    (
        mix(a.0, b.0, t),
        mix(a.1, b.1, t) - 4. * height * t * (1. - t),
    )
}

// end points are contact positions. Scaling about the bottom keeps the bead on its surface.
fn moving_drop(c: &mut Canvas, at: (f64, f64), radius: f64, squash: f64, stretch: f64) {
    c.save();
    c.translate(at.0, at.1);
    c.scale(1. + 0.24 * squash, 1. - 0.37 * squash);
    bead(c, 0., -0.89 * radius, radius, stretch);
    c.restore();
}

fn scene(c: &mut Canvas, m: Moment) {
    let p = m.p;
    let joint = m.line.joint;
    let end = m.line.end;
    let crown_x = 16.8 + 1.4 * m.variation;
    let shoulder = (
        0.32 * crown_x,
        0.36 * (-17. + 18. * (crown_x / 28.).powi(2)),
    );
    let place = (mix(18., joint - 7., 0.72), -7.7);
    let forecast = (mix(joint, m.line.time, 0.55), -5.8);
    let edge = (end + 1.4, -5.8);
    let landing = (end + 13., 13.);
    if p < IMPACT {
        let u = p / IMPACT;
        moving_drop(
            c,
            (
                mix(-5. + m.variation, shoulder.0, u),
                mix(-35., shoulder.1, u * u),
            ),
            2.12,
            eased(u, 0.94, 1.),
            1.68 + 0.20 * u,
        );
    }
    for (a, b, height, start, finish, r0, r1) in [
        (
            shoulder,
            place,
            14.8 + m.variation,
            IMPACT,
            FIRST,
            2.12,
            1.78,
        ),
        (
            place,
            forecast,
            10.6 + 0.7 * m.variation,
            FIRST,
            SECOND,
            1.78,
            1.46,
        ),
        (forecast, edge, 5.1, SECOND, EDGE, 1.46, 1.17),
    ] {
        if (start..finish).contains(&p) {
            let u = (p - start) / (finish - start);
            let at = arc(u, a, b, height);
            let tail = arc((u - 0.085).max(0.), a, b, height);
            let air = eased(u, 0., 0.16) * (1. - eased(u, 0.81, 1.));
            c.line(
                (tail.0, tail.1 - r0),
                (at.0, at.1 - r1),
                Sky,
                0.42 * air,
                0.88,
            );
            let contact = 1. - eased(u, 0., 0.12) + eased(u, 0.93, 1.);
            moving_drop(c, at, mix(r0, r1, u), contact, 1.28);
        }
    }
    if (EDGE..LAND).contains(&p) {
        let u = (p - EDGE) / (LAND - EDGE);
        moving_drop(
            c,
            (mix(edge.0, landing.0, u), mix(edge.1, landing.1, u * u)),
            1.17,
            1. - eased(u, 0., 0.16) + eased(u, 0.94, 1.),
            1.3 + 0.28 * u,
        );
    }

    for (delay, dx, height) in [(0., -4.3, 4.), (0.009, 6.2, 2.8)] {
        let u = (p - IMPACT - delay) / 0.085;
        if (0.0..1.).contains(&u) {
            let at = arc(u, shoulder, (shoulder.0 + dx, shoulder.1 + 0.7), height);
            oval(
                c,
                at.0,
                at.1 - 0.5,
                0.74,
                0.62,
                Ivory,
                (1. - u) * eased(u, 0., 0.12),
            );
        }
    }
    for (at, hit) in [(place, FIRST), (forecast, SECOND)] {
        let age = (p - hit) / 0.115;
        if (0.0..1.).contains(&age) {
            let spread = 1.6 + 4.5 * eased(age, 0., 1.);
            c.begin();
            c.mov(at.0 - spread, at.1 + 0.15);
            c.quad(at.0 + spread, at.1 + 0.15, at.0, at.1 + age);
            c.stroke(Sky, 0.84 * (1. - age), 0.9, true);
        }
    }
    ring(c, landing.0, landing.1, 5.5, (p - LAND) / (1. - LAND));
}

fn mark(c: &mut Canvas, m: Moment) {
    let recoil = eased(m.p, IMPACT, 0.252) * (1. - eased(m.p, 0.252, 0.348));
    let rebound = eased(m.p, 0.311, 0.359) * (1. - eased(m.p, 0.359, 0.405));
    c.save();
    c.translate(0., 5.);
    c.rotate(0.115 * recoil - 0.026 * rebound);
    c.translate(0., -5.);
    c.scale(0.32, 0.36);
    canopy(c, 2.6 * recoil - 0.7 * rebound);
    c.restore();
}
