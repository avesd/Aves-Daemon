use super::DockingScene;
use crate::{
    overlay::frame::{Canvas, Ink::*, eased, mix, oval},
    random::Random,
};
use std::f64::consts::PI;

type Point = (f64, f64);
const FEET: [Point; 14] = [
    (-36., 5.),
    (-22., 3.),
    (-10., 6.),
    (5.5, 3.6),
    (16.4, 6.4),
    (28., 1.9),
    (40.4, 6.1),
    (53.1, 1.2),
    (65.3, 5.7),
    (78.2, 1.1),
    (90.9, 5.3),
    (103.3, 1.8),
    (115.5, 5.5),
    (128., 2.1),
];
const FIRST: f64 = 0.10;
const SHELTER: usize = 3;

struct Grain {
    x: f64,
    y: f64,
    size: f64,
    phase: f64,
}

pub(super) struct Tracks {
    beat: f64,
    gust: f64,
    grains: [Grain; 48],
}

impl DockingScene for Tracks {
    fn new(random: &mut Random) -> Self {
        Self {
            beat: random.range(0.135, 0.153),
            gust: random.range(0.83, 0.96),
            grains: std::array::from_fn(|_| Grain {
                x: random.range(-7., 136.),
                y: random.range(-4., 10.6),
                size: random.range(0.42, 0.86),
                phase: random.range(0., 1.),
            }),
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let phase = (1. + (t - FIRST) / self.beat).clamp(1., (FEET.len() - 2) as f64);
        let step = phase.floor() as usize;
        let u = phase.fract();
        let (prev, stance, next) = (FEET[step - 1], FEET[step], FEET[step + 1]);
        let toe = eased(u, 0., 1.);
        let swing = (
            mix(prev.0, next.0, toe),
            mix(prev.1, next.1, toe) - 3.4 * (PI * u).sin(),
        );
        let body = (
            (stance.0 + mix(prev.0, next.0, u)) / 2.,
            (stance.1 + mix(prev.1, next.1, u)) / 2. - 1.1 * (PI * u).sin(),
        );
        let liftoff = FIRST + (FEET.len() - 3) as f64 * self.beat;
        let flight = eased(t, liftoff, liftoff + 0.48);
        let front = mix(-13., 157., eased(t, self.gust, 2.63));
        let beach_end = (body.0 + 12. + 53. * flight).min(140.);
        if front < beach_end + 17. {
            self.beach(c, t, front, beach_end);
        }
        let seat = eased(t, 0., 0.30);
        if seat > 0. {
            c.save();
            c.translate(-2.2 * (1. - seat), 2.2 * (1. - seat));
            c.scale(seat, seat);
            stone(c);
            let print = self.impression(t, SHELTER);
            if print > 0. {
                footprint(c, SHELTER, print, true);
            }
            c.restore();
        }
        if flight < 1. {
            c.save();
            c.translate(61. * flight, -41. * flight);
            bird(
                c,
                body,
                if step.is_multiple_of(2) {
                    [stance, swing]
                } else {
                    [swing, stance]
                },
                flight,
            );
            c.restore();
        }
    }
}

impl Tracks {
    fn impression(&self, t: f64, i: usize) -> f64 {
        let contact = FIRST + (i - 1) as f64 * self.beat;
        eased(t, contact, contact + 0.055)
    }

