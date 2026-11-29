use super::AT_REST;
use super::DockingScene;
use crate::{
    overlay::frame::{Canvas, Ink::*, eased},
    random::Random,
};

pub struct Rainbow {
    radius: f64,
    rise: f64,
    clearing: f64,
    slant: f64,
}

impl DockingScene for Rainbow {
    fn new(random: &mut Random) -> Self {
        Self {
            radius: random.range(32., 42.),
            rise: random.range(23., 30.),
            clearing: random.range(0.35, 0.62),
            slant: random.range(1.3, 3.4),
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let clear = eased(t, self.clearing, self.clearing + 1.24);
        let dock = eased(t, 2.12, AT_REST);
        let rx = self.radius * (1. - dock) + 8.2 * dock;
        let ry = self.rise * (1. - dock) + 9.2 * dock;
        let horizon = 11. - 6.5 * dock;
        let center = rx - 8.2;
        let spread = 2.63 - 0.79 * dock;
        let width = spread + 0.09 - 0.59 * dock;
        // The left foot holds its place as the departing shower reveals the arch.
        let front = -25. + (2. * self.radius + 48.) * clear;
        for (i, ink) in [Coral, Brass, Sage, Sky].into_iter().enumerate() {
            let inset = spread * i as f64;
            c.unit_arc(184., 172.);
            c.transform_arc(center, horizon, rx - inset, ry - inset);
            if dock < 1. {
                let veil: [_; 11] = std::array::from_fn(|step| {
                    let u = step as f64 / 10.;
                    let x = center + (2. * u - 1.) * rx;
                    let exposed = 1. - eased(x, front - 14., front + 8.);
                    let mist = 0.20 + 0.58 * (4. * u * (1. - u)).sqrt();
                    (ink, exposed * (mist + (0.96 - mist) * dock))
                });
                c.gradient((center - rx, horizon), (center + rx, horizon), &veil);
                c.stroke_gradient(width);
            } else {
                c.stroke(ink, 0.96, width, false);
            }
        }

        let last_rain = 1. - eased(t, self.clearing + 0.72, self.clearing + 1.36);
        if last_rain > 0. {
            for (dx, dy, delay) in [
                (6., -12., 0.),
                (15., -3., 0.19),
                (1., 4., 0.44),
                (23., -13., 0.29),
                (27., 2., 0.65),
                (9., -7., 0.78),
            ] {
                let phase = (t / 0.62 + delay).fract();
                let alpha = 4. * phase * (1. - phase) * last_rain;
                let x = self.radius * 0.41 + dx + clear * self.radius * 1.65 - self.slant * phase;
                let y = dy + 11. * phase;
                c.line((x, y), (x - self.slant, y + 4.4), Silver, alpha * 0.84, 1.);
            }
        }
    }
}
