use super::AT_REST;
use super::DockingScene;
use crate::{
    overlay::frame::{Canvas, Ink::*, eased},
    random::Random,
};

pub struct Umbrella {
    closes: f64,
    span: f64,
    tilt: f64,
    bead_side: f64,
}

impl DockingScene for Umbrella {
    fn new(random: &mut Random) -> Self {
        Self {
            closes: random.range(0.72, 1.04),
            span: random.range(22., 26.),
            tilt: random.range(-0.16, 0.13),
            bead_side: if random.range(0., 1.) < 0.5 { -1. } else { 1. },
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let dock = eased(t, 1.98, AT_REST);
        let scale = 1. - 0.48 * dock;
        let tilt = self.tilt * (1. - dock) - 0.29 * dock;
        c.save();
        c.translate(29. * (1. - dock), 0.1 * dock);
        c.rotate(tilt);
        c.scale(scale, scale);

        let (fold, width, hem) = self.canopy(t);
        let crown = -15.4;
        c.begin();
        c.mov(0., crown - 2.);
        c.to(0., 12.8);
        c.quad(7.0, 13.0, 3.2, 19.0);
        c.to(7.0, 11.8);
        c.stroke(Ivory, 0.98, 1.75, true);
        let open = 1. - fold;
        let scallop = 4.0 * open + 0.8;
        let rim = |u: f64| hem + (1. - u.abs()) * (1.9 + 1.4 * fold);
        let dome = |c: &mut Canvas| {
            c.mov(-width, hem);
            c.quad(0., crown, -0.68 * width, crown - 0.9 * open);
            c.quad(width, hem, 0.65 * width, crown - 0.7 * open);
        };
        let lower_edge = |c: &mut Canvas| {
            for (u, next) in [(1., 0.52), (0.52, 0.), (0., -0.52), (-0.52, -1.)] {
                c.quad(
                    width * next,
                    rim(next),
                    width * (u + next) / 2.,
                    (rim(u) + rim(next)) / 2. - scallop,
                );
            }
        };
        c.begin();
        dome(c);
        lower_edge(c);
        c.close();
        c.fill(Brick, 1.);
        c.begin();
        dome(c);
        c.stroke(Ivory, 1., 1.22, true);
        c.begin();
        c.mov(width, hem);
        lower_edge(c);
        c.stroke(Ivory, 1., 1.22, true);

        c.begin();
        c.mov(0., crown);
        c.quad(-0.52 * width, rim(-0.52), -0.43 * width, crown + 1.6);
        c.quad(
            0.,
            rim(0.),
            -0.26 * width,
            (rim(-0.52) + rim(0.)) / 2. - scallop,
        );
        c.quad(0., crown, 0.05 * width, crown + 1.8);
        c.close();
        c.fill(Brass, 0.34);
        for u in [-0.52, 0.52] {
            c.begin();
            c.mov(0., crown);
            c.quad(u * width, rim(u), u * width * 0.85, crown + 1.6);
            c.stroke(Brass, 0.90, 1.05, true);
        }
        c.line((0., crown - 2.1), (0., crown), Brass, 1., 1.6);
        let tie = eased(t, self.closes + 0.67, self.closes + 1.03);
        if tie > 0. {
            c.line((-3.1, 1.1), (-3.1 + 6.5 * tie, 0.), Ivory, tie, 1.85);
        }

        // Follow the dome to the rim, then fall from the rim's position at release.
        let release = self.closes + 0.22;
        let age = t - release;
        if age < 0.50 {
            let (fold, w, hem) = self.canopy(t.min(release));
            let slide = eased(t, 0.24, self.closes - 0.05);
            let u = 0.34 + 0.66 * slide;
            let curve = 2. * (1. - u) * u;
            let side = self.bead_side;
            let (control_x, control_y) = if side < 0. { (0.68, 0.9) } else { (0.65, 0.7) };
            let fall = age.max(0.);
            let x = side * (w * (curve * control_x + u * u) + 8.5 * fall);
            let surface = crown + (hem - crown) * u * u - curve * control_y * (1. - fold);
            let y = surface - 0.7 + 2.2 * slide + 67. * fall * fall;
            if t < 0.24 {
                let landing = eased(t, 0.02, 0.24);
                let height = y - 8. * (1. - landing);
                c.line(
                    (x + 1.2 * (1. - landing), height - 2.9 * (1. - landing)),
                    (x, height),
                    Silver,
                    0.92 * landing,
                    1.1,
                );
            }
            let size = eased(t, 0.18, 0.37) * (1. - eased(fall, 0.33, 0.50));
            c.ellipse(
                x - 1.15 * size,
                y - size,
                2.3 * size,
                (2.5 + fall * 2.) * size,
            );
            c.fill(Silver, 0.96);
        }
        c.restore();
    }
}

impl Umbrella {
    fn canopy(&self, t: f64) -> (f64, f64, f64) {
        let fold = eased(t, self.closes, self.closes + 0.87);
        let width = self.span * (1. - fold) + 4.6 * fold;
        let hem = -4.5 + 12.4 * fold;
        (fold, width, hem)
    }
}
