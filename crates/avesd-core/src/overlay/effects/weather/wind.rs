mod chime;
mod kite;
mod pinwheel;
mod tracks;

use super::{AT_REST, DockingScene, Variant, WeatherEffect, docking_scene};
use crate::overlay::frame::{Canvas, Ink::*, eased};
use crate::{overlay::effects::Effect, random::Random};
use std::f64::consts::TAU;

const GUST_SETTLE: f64 = 1.75;
const HEM_LAG: f64 = 0.55;

pub(super) const VARIANTS: &[Variant<'static>] = &[
    Variant::new("windsock_reeds", &|seed, _| {
        Effect::Weather(WeatherEffect::Wind(Wind::new(&mut Random::new(seed))))
    }),
    Variant::new("wind_chime", &docking_scene::<chime::Chime>),
    Variant::new("paper_pinwheel", &docking_scene::<pinwheel::Pinwheel>),
    Variant::new("kite_line", &docking_scene::<kite::Kite>),
    Variant::new("shorebird_tracks", &docking_scene::<tracks::Tracks>),
];

struct Reed {
    x: f64,
    height: f64,
    tip: f64,
}

pub struct Wind {
    onset: f64,
    strength: f64,
    rhythm: f64,
    flight: f64,
    lift: f64,
    reeds: [Reed; 5],
}

fn seed(c: &mut Canvas, x: f64, y: f64, angle: f64) {
    c.save();
    c.translate(x, y);
    c.rotate(angle);
    c.begin();
    c.mov(0., 0.);
    c.quad(5.7, -2.4, 1.4, -3.5);
    c.quad(0., 0., 4.1, -0.1);
    c.close();
    c.fill(Ivory, 0.97);
    c.line((-1.5, 0.6), (1.6, -0.6), Brass, 1., 0.75);
    c.restore();
}

impl Wind {
    pub(super) fn new(random: &mut Random) -> Self {
        Self {
            onset: random.range(0.82, 0.99),
            strength: random.range(0.68, 1.05),
            rhythm: random.range(4.3, 7.0),
            flight: random.range(28., 46.),
            lift: random.range(8., 19.),
            reeds: std::array::from_fn(|i| Reed {
                x: 17. + 13. * i as f64 + random.range(-2.7, 2.7),
                height: random.range(14.4, 24.),
                tip: random.range(-4.3, 2.5),
            }),
        }
    }

    fn gust(&self, t: f64) -> f64 {
        let rise = eased(t, self.onset, self.onset + 0.68);
        let settle = 1. - eased(t, self.onset + 0.68, self.onset + GUST_SETTLE);
        rise * (1. + 0.19 * ((t - self.onset - 0.45) * self.rhythm).sin() * settle)
    }

    pub(super) fn icon(&self, c: &mut Canvas, t: f64) -> bool {
        if t <= 0. {
            return false;
        }
        let mast_top = 8.6 - 17. * eased(t, 0., 0.46);
        c.line((-6.6, 8.6), (-6.6, mast_top), Silver, 1., 1.25);
        let foot = eased(t, 0., 0.19);
        c.line(
            (-6.6 - 1.8 * foot, 8.6),
            (-6.6 + 2.0 * foot, 8.6),
            Ivory,
            0.92,
            0.95,
        );
        c.ellipse(-7.7, mast_top - 0.8, 2.2, 2.2);
        c.fill(Brass, 0.85 + 0.12 * self.gust(t).min(1.));
        let cloth = eased(t, 0.40, 0.88);
        if cloth == 0. {
            return false;
        }
        let section = |u: f64| {
            let wind = self.gust(t - 0.16 * u);
            let x = -5.4 + (5.1 + 8.1 * wind) * u;
            let ripple = 0.92 * u * u * (self.gust(t - 0.22 * u) - self.gust(t - HEM_LAG * u));
            let y =
                -5.4 + (11.6 - 11.4 * wind) * u + 1.3 * (u * std::f64::consts::PI).sin() + ripple;
            let dx = 5.1 + 8.1 * wind;
            let dy = 11.6 - 11.4 * wind;
            let length = dx.hypot(dy);
            let width = (2.65 - 1.5 * u) * eased(cloth, 0., 0.22);
            let normal = (-dy / length * width, dx / length * width);
            ((x - normal.0, y - normal.1), (x + normal.0, y + normal.1))
        };
        c.line((-6.6, -7.2), (-5.0, -6.3), Brass, cloth, 0.95);
        let (upper, lower) = section(0.);
        let mut last = (upper, lower);
        for i in 1..=4 {
            let next = section(cloth * i as f64 / 4.);
            c.face(
                &[last.0, next.0, next.1, last.1],
                if i % 2 == 0 { Brick } else { Ivory },
                1.,
                Some(Silver),
            );
            last = next;
        }
        c.line(last.0, last.1, Ivory, 0.88, 0.72);
        c.begin();
        c.mov(upper.0, upper.1);
        c.quad(lower.0, lower.1, -7.0, -5.0);
        c.stroke(Brass, cloth, 0.78, true);
        t >= self.onset + GUST_SETTLE + HEM_LAG
    }

