mod clearing;
mod snowfall;
mod wind;

use super::Samples;
use crate::overlay::frame::{Canvas, eased};
pub use clearing::ClearingStyle;

pub(super) const CUES: [f64; 3] = [2.96, 3.18, 3.42];

pub enum WeatherEffect {
    Snowfall(snowfall::Snowfall),
    Clearing(clearing::Clearing),
    Wind(wind::Wind),
}

impl WeatherEffect {
    pub fn clearing(style: ClearingStyle, seed: u64) -> Self {
        Self::Clearing(clearing::Clearing::new(style, &mut Samples(seed)))
    }

    pub(super) fn snowfall(seed: u64) -> Self {
        Self::Snowfall(snowfall::Snowfall::new(&mut Samples(seed)))
    }

    pub(super) fn wind(seed: u64) -> Self {
        Self::Wind(wind::Wind::new(&mut Samples(seed)))
    }

    pub(super) fn icon(&self, c: &mut Canvas, t: f64, dismissal: f64) {
        let settled = t + (CUES[0] - t).max(0.) * dismissal;
        match self {
            Self::Snowfall(scene) => scene.icon(c, settled),
            Self::Wind(scene) => scene.icon(c, settled),
            Self::Clearing(scene) if t >= clearing::AT_REST || dismissal >= 1. => {
                scene.draw(c, t.max(clearing::AT_REST));
            }
            Self::Clearing(scene) if dismissal > 0. => {
                c.opacity(dismissal);
                scene.draw(c, clearing::AT_REST);
            }
            Self::Clearing(_) => {}
        }
    }

    pub(super) fn scenery(&self, c: &mut Canvas, t: f64, room: f64) {
        let fade_end = CUES[0] + 0.12;
        let opacity = match self {
            Self::Clearing(_) if t >= clearing::AT_REST => return,
            Self::Clearing(_) => 1.,
            _ => 1. - eased(t, fade_end - 0.50, fade_end),
        };
        if t <= 0. || opacity <= 0. {
            return;
        }
        c.opacity(eased(t, 0., 0.28) * opacity);
        c.layer();
        c.rect(-12., -28., 12. + room.max(0.), 56.);
        c.clip();
        match self {
            Self::Snowfall(scene) => scene.scenery(c, t),
            Self::Clearing(scene) => scene.draw(c, t),
            Self::Wind(scene) => scene.scenery(c, t),
        }
        c.end_layer();
    }
}
