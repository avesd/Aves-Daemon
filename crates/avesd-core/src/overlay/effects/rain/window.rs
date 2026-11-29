use crate::overlay::{
    effects::illustration::{Moment, TextLineScene, TextMask, bead, ring},
    frame::{Canvas, Ink::*, eased, mix, oval},
};

pub(super) const ART: TextLineScene = TextLineScene {
    seconds: 3.65,
    fields: |m| [eased(m.p, 0.19, 0.28); 3],
    mask,
    scene,
    mark,
};

const START: f64 = 3.;
const LIP: f64 = 0.74;
const RELEASE: f64 = 0.79;
const IMPACT: f64 = 0.90;

fn lead(m: Moment) -> f64 {
    mix(START, m.line.end + 8., eased(m.p, 0.29, LIP))
}

fn mask(m: Moment) -> TextMask {
    if m.p >= LIP {
        TextMask::default()
    } else {
        TextMask::across(-16., lead(m))
    }
}

// The bead, its wet trail and the sill follow the same shallow parabola.
fn sill_y(x: f64, end: f64) -> f64 {
    8.4 + 4.6 * ((x + 8.) / (end + 8.)).powi(2)
}

fn sill(c: &mut Canvas, a: f64, b: f64, end: f64) {
    let control_y = sill_y(a, end) + 4.6 * (a + 8.) * (b - a) / (end + 8.).powi(2);
    c.begin();
    c.mov(a, sill_y(a, end));
    c.quad(b, sill_y(b, end), (a + b) * 0.5, control_y);
}

fn scene(c: &mut Canvas, m: Moment) {
    let p = m.p;
    let end = m.line.end + 8.;
    let front = lead(m);
    c.save();
    c.opacity(eased(p, 0., 0.095) * (1. - eased(p, 0.80, 0.98)));
    let drawn = mix(7., end, eased(p, 0., 0.18));
    sill(c, -8., drawn, end);
    c.stroke(Silver, 0.55, 0.95, true);
    let lintel = eased(p, 0.08, 0.25);
    c.line(
        (end, mix(13., -12., lintel)),
        (end, 13.),
        Silver,
        0.49 * lintel,
        1.,
    );
    c.line(
        (mix(end, 1., lintel), -12.),
        (end, -12.),
        Sky,
        0.26 * lintel,
        0.85,
    );
    for (u, y, r) in [
        (0.18, -4., 1.1),
        (0.30, 2., 1.35),
        (0.47, -6., 0.95),
        (0.68, -3., 1.15),
        (0.84, 2., 1.28),
    ] {
        let x = end * u + 2. * m.variation;
        let fog = (1. - eased(front, x - 3., x + 3.)) * eased(p, 0.03, 0.13);
        oval(c, x, y, r, r * 1.25, Sky, 0.65 * fog);
        oval(c, x - 0.28, y - 0.4, r * 0.24, r * 0.28, Ivory, fog);
    }
    c.restore();

    let merge = eased(p, 0.205, 0.255);
    let radius = (1.7_f64.powi(3) + 1.95_f64.powi(3) * merge).cbrt();
    let floor = sill_y(front, end);
    if merge < 1. {
        let fall = ((p - 0.025) / 0.18).clamp(0., 1.);
        let donor = 1.95 * (1. - merge).cbrt();
        let bottom = mix(-26., floor - 3.5, fall * fall) + 2.2 * merge;
        c.save();
        c.opacity(eased(p, 0.02, 0.07) * (1. - eased(p, 0.205, 0.243)));
        bead(
            c,
            START + (2.3 + m.variation) * (1. - fall),
            bottom - 0.89 * donor,
            donor,
            1.5 + 0.3 * fall,
        );
        c.restore();
    }

    let dry = eased(p, LIP, 0.90);
    let tail = mix((front - 22.).max(START), front, dry);
    if front > tail {
        sill(c, tail, front, end);
        c.stroke(Sky, 0.84 * (1. - dry), 1.5, true);
    }
    let ground = 32.;
    let neck = eased(p, LIP, RELEASE);
    let flight = ((p - RELEASE) / (IMPACT - RELEASE)).clamp(0., 1.);
    let squash = eased(p, IMPACT - 0.009, IMPACT);
    let x = front + neck * 2.1 + 2.4 * flight;
    if p < IMPACT {
        let bottom = mix(floor + neck * 2., ground, flight * flight);
        let stretch = 1.18 + 0.42 * neck + 0.34 * flight;
        c.save();
        c.translate(x, bottom);
        c.scale(1. + 0.22 * squash, 1. - 0.45 * squash);
        bead(c, 0., -0.89 * radius, radius, stretch);
        c.restore();
    }
    ring(c, end + 4.5, ground, 8.5, (p - IMPACT) / (1. - IMPACT));
}

fn mark(c: &mut Canvas, m: Moment) {
    c.round_rect(-8., -8., 16., 16., 2.1);
    c.fill(Slate, 0.77);
    c.stroke(Silver, 0.95, 1.3, true);
    c.line((-5.6, -5.2), (-3., -6.6), Sky, 0.77, 0.9);
    let glint = eased(m.p, 0.58, 0.81);
    if glint > 0. {
        c.save();
        c.opacity(glint);
        bead(c, 1.5, 2.8, 2.5, 1.72);
        c.restore();
    }
}

#[cfg(test)]
mod tests {
    use super::ART;
    use crate::overlay::{effects::Layout, playback::Playback};

    #[test]
    fn a_new_text_width_moves_the_bead_and_mask_on_the_same_frame() {
        let window = || {
            Playback::with_effect(
                ART.play(false),
                0,
                false,
                5000.,
                Layout {
                    width: 368.,
                    anchor_x: 65.,
                },
            )
        };
        let (mut staged, mut immediate) = (window(), window());
        staged.advance(1600., false);
        immediate.advance(1600., false);
        let old_mask = staged.text_mask();
        let old_scene = staged.scenery.0.clone();

        staged.set_text_line(80., 180., 250.);
        assert_eq!(staged.text_mask(), old_mask);
        assert_eq!(staged.scenery.0, old_scene);

        let changed = immediate.layout_changes(80., 180., 250.);
        assert!(changed.panel && changed.scenery);
        assert_ne!(immediate.text_mask(), old_mask);
        assert_ne!(immediate.scenery.0, old_scene);
        assert!(!immediate.layout_changes(80., 180., 250.).any());

        assert!(staged.advance_changes(1600., false).any());
        assert_eq!(staged.panel, immediate.panel);
        assert_eq!(staged.text_mask(), immediate.text_mask());
        assert_eq!(staged.scenery.0, immediate.scenery.0);
    }
}