    fn delay(stem: &Reed) -> f64 {
        stem.x * 0.006 + (stem.height - 14.4) * 0.009
    }

    fn tip(&self, stem: &Reed, t: f64) -> (f64, f64) {
        let local = t - Self::delay(stem);
        let spring = ((local - self.onset - 0.68) / 0.74).clamp(0., 1.);
        let rebound = (spring * TAU).sin() * (1. - spring).powi(2) * stem.height / 140.;
        let bend = self.strength * (self.gust(local) + rebound);
        (
            stem.x + stem.tip + stem.height * 0.83 * bend,
            12. - stem.height * (1. - 0.30 * bend * bend),
        )
    }

    pub(super) fn scenery(&self, c: &mut Canvas, t: f64) {
        let first = self.reeds[0].x;
        let last = self.reeds[4].x;
        let bank_start = first - 6.;
        let bank_front = bank_start + (last + 20. - bank_start) * eased(t, 0.22, 1.13);
        if bank_front <= bank_start {
            return;
        }
        c.save();
        c.rect(bank_start, 10., bank_front - bank_start, 6.);
        c.clip();
        c.begin();
        c.mov(first - 5., 13.2);
        c.quad(last + 6.5, 13.2, (first + last) / 2., 11.4);
        c.stroke(Slate, 0.94, 1.0, true);
        c.restore();
        for (i, stem) in self.reeds.iter().enumerate() {
            let entry = eased(bank_front, stem.x, stem.x + 16.);
            if entry == 0. {
                continue;
            }
            c.save();
            c.translate(stem.x, 12.);
            c.scale(entry, entry);
            c.translate(-stem.x, -12.);
            let (x, y) = self.tip(stem, t);
            c.begin();
            c.mov(stem.x, 12.);
            c.quad(x, y, stem.x - 0.4, y + 3.5);
            c.stroke(Silver, 0.97, 1.15, true);
            let bend = (x - stem.x) / stem.height;
            c.begin();
            c.mov(stem.x + 0.5, 10.);
            c.quad(stem.x - 4.3 + 8. * bend, 1.1, stem.x - 0.8, 4.5);
            c.quad(stem.x + 0.5, 10., stem.x - 4.3 + 2. * bend, 5.);
            c.close();
            c.fill(Silver, 0.78);
            c.save();
            c.translate(x, y);
            c.rotate(0.12 + 0.85 * bend);
            c.begin();
            c.mov(0., 1.1);
            c.quad(-0.15, -5.1, -3.1, -0.9);
            c.quad(0., 1.1, 2.7, -2.6);
            c.close();
            c.fill(if i % 2 == 0 { Brass } else { Silver }, 1.);
            c.line((-0.1, -3.9), (-0.4, -6.2), Ivory, 0.82, 0.70);
            c.line((0.25, -2.), (2.2, -4.7), Silver, 0.82, 0.72);
            c.restore();
            if i == self.reeds.len() - 1 {
                self.winged_seed(c, stem, t);
            }
            c.restore();
        }
    }

    fn winged_seed(&self, c: &mut Canvas, stem: &Reed, t: f64) {
        let release = self.onset + Self::delay(stem) + 0.72;
        let p = ((t - release) / 0.90).clamp(0., 1.);
        if p >= 1. {
            return;
        }
        // Briefly follow the springing head as the wind takes the seed's weight.
        let (x, y) = self.tip(stem, release.min(t) + 0.12 * (1. - (-7.5 * p).exp()));
        let drift = p * (1. - (-5. * p).exp());
        let bend = (x - stem.x) / stem.height;
        let (tip_dx, tip_dy) = (0.12 + 0.85 * bend).sin_cos();
        c.save();
        c.opacity(1. - eased(p, 0.76, 1.));
        seed(
            c,
            x + 4.7 * tip_dx + self.flight * drift,
            y - 4.7 * tip_dy - self.lift * (drift * 2.05).sin() + 4. * drift * drift,
            -0.58 + 0.62 * bend + 1.32 * drift + 0.26 * (TAU * drift).sin(),
        );
        c.restore();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::overlay::{effects::Layout, playback::Playback};

    #[test]
    fn a_partially_revealed_icon_finishes_before_it_is_reused() {
        let playback = |reduced| {
            Playback::with_effect(
                docking_scene::<chime::Chime>(42, ""),
                42,
                reduced,
                3000.,
                Layout {
                    width: 368.,
                    anchor_x: 65.,
                },
            )
        };
        let resting = playback(true).icon;
        let mut hovered = playback(false);
        hovered.advance(250., true);
        hovered.advance(450., true);
        assert!(!hovered.icon.0.is_empty() && hovered.icon.0 != resting.0);
        hovered.advance(900., true);
        assert_eq!(hovered.icon.0, resting.0);

        let mut normal = playback(false);
        normal.advance(2800., false);
        assert_eq!(normal.icon.0, resting.0);
        let fields = normal.panel.fields;
        let changes = normal.advance_changes(3600., false);
        assert!(changes.panel && !changes.icon && !changes.scenery);
        assert_ne!(normal.panel.fields, fields);
        assert_eq!(normal.icon.0, resting.0);
    }
}
