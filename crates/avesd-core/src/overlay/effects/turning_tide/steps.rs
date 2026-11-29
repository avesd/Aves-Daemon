use crate::overlay::{
    effects::illustration::{Moment, TextLineScene, TextMask},
    frame::{Canvas, Ink::*, eased, mix},
};

pub(super) const ART: TextLineScene = TextLineScene {
    seconds: 4.85,
    fields: |m| [eased(m.p, 0.055, 0.14); 3],
    mask,
    scene,
    mark,
};

fn water(m: Moment) -> f64 {
    mix(25., -13., m.level())
}

fn mask(m: Moment) -> TextMask {
    if m.p >= 0.8 {
        TextMask::default()
    } else if m.rising {
        TextMask::height(water(m), 32., m.line.end)
    } else {
        TextMask::height(-32., water(m), m.line.end)
    }
}

fn scene(c: &mut Canvas, m: Moment) {
    let joint = m.line.joint;
    let end = m.line.end + 4.;
    let points = [
        3.,
        mix(4., joint, 0.50),
        joint,
        mix(joint, m.line.time, 0.52),
        m.line.time,
        end,
    ];
    let water = water(m);
    let lap = (m.p * 17. + m.variation).sin();
    c.save();
    c.opacity(eased(m.p, 0., 0.105) * (1. - eased(m.p, 0.79, 0.98)));
    let mut shore = points[0];
    for (i, pair) in points.windows(2).enumerate() {
        let (a, b) = (pair[0], pair[1]);
        if b - a <= 1. {
            continue;
        }
        let y = 5.4 + i as f64 * 3.65;
        let depth = y - water;
        // Water travels across each gently pitched tread before climbing the next riser.
        shore += (b - a) * eased(water, y - 1.0, y + 0.8);
        let submerged = eased(depth, -0.7, 3.);
        let wet = if m.rising {
            0.
        } else {
            eased(-depth, -0.5, 0.9) * (1. - 0.8 * eased(-depth, 1., 8.))
        };
        c.face(
            &[(a, y - 1.), (b, y + 0.8), (b, y + 4.6), (a, y + 3.)],
            Slate,
            0.95,
            None,
        );
        c.face(
            &[
                (a, y - 1.),
                (a + 2.3, y - 2.1),
                (b + 2., y - 0.4),
                (b, y + 0.8),
            ],
            Silver,
            0.76 - 0.53 * submerged - 0.15 * wet,
            None,
        );
        c.line(
            (a + 0.6, y - 1.),
            (b, y + 0.8),
            Ivory,
            0.90 - 0.67 * submerged,
            0.92,
        );
        if wet > 0. {
            c.line((a + 2., y + 0.8), (b - 1., y + 2.4), Sky, wet * 0.68, 0.85);
        }
    }
    let right = end + 6.;
    let surface = |c: &mut Canvas| {
        let w = right - shore;
        c.begin();
        c.mov(shore, water);
        c.quad(
            shore + w * 0.51,
            water,
            shore + w * 0.25,
            water + 0.78 * lap,
        );
        c.quad(
            right,
            water - 0.2 * lap,
            shore + w * 0.78,
            water - 0.72 * lap,
        );
    };
    surface(c);
    let wash = 7.8 * eased(right - shore, 0., 34.);
    c.quad(shore, water, mix(shore, right, 0.48), water + wash);
    c.close();
    c.gradient((0., water), (0., water + 4.2), &[(Sky, 0.30), (Sky, 0.)]);
    c.fill_gradient();
    surface(c);
    c.gradient(
        (right - 15., water),
        (right, water),
        &[(Sky, 0.91), (Sky, 0.68), (Sky, 0.06)],
    );
    c.stroke_gradient(1.17);
    for u in [0.14, 0.49, 0.78] {
        let x = mix(shore, right, u);
        let glint = 3.7_f64.min((right - shore) * 0.075);
        c.line(
            (x - glint, water + 1.8),
            (x + glint, water + 1.7 + 0.3 * lap),
            Ivory,
            0.54 * eased(right - shore, 7., 24.),
            0.72,
        );
    }
    c.restore();
}

fn mark(c: &mut Canvas, m: Moment) {
    c.begin();
    c.mov(-8., 7.);
    c.to(-8., -6.);
    c.to(-3., -6.);
    c.to(-3., -1.8);
    c.to(1., -1.8);
    c.to(1., 2.2);
    c.to(5.4, 2.2);
    c.to(5.4, 7.);
    c.close();
    c.fill(Slate, 1.);
    c.stroke(Ivory, 1., 1.15, true);
    let y = mix(6.1, -5.3, m.level());
    let shore = -3. + 4. * eased(y, -2.3, -1.3) + 4.4 * eased(y, 1.7, 2.7);
    c.begin();
    c.mov(shore, y);
    c.quad(8.7, y - 0.2, (shore + 8.7) * 0.5, y - 1.);
    c.stroke(Sky, 1., 1.45, true);
}
