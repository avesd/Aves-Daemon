use super::DockingScene;
use crate::{
    overlay::frame::{Canvas, Ink::*, eased, mix, oval},
    random::Random,
};

pub(super) struct Kite {
    reach: f64,
    lift: f64,
    gust: f64,
}

impl DockingScene for Kite {
    fn new(random: &mut Random) -> Self {
        Self {
            reach: random.range(104., 121.),
            lift: random.range(18.0, 23.0),
            gust: random.range(0.91, 1.04),
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let roll = eased(t, 0., 0.47);
        let payout = eased(t, 0.28, 0.99);
        let spread = eased(t, 0.57, 1.04);
        let load = eased(t, self.gust, self.gust + 0.85);
        let taut = eased(t, self.gust + 0.20, self.gust + 0.95);
        let recoil = taut - 0.71 * eased(t, self.gust + 0.96, 2.40);
        let center = (mix(-21., 0., roll), 1. + 2.1 * (1. - roll));
        let reel_angle = -0.18 - 1.95 * (1. - roll) - 0.28 * recoil;
        let (sin, cos) = reel_angle.sin_cos();
        // This is the free end of the short leader drawn on the rotating reel.
        let exit = (
            center.0 + 8.7 * cos + 0.7 * sin,
            center.1 + 8.7 * sin - 0.7 * cos,
        );
        if payout > 0. && t < 2.70 {
            let zoom = mix(0.18, 1., spread);
            let lean = mix(-0.32, 0.35, load);
            let climb = eased(t, 1.97, 2.52);
            let x = mix(exit.0, 42., payout) + (self.reach - 42.) * load + 13. * climb;
            let y = mix(exit.1, 4.8, payout) - self.lift * load - 26. * climb;
            let (sin, cos) = lean.sin_cos();
            let knot = (
                x + (-4.6 * cos - 2.3 * sin) * zoom,
                y + (-4.6 * sin + 2.3 * cos) * zoom,
            );
            c.save();
            let edge = mix(self.reach + 29., exit.0, eased(t, 2.22, 2.70));
            c.rect(-12., -28., edge + 12., 56.);
            c.clip();
            c.begin();
            c.mov(exit.0, exit.1);
            c.quad(
                knot.0,
                knot.1,
                mix(exit.0, knot.0, 0.44),
                mix(exit.1, knot.1, 0.44) + 22. * payout * (1. - taut),
            );
            c.stroke(Silver, eased(t, 0.28, 0.38), 0.92, true);
            if spread > 0. {
                c.translate(x, y);
                c.rotate(lean);
                c.scale(zoom, zoom);
                tail(c, t, load);
                sail(c, spread);
            }
            c.restore();
        }
        c.save();
        c.translate(center.0, center.1);
        c.rotate(reel_angle);
        spool(c);
        c.restore();
    }
}

fn spool(c: &mut Canvas) {
    c.face(
        &[(-5.9, -4.7), (5.0, -4.7), (5.2, 4.4), (-6.1, 4.4)],
        Ivory,
        1.,
        Some(Silver),
    );
    for i in 0..5 {
        let x = -5.5 + 1.94 * i as f64;
        c.line(
            (x, -4.3),
            (x + 2.5, 4.1),
            if i % 2 == 0 { Slate } else { Brick },
            0.86,
            0.70,
        );
    }
    for (x, color) in [(-6.0, Coral), (5.45, Brick)] {
        c.begin();
        c.mov(x - 1.2, -6.0);
        c.quad(x + 1.2, -6.3, x, -8.0);
        c.to(x + 1.35, 5.9);
        c.quad(x - 1.2, 6.2, x, 7.6);
        c.close();
        c.fill(color, 1.);
        c.stroke(Brass, 1., 0.80, true);
    }
    c.begin();
    c.mov(4.7, 1.2);
    c.quad(8.7, -0.7, 6.85, 1.4);
    c.stroke(Ivory, 1., 0.83, true);
    oval(c, 5.4, 0.5, 0.8, 0.8, Brass, 1.);
}

fn sail(c: &mut Canvas, spread: f64) {
    let wing = 8.6 * spread;
    c.face(
        &[(0., -9.), (wing, -1.5), (0., 9.2), (-wing, -1.5)],
        Ivory,
        1.,
        Some(Ivory),
    );
    c.face(&[(0., -9.), (wing, -1.5), (0., 0.6)], Coral, 1., None);
    c.face(&[(0., 0.6), (-wing, -1.5), (0., 9.2)], Sky, 1., None);
    c.face(&[(0., 0.6), (wing, -1.5), (0., 9.2)], Brick, 1., None);
    c.begin();
    c.mov(-wing, -1.5);
    c.quad(wing, -1.5, 0., 1.8);
    c.stroke(Slate, 0.92, 0.68, true);
    c.line((0., -8.5), (0., 8.6), Brass, 1., 0.72);
    c.begin();
    c.mov(0., -5.);
    c.to(-4.6, 2.3);
    c.to(0., 5.7);
    c.stroke(Ivory, 0.95, 0.66, true);
}

fn tail(c: &mut Canvas, t: f64, load: f64) {
    let length = eased(t, 0.75, 1.20);
    if length == 0. {
        return;
    }
    let point = |u: f64| {
        let lag = (t * 5.3 - u * 5.0).sin();
        (
            -u * mix(2.0, 23., load) + 2.7 * u * lag,
            9.2 + u * mix(10.2, 13.4, load) + u * 1.7 * (t * 5.3 - u * 5.0).cos() * load,
        )
    };
    c.begin();
    c.mov(0., 9.2);
    for i in 1..=12 {
        let (x, y) = point(length * i as f64 / 12.);
        c.to(x, y);
    }
    c.stroke(Silver, 1., 0.83, true);
    for u in [0.30, 0.68] {
        let knot = eased(length, u, u + 0.12);
        if knot > 0. {
            let (x, y) = point(u);
            let (x2, y2) = point(u + 0.01);
            c.save();
            c.translate(x, y);
            c.rotate((x - x2).atan2(y2 - y));
            c.scale(knot, knot);
            c.face(&[(-2.7, -1.55), (0., 0.), (-2.45, 1.4)], Brass, 1., None);
            c.face(&[(2.5, -1.45), (0., 0.), (2.4, 1.35)], Coral, 1., None);
            c.restore();
        }
    }
}