    fn beach(&self, c: &mut Canvas, t: f64, front: f64, end: f64) {
        if end <= -8. {
            return;
        }
        if end > front {
            c.save();
            c.begin();
            c.mov(-10., 6.5);
            c.quad(30., -2.2, 9., -2.5);
            c.quad(72., -3.4, 53., -1.6);
            c.quad(139., -0.6, 111., -6.8);
            c.quad(111., 5.9, 127., 4.8);
            c.quad(64., 10.1, 83., 11.3);
            c.quad(-10., 6.5, 18., 15.4);
            c.close();
            c.gradient(
                (front - 6., 0.),
                (end + 5., 0.),
                &[
                    (Brass, 0.),
                    (Brass, 0.46),
                    (Brass, 0.54),
                    (Brass, 0.48),
                    (Brass, 0.),
                ],
            );
            c.fill_gradient();
            c.clip();
            for (i, grain) in self.grains.iter().enumerate() {
                let inside = eased(grain.x, front - 6., front + 8.)
                    * (1. - eased(grain.x, end - 8., end + 4.));
                if inside > 0. {
                    oval(
                        c,
                        grain.x,
                        grain.y,
                        grain.size,
                        0.36,
                        if i % 3 == 0 { Ivory } else { Slate },
                        inside * 0.61,
                    );
                }
            }
            c.begin();
            c.mov(front - 1.4, -16.);
            c.to(144., -16.);
            c.to(144., 18.);
            c.to(front + 1.4, 18.);
            c.close();
            c.clip();
            for (i, &(x, _)) in FEET
                .iter()
                .enumerate()
                .skip(SHELTER + 1)
                .take(FEET.len() - SHELTER - 2)
            {
                let print = self.impression(t, i);
                if print > 0. && x + 5. > front {
                    footprint(c, i, print, false);
                }
            }
            c.restore();
        }
        let stream = eased(t, self.gust, self.gust + 0.32) * (1. - eased(front, 129., 154.));
        if stream > 0. {
            for (i, g) in self.grains.iter().take(25).enumerate() {
                let age = (g.phase + (t - self.gust) * (0.64 + g.size * 0.5)).fract();
                let arc = (PI * age).sin();
                let x = front - 19. + g.x * 0.20 + 9. * age;
                let y = 5.8 + g.y * 0.36 - (3.9 + g.size * 5.) * arc;
                let alpha = stream * arc * eased(x, 0., 8.) * (1. - eased(x, 130., 143.));
                if alpha > 0. {
                    c.line(
                        (x - 1.4 * age, y + 0.16),
                        (x + 0.4, y),
                        if i % 4 == 0 { Ivory } else { Brass },
                        alpha,
                        g.size,
                    );
                }
            }
        }
    }
}

fn footprint(c: &mut Canvas, i: usize, press: f64, sheltered: bool) {
    let (x, y) = FEET[i];
    c.save();
    c.translate(x, y);
    c.rotate(if i.is_multiple_of(2) { 0.98 } else { 0.53 });
    c.scale(press, press);
    for end in [(-2.5, -1.7), (0., -3.7), (2.6, -2.1), (0., 1.4)] {
        c.line(
            (0.15, 0.43),
            (end.0 + 0.15, end.1 + 0.43),
            if sheltered { Slate } else { Ivory },
            0.85,
            0.95,
        );
        c.line(
            (0., 0.),
            end,
            if sheltered { Brass } else { Slate },
            1.,
            1.0,
        );
    }
    c.restore();
}

fn stone(c: &mut Canvas) {
    c.begin();
    c.mov(-9.3, 5.4);
    c.quad(9.3, 5.7, -0.3, 3.6);
    c.quad(-8.6, 7.0, 4.3, 7.7);
    c.close();
    c.fill(Brick, 1.);
    c.face(
        &[
            (-8.9, 4.3),
            (-6.4, -0.5),
            (-3.1, -1.5),
            (-0.9, -0.8),
            (1.5, 3.6),
            (0., 5.2),
            (-7., 5.6),
        ],
        Slate,
        1.,
        Some(Silver),
    );
    c.face(
        &[(-6.4, -0.5), (-3.1, -1.5), (-0.4, 2.8), (-4.5, 1.7)],
        Silver,
        0.92,
        None,
    );
}

fn bird(c: &mut Canvas, body: Point, feet: [Point; 2], flight: f64) {
    c.save();
    c.translate(body.0, body.1);
    for (i, &(fx, fy)) in feet.iter().enumerate() {
        let foot = (
            mix(fx - body.0, -2.9 - i as f64, flight),
            mix(fy - body.1, -2.5, flight),
        );
        let hip = (-1.5 + 2.1 * i as f64, -4.4);
        let ink = if i == 0 { Brick } else { Brass };
        c.begin();
        c.mov(hip.0, hip.1);
        c.to(mix(hip.0, foot.0, 0.52) - 1.25, mix(hip.1, foot.1, 0.52));
        c.to(foot.0, foot.1);
        c.to(foot.0 + 1.65, foot.1 - 0.45);
        c.stroke(ink, 1., 0.84, true);
    }
    c.begin();
    c.mov(-8., -8.0);
    c.to(-4.2, -8.1);
    c.quad(2.6, -9.4, -0.8, -11.2);
    c.quad(7.3, -9.6, 6.0, -12.4);
    c.quad(4.6, -6.6, 8.6, -7.2);
    c.quad(-2.9, -4.45, 1., -2.1);
    c.quad(-8., -8.0, -5.0, -5.6);
    c.close();
    c.fill(Ivory, 1.);
    c.stroke(Silver, 0.95, 0.70, true);
    c.begin();
    c.mov(-5.6 - 0.8 * flight, -7.8 - 9.8 * (PI * flight).sin());
    c.quad(2.7, -8.3, -1.4, -10.7 - 3.5 * flight);
    c.quad(
        -5.6 - 0.8 * flight,
        -7.8 - 9.8 * (PI * flight).sin(),
        -0.8,
        -3.8,
    );
    c.close();
    c.fill(Slate, 1.);
    c.stroke(Silver, 0.82, 0.61, true);
    c.face(&[(7., -9.), (11.1, -8.55), (7.2, -8.0)], Brass, 1., None);
    oval(c, 5.95, -9.35, 0.67, 0.67, Black, 1.);
    c.restore();
}
