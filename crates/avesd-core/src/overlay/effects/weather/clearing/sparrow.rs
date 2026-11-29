use super::DockingScene;
use crate::{
    overlay::frame::{Canvas, Ink::*, eased},
    random::Random,
};
use std::f64::consts::TAU;

pub struct Sparrow {
    first_hop: f64,
    pause: f64,
    stride: f64,
    lift: f64,
}

impl DockingScene for Sparrow {
    fn new(random: &mut Random) -> Self {
        Self {
            first_hop: random.range(0.70, 0.94),
            pause: random.range(0.10, 0.24),
            stride: random.range(15.5, 21.),
            lift: random.range(6.4, 9.2),
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let second_hop = self.first_hop + 0.48 + self.pause;
        let a = eased(t, self.first_hop, self.first_hop + 0.48);
        let b = eased(t, second_hop, second_hop + 0.56);
        let low_hop = 4. * a * (1. - a);
        let high_hop = 4. * b * (1. - b);
        let airborne = low_hop + high_hop;
        let x = 41. * (1. - a) + self.stride * (a - b);
        let sun = eased(t, self.first_hop + 0.14, second_hop + 0.3);
        let outside = 1. - eased(t, 1.98, 2.65);
        if outside > 0. {
            c.save();
            c.opacity(outside);
            c.line((62., -21.4), (62., 8.4), Slate, 1., 2.3);
            c.line((62., -11.9), (53., -20.8), Silver, 0.53, 1.05);
            c.save();
            c.translate(0., -3.2);
            c.begin();
            c.mov(19., -12.8);
            c.to(41., -22.4);
            c.to(72., -22.4);
            c.to(72., -18.4);
            c.to(43., -18.4);
            c.to(20., -9.7);
            c.close();
            c.fill(Slate, 1.);
            c.stroke(Silver, 0.96, 1.1, true);
            c.line((20.5, -11.), (43., -19.9), Brass, 0.68, 1.);
            for u in [0., 8., 16.] {
                c.line((44. + u, -21.7), (42.4 + u, -19.), Silver, 0.6, 0.85);
            }
            let drop_at = self.first_hop - 0.22;
            let fall = ((t - drop_at) / 0.42).clamp(0., 1.);
            if fall < 1. {
                let size = eased(t, 0.06, drop_at) * (1. - eased(fall, 0.66, 1.));
                c.ellipse(19.3 - size, -10. + 18. * fall * fall, 2.0 * size, 3. * size);
                c.fill(Ivory, 0.92);
            }
            c.restore();
            c.line((6.3, 8.6), (65., 8.6), Silver, 0.64, 1.1);
            c.line((40., 10.4), (61., 10.4), Slate, 1., 1.25);
            c.restore();
        }
        c.line((-6.7, 8.6), (6.3, 8.6), Brass, 0.72 + 0.21 * sun, 1.15);
        let scale = 1.35 - 0.35 * b;
        let settled = second_hop + 0.56;
        let shake = ((t - settled) / 0.54).clamp(0., 1.);
        let fluff = (shake * TAU).sin() * (1. - shake).powi(2);
        c.save();
        c.translate(
            x,
            8.1 - 7. * scale - self.lift * (0.30 * low_hop + high_hop),
        );
        c.scale(scale, scale);
        bird(c, sun, airborne, fluff);
        c.restore();
    }
}

fn bird(c: &mut Canvas, sun: f64, air: f64, fluff: f64) {
    for x in [-1.8, 1.9] {
        c.begin();
        c.mov(x + 0.5, 3.9);
        c.to(x, 6.8 - 2.0 * air);
        c.to(x - 1.9, 7.0 - 2.6 * air);
        c.stroke(Brass, 1., 0.88, true);
    }
    c.save();
    c.rotate(0.13 * air + 0.10 * fluff);
    c.begin();
    c.mov(3.0, -0.4);
    c.to(9.1, -4.2 - air);
    c.to(7.2, -0.1);
    c.to(3.2, 2.2);
    c.close();
    c.fill(Brick, 1.);
    c.stroke(Silver, 0.95, 0.85, true);
    c.begin();
    c.mov(-6.7, -2.);
    c.quad(-4.3, -6.1, -7.0, -6.1);
    c.quad(0.3, -3.7, -1.1, -6.4);
    c.quad(5.6, -1.4, 3.8, -3.6);
    c.quad(2.3, 3.8, 5.2, 2.3);
    c.quad(-4.7, 3.4, -1.4, 6.5);
    c.quad(-6.7, -2., -7.1, 1.1);
    c.close();
    c.fill(Brass, 1.);
    c.stroke(Ivory, 0.84, 0.9, true);
    c.begin();
    c.mov(-1.2, -2.5);
    c.quad(5.7, -1.6 - 3.8 * air - 2.2 * fluff, 2.3, -4.0 - 3. * air);
    c.quad(-1.2, -2.5, 1.5, 4.6);
    c.close();
    c.fill(Brick, 1.);
    c.stroke(Silver, 0.82, 0.65, true);
    c.face(&[(-6.3, -3.0), (-9.3, -1.9), (-6.3, -0.8)], Brass, 1., None);
    c.ellipse(-5.8, -4.9, 1.7, 1.7);
    c.fill(Black, 1.);
    c.begin();
    c.mov(-6.2, -0.4);
    c.quad(-3.2, 2.4, -5.6, 1.8);
    c.stroke(Ivory, 0.45 + 0.55 * sun, 1.0, true);
    c.restore();
}
