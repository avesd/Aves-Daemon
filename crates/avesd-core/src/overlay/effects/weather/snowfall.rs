use super::{Variant, WeatherEffect};
use crate::overlay::frame::{Canvas, Ink::*, eased};
use crate::{overlay::effects::Effect, random::Random};
use std::f64::consts::{PI, TAU};

pub(super) const VARIANTS: &[Variant<'static>] = &[Variant::original(&|seed| {
    Effect::Weather(WeatherEffect::Snowfall(Snowfall::new(&mut Random::new(
        seed,
    ))))
})];

struct Flake {
    x: f64,
    radius: f64,
    start: f64,
    landing: f64,
    drift: f64,
    sway: f64,
    spin: f64,
}

pub struct Snowfall {
    first: Flake,
    flakes: [Flake; 5],
}

fn crystal(c: &mut Canvas, x: f64, y: f64, radius: f64, angle: f64) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.begin();
    for arm in 0..6 {
        let (dx, cos) = (arm as f64 * TAU / 6.).sin_cos();
        let dy = -cos;
        c.mov(0., 0.);
        c.to(radius * dx, radius * dy);
        let joint = 0.53 * radius;
        for side in [-1., 1.] {
            c.mov(dx * joint, dy * joint);
            c.to(
                radius * (0.73 * dx - side * 0.23 * dy),
                radius * (0.73 * dy + side * 0.23 * dx),
            );
        }
    }
    let width = (radius * 0.17).clamp(0.65, 1.2);
    if radius > 5. {
        c.stroke(Slate, 0.68, width + 1.25, true);
    }
    c.stroke(Ivory, 1., width, true);
    c.restore();
}

impl Flake {
    fn draw(&self, c: &mut Canvas, t: f64, y: f64) {
        if t <= self.start {
            return;
        }
        let fall = eased(t, self.start, self.landing);
        let air = 1. - fall;
        let x = self.x + air * (self.drift + self.sway * (fall * TAU).sin());
        c.save();
        c.opacity(eased(t, self.start, self.start + 0.18));
        crystal(
            c,
            x,
            y - (13. + self.radius) * air,
            self.radius,
            air * (self.spin + 0.26 * (TAU * fall).sin()),
        );
        c.restore();
    }
}

fn branch_y(x: f64) -> f64 {
    6.4 - 0.035 * x - 0.00058 * x * x + 0.7 * (x * 0.091).sin()
}

impl Snowfall {
    pub(super) fn new(random: &mut Random) -> Self {
        let first = Flake {
            x: -1.5,
            radius: 6.6,
            start: 0.08,
            landing: random.range(1.08, 1.32),
            drift: random.range(8., 19.),
            sway: random.range(-8., 8.),
            spin: random.range(-1.8, 1.8),
        };
        let breeze = random.range(-12., 12.);
        let flakes = std::array::from_fn(|i| {
            let landing = first.landing + 0.28 + 0.18 * i as f64 + random.range(-0.05, 0.08);
            Flake {
                x: 22. + 19. * i as f64 + random.range(-6., 6.),
                radius: random.range(2.5, 4.4),
                start: (landing - random.range(0.94, 1.56)).max(first.start + 0.36),
                landing,
                drift: breeze + random.range(-5., 5.),
                sway: random.range(-6.5, 6.5),
                spin: random.range(-PI, PI),
            }
        });
        Self { first, flakes }
    }

    pub(super) fn icon(&self, c: &mut Canvas, t: f64) {
        c.line((-8., 8.), (8., branch_y(8.)), Brick, 1., 1.9);
        let settle = ((t - self.first.landing) / 0.46).clamp(0., 1.);
        let give = 0.82 * (TAU * settle).sin() * (1. - settle).powi(2);
        let perch_y = 4.1 + give;
        c.line((-4.8, 7.1), (self.first.x, perch_y), Silver, 0.92, 1.2);
        if t >= self.first.landing {
            crystal(
                c,
                self.first.x,
                perch_y - self.first.radius,
                self.first.radius,
                -0.07 * give,
            );
        }
    }

    pub(super) fn scenery(&self, c: &mut Canvas, t: f64) {
        for (from, to, width) in [(7., 40., 1.95), (40., 77., 1.45), (77., 112., 0.95)] {
            let middle = (from + to) / 2.;
            let control = 2. * branch_y(middle) - (branch_y(from) + branch_y(to)) / 2.;
            c.begin();
            c.mov(from, branch_y(from));
            c.quad(to, branch_y(to), middle, control);
            c.stroke(Brick, 1., width, true);
        }
        for (x, dx, dy) in [
            (20., 10., -6.2),
            (45., 8., 3.6),
            (62., 12., -8.6),
            (92., 9., -3.8),
        ] {
            let y = branch_y(x);
            c.begin();
            c.mov(x, y);
            c.quad(x + dx, y + dy, x + dx * 0.68, y + dy * 0.22);
            c.stroke(Brick, 1., 1., true);
            c.line(
                (x + dx * 0.82, y + dy * 0.65),
                (x + dx, y + dy),
                Silver,
                0.83,
                0.76,
            );
        }
        if t < self.first.landing {
            self.first.draw(c, t, 4.1 - self.first.radius);
        }
        for f in &self.flakes {
            let y = branch_y(f.x);
            let settle = eased(t, f.landing, f.landing + 0.28);
            if settle < 1. {
                c.save();
                c.opacity(1. - settle);
                f.draw(c, t, y - f.radius);
                c.restore();
            }
            if settle > 0. {
                let spread = f.radius * (0.55 + 0.94 * settle);
                let spread_left = spread * (1. - 0.16 * f.drift.signum());
                let left = f.x - spread_left;
                let right = f.x + 2. * spread - spread_left;
                c.begin();
                c.mov(left, branch_y(left) - 0.1);
                c.quad(right, branch_y(right) - 0.1, f.x, y - 1.12 * f.radius);
                c.quad(left, branch_y(left) - 0.1, f.x, y + 0.12);
                c.close();
                c.fill(Ivory, settle);
            }
        }
    }
}
