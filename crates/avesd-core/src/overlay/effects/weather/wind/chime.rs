use super::{AT_REST, DockingScene};
use crate::{
    overlay::frame::{Canvas, Ink::*, eased, mix, oval},
    random::Random,
};

pub(super) struct Chime {
    gust: f64,
    swing: f64,
}

impl DockingScene for Chime {
    fn new(random: &mut Random) -> Self {
        Self {
            gust: random.range(0.84, 0.98),
            swing: random.range(0.93, 1.08),
        }
    }

    fn draw(&self, c: &mut Canvas, t: f64) {
        let dock = eased(t, 1.99, AT_REST);
        let reach = eased(t, 0., 0.52);
        let roof = 1. - eased(t, 1.82, 2.57);
        if roof > 0. {
            c.save();
            c.opacity(roof);
            c.rect(6. - 18. * reach, -25., 78. * reach, 9.);
            c.clip();
            c.begin();
            c.mov(-12., -22.);
            c.quad(65., -22., 24., -25.);
            c.to(66.5, -20.);
            c.quad(-12., -18.8, 20., -21.7);
            c.close();
            c.fill(Slate, 1.);
            c.stroke(Silver, 0.76, 0.7, true);
            c.line((36., -20.8), (40.8, -17.9), Silver, 0.52, 0.72);
            c.line((40.8, -17.9), (46., -20.9), Silver, 0.52, 0.72);
            c.restore();
        }
        let hook = eased(t, 0.06, 0.26);
        if hook == 0. {
            return;
        }
        let wind = t - self.gust;
        let shell = self.swing
            * (-0.32 * eased(wind, 0.22, 0.59) + 0.47 * eased(wind, 0.59, 0.93)
                - 0.21 * eased(wind, 0.93, 1.23)
                + 0.06 * eased(wind, 1.23, 1.52));
        let clapper = -0.67 * eased(wind, 0.10, 0.40) + 0.96 * eased(wind, 0.40, 0.77)
            - 0.41 * eased(wind, 0.77, 1.07)
            + 0.12 * eased(wind, 1.07, 1.4);
        let paper = -0.16
            + self.swing
                * (-1.04 * eased(wind, 0., 0.33) + 0.86 * eased(wind, 0.39, 0.82)
                    - 0.34 * eased(wind, 0.85, 1.13)
                    + 0.20 * eased(wind, 1.16, 1.51));
        let zoom = mix(1.18, 0.49, dock);
        c.save();
        c.translate(6. * (1. - dock), -0.7 * (1. - dock));
        c.scale(zoom, zoom);
        c.ellipse(-1.1, -17.8, 2.2, 3.0 * hook);
        c.stroke(Brass, hook, 0.96, true);
        let drop = eased(t, 0.16, 0.69);
        if drop > 0. {
            // The roof edge masks the glass as the suspension cord pays out.
            c.rect(-17., -15.2, 55., 47.);
            c.clip();
            c.translate(0., -15.2);
            c.rotate(shell);
            let crown = mix(-13.0, 3.6, drop) + 0.7 * (eased(t, 0.53, 0.72) - eased(t, 0.72, 0.90));
            c.line((0., 0.), (0., crown), Ivory, 0.96, 0.84);
            c.translate(0., crown);
            glass(c, shell);
            let unroll = eased(t, 0.53, 0.96);
            c.translate(0., 4.2);
            c.rotate(clapper);
            c.line((0., 0.), (0., 8.5), Ivory, 0.88, 0.78);
            oval(c, 0., 8.5, 1.45, 1.35, Brass, 1.);
            c.translate(0., 9.45);
            c.rotate(paper - shell - clapper);
            if unroll > 0. {
                c.scale(1., unroll);
                c.line((0., -0.2), (0., 3.1), Silver, 1., 0.8);
                c.face(
                    &[(-2.4, 3.), (2.65, 3.), (3.0, 13.8), (-1.7, 15.)],
                    Coral,
                    1.,
                    Some(Ivory),
                );
                c.line((-0.45, 5.4), (-0.13, 11.3), Brick, 0.98, 0.87);
                c.line((1.0, 6.7), (1.1, 8.6), Brick, 0.83, 0.65);
            }
        }
        c.restore();
    }
}

fn glass(c: &mut Canvas, tilt: f64) {
    c.begin();
    c.mov(-7.2, 12.5);
    c.quad(-1.1, 0.2, -7.5, 2.7);
    c.quad(1.1, 0.2, 0., -0.35);
    c.quad(7.2, 12.5, 7.6, 2.5);
    c.quad(-7.2, 12.5, 0., 15.2);
    c.close();
    c.fill(Sky, 0.40);
    c.stroke(Ivory, 1., 1., true);
    c.begin();
    c.mov(-7.1, 11.7);
    c.quad(7.1, 11.7, 0., 14.1);
    c.stroke(Sky, 0.98, 0.85, true);
    c.begin();
    c.mov(-5.6, 8.4);
    c.quad(-3.0 + tilt, 3.0, -5.3, 5.);
    c.stroke(Ivory, 0.96, 0.95, true);
    c.begin();
    c.mov(2.9, 3.3);
    c.quad(4.9, 6.8, 4.4, 4.3);
    c.stroke(Sky, 0.86, 0.67, true);
}
