use crate::overlay::{
    effects::illustration::{Moment, TextLineScene, TextMask},
    frame::{Canvas, Ink::*, eased, mix, oval},
};
pub(super) const ART: TextLineScene = TextLineScene {
    seconds: 4.95,
    fields,
    mask,
    scene,
    mark,
};
fn scallop(c: &mut Canvas, wet: f64) {
    c.begin();
    c.mov(-1.7, 9.5);
    c.quad(-13., -3., -9., 6.);
    c.quad(-11.3, -6.2, -14., -5.3);
    c.quad(-7.9, -8.8, -11.4, -8.5);
    c.quad(-3.7, -10.4, -7.9, -11.);
    c.quad(0.6, -10.8, -1.8, -12.7);
    c.quad(5.5, -9.7, 3.3, -12.1);
    c.quad(9.3, -7.5, 8.8, -10.3);
    c.quad(12., -4.4, 12.3, -7.2);
    c.quad(11., -1.1, 14.5, -3.2);
    c.quad(1.6, 9.5, 7., 5.3);
    c.close();
    c.gradient(
        (-4., -10.),
        (2., 9.),
        &[(Ivory, 1.), (Coral, 1.), (Brick, 1.)],
    );
    c.fill_gradient();
    c.fill(Sky, 0.30 * wet);
    c.stroke(Brass, 1., 1.35, true);
    for x in [-8.7, -3., 3.1, 8.5] {
        let end = -9.8 + 0.042 * x * x;
        c.begin();
        c.mov(0., 7.6);
        c.quad(x, end, x * 0.6, 1.);
        c.stroke(if x < 0. { Brick } else { Ivory }, 0.81, 0.92, true);
    }
    if wet > 0. {
        c.begin();
        c.mov(-5.3, -6.);
        c.quad(-1.6, 3.5, -4.5, -0.8);
        c.stroke(Ivory, 0.79 * wet, 1.24, true);
    }
    c.face(
        &[(-3.5, 8.3), (2.9, 8.1), (4.3, 10.4), (-4., 10.4)],
        Brass,
        1.,
        None,
    );
}

fn front(m: Moment) -> f64 {
    mix(m.line.end + 14., -14., m.level())
}
fn fields(m: Moment) -> [f64; 3] {
    [eased(m.p, 0.055, 0.14); 3]
}
fn mask(m: Moment) -> TextMask {
    if m.p >= 0.81 {
        return TextMask::default();
    }
    if m.rising {
        TextMask::across(front(m), m.line.end + 16.)
    } else {
        TextMask::across(-16., front(m))
    }
}
fn scene(c: &mut Canvas, m: Moment) {
    let p = m.p;
    let end = m.line.end + 14.;
    let front = front(m);
    let lap = (p * 17. + m.variation * 2.).sin();
    c.save();
    c.opacity(eased(p, 0., 0.09) * (1. - eased(p, 0.80, 0.98)));
    for i in 0..14 {
        let u = (i as f64 + 0.5) / 14.;
        let jitter = (i as f64 * 2.7 + m.variation).sin();
        let x = mix(-6., end - 1., u) + 2.3 * jitter;
        let y = 13. + ((i * 7) % 11) as f64 * 0.62;
        let dry = eased(front - x, -4., 3.);
        oval(c, x, y, 1.0 + 0.18 * jitter, 0.60, Brass, 0.27 + 0.51 * dry);
        if i % 3 != 0 {
            oval(c, x + 2.7, y + 1.1, 0.54, 0.47, Silver, 0.22 + 0.38 * dry);
        }
    }
    let foam = |c: &mut Canvas| {
        c.begin();
        c.mov(front + 4.4 + 1.2 * lap, -15.);
        c.quad(front + 0.7, -6.7, front + 6.3 + lap, -11.);
        c.quad(front, 0., front - 0.8, -2.8);
        c.quad(front - 0.7, 7., front + 1.1 * lap, 4.);
        c.quad(front - 6. + 1.4 * lap, 19.5, front - 7.6, 14.);
    };
    foam(c);
    // The thin wash tapers out behind the leading foam.
    let back = (front + 32.).min(end + 7.);
    c.quad(back, 11., back - 3., 18.);
    c.to(back, -8.);
    c.quad(front + 4.4 + 1.2 * lap, -15., back - 1., -13.);
    c.close();
    c.gradient(
        (front - 2., 0.),
        (back, 0.),
        &[(Sky, 0.30), (Slate, 0.11), (Sky, 0.)],
    );
    c.fill_gradient();
    foam(c);
    c.stroke(Ivory, 0.94, 1.55, true);
    c.begin();
    c.mov(front + 8., -13.);
    c.quad(front + 5., -6.5, front + 10., -9.);
    c.stroke(Sky, 0.88, 1.25, true);
    c.begin();
    c.mov(front + 2.6, 5.7);
    c.quad(front - 2.6, 16., front + 3.4, 10.8);
    c.stroke(Sky, 0.88, 1.05, true);
    for (dx, y, r) in [(6.8, -4.1, 0.90), (4.1, -0.2, 0.73), (-2.8, 14.3, 1.13)] {
        let pulse = (p * 19. + y + m.variation).sin();
        oval(
            c,
            front + dx + 0.7 * pulse,
            y + 0.65 * lap,
            r,
            r * 0.71,
            Ivory,
            0.62 + 0.22 * pulse,
        );
    }
    c.restore();
}
fn mark(c: &mut Canvas, m: Moment) {
    // The shell sits at x=0; only the wash that actually reaches it leaves a sheen.
    let front = front(m);
    let wet = if m.rising {
        1. - eased(front, -5., 8.)
    } else {
        1. - 0.88 * eased(front, -5., 17.) - 0.12 * eased(m.p, 0.42, 0.78)
    };
    c.save();
    c.translate(-0.65, -0.7);
    c.rotate(-0.21);
    c.scale(0.63, 0.63);
    scallop(c, wet);
    c.restore();
}
