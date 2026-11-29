mod clearing;
mod snowfall;
mod wind;

use super::{Effect, variants::Variant};
use crate::overlay::frame::{Canvas, eased};
use crate::random::Random;
use avesd_events::weather::Transition;

pub(super) fn variants(transition: Transition) -> &'static [Variant<'static>] {
    match transition {
        Transition::Snowfall => snowfall::VARIANTS,
        Transition::ClearingAfterRain => clearing::VARIANTS,
        Transition::RisingWind => wind::VARIANTS,
    }
}

pub(super) const CUES: [f64; 3] = [2.96, 3.18, 3.42];
const AT_REST: f64 = 2.78;

/// The last pose fits the icon slot and is shared by playback, hover and Reduce Motion.
trait DockingScene: Send + Sync {
    fn new(random: &mut Random) -> Self
    where
        Self: Sized;
    fn draw(&self, canvas: &mut Canvas, time: f64);
}

pub struct Illustration {
    scene: Box<dyn DockingScene>,
}

fn docking_scene<T: DockingScene + 'static>(seed: u64, _: &str) -> Effect {
    let drawing = T::new(&mut Random::new(seed));
    Effect::Weather(WeatherEffect::Illustration(Illustration {
        scene: Box::new(drawing),
    }))
}

pub enum WeatherEffect {
    Snowfall(snowfall::Snowfall),
    Illustration(Illustration),
    Wind(wind::Wind),
}

impl WeatherEffect {
    pub(super) fn icon(&self, c: &mut Canvas, t: f64, dismissal: f64) -> bool {
        let settled = t + (CUES[0] - t).max(0.) * dismissal;
        match self {
            Self::Snowfall(scene) => scene.icon(c, settled),
            Self::Wind(scene) => return scene.icon(c, settled),
            Self::Illustration(art) if t >= AT_REST || dismissal >= 1. => {
                art.scene.draw(c, AT_REST);
                return true;
            }
            Self::Illustration(art) if dismissal > 0. => {
                c.opacity(dismissal);
                art.scene.draw(c, AT_REST);
            }
            Self::Illustration(_) => {}
        }
        false
    }

    pub(super) fn scenery(&self, c: &mut Canvas, t: f64, room: f64) {
        let fade_end = CUES[0] + 0.12;
        let opacity = match self {
            Self::Illustration(_) if t >= AT_REST => return,
            Self::Illustration(_) => 1.,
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
            Self::Illustration(art) => art.scene.draw(c, t),
            Self::Wind(scene) => scene.scenery(c, t),
        }
        c.end_layer();
    }
}
