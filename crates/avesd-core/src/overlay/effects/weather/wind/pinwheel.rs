use super::{AT_REST, DockingScene};
use crate::{
    overlay::frame::{Canvas, Ink, Ink::*, eased, mix, oval},
    random::Random,
};
use std::f64::consts::{FRAC_PI_2, TAU};

pub(super) struct Pinwheel {
    turns: f64,
    start: f64,
}

impl DockingScene for Pinwheel {
    fn new(random: &mut Random) -> Self {
        Self {
            turns: random.range(1.26, 1.51),
            start: random.range(0.88, 1.01),
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let plant = eased(t, 0., 0.44);
        let dock = eased(t, 2.08, AT_REST);
        let phase = ((t - self.start) / 1.65).clamp(0., 1.);
        let speed = (1. - (TAU * phase).cos()) * 0.5;
        let angle = -0.23 + self.turns * (TAU * phase - (TAU * phase).sin())
            - 0.085 * (eased(t, 0.70, self.start) - eased(t, self.start, self.start + 0.22));
        let zoom = mix(1.19, 0.51, dock);
        c.save();
        c.translate(7.0 * (1. - dock), 1. - dock);
        c.scale(zoom, zoom);
        let pin = (mix(-3.5, 0., plant), mix(14.2, -3., plant));
        c.line((-3.5, 14.2), pin, Brass, 1., 1.8);
        c.line((-3.6, 13.9), (pin.0 - 0.25, pin.1), Ivory, 0.64, 0.57);
        c.translate(pin.0, pin.1);
        if speed > 0.01 {
            c.begin();
            c.mov(-15.1, -5.8);
            c.quad(-9.4, -12.8, -13.8, -10.7);
            c.stroke(Silver, 0.62 * speed, 0.68, true);
            c.begin();
            c.mov(13.8, 5.0);
            c.quad(9.5, 10.7, 12.4, 8.5);
            c.stroke(Brass, 0.58 * speed, 0.68, true);
        }
        c.save();
        c.rotate(angle);
        for (i, (face, back)) in [(Coral, Brick), (Brass, Brick), (Sky, Slate), (Ivory, Sage)]
            .into_iter()
            .enumerate()
        {
            let open = eased(t, 0.34 + 0.11 * i as f64, 0.70 + 0.11 * i as f64);
            if open > 0. {
                c.save();
                c.rotate(i as f64 * FRAC_PI_2 - 0.61 * (1. - open));
                c.scale(open * (0.25 + 0.75 * open), open);
                blade(c, face, back, speed);
                c.restore();
            }
        }
        c.restore();
        oval(c, 0., 0., 1.64 * plant, 1.64 * plant, Slate, 1.);
        oval(c, 0., 0., 1.23 * plant, 1.23 * plant, Brass, 1.);
        oval(c, -0.31, -0.34, 0.40 * plant, 0.40 * plant, Ivory, 1.);
        c.restore();
    }
}

fn blade(c: &mut Canvas, face: Ink, back: Ink, speed: f64) {
    c.begin();
    c.mov(0., 0.);
    c.quad(0.35, -12.0, 1.45, -5.7);
    c.to(11.6 - 0.8 * speed, -10.0);
    c.quad(6.9, -2.1, 12., -5.6);
    c.quad(0., 0., 3.1, 0.55);
    c.close();
    c.fill(face, 1.);
    c.stroke(Ivory, 0.89, 0.54, true);
    let fold = 4.6 + 0.85 * speed;
    c.begin();
    c.mov(0., 0.);
    c.to(0.35, -12.);
    c.quad(fold, -6.25, 2.8, -8.5);
    c.quad(0., 0., fold + 0.2, -2.4);
    c.close();
    c.fill(back, 0.93);
    c.line((0.65, -11.65), (fold, -6.25), face, 0.91, 0.65);
}
