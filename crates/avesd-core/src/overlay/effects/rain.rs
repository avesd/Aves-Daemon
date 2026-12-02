mod ripple;
mod umbrella;
mod window;

pub use ripple::{RainDrop, RainFrame, RainShape, RainShower, ShapeKind};

use super::{Effect, variants::Variant};
use avesd_events::rain::{Intensity, Rain};

const DRY: &[Variant<'static>] = &[Variant::original(&|_| Effect::Still)];
const SHOWERS: &[Variant<'static>] = &[
    Variant::original(&|seed| Effect::Rain(RainShower::new(seed))),
    Variant::new("window_beads", &|_| window::ART.play(false)),
    Variant::new("umbrella_splash", &|_| umbrella::ART.play(false)),
];

pub(super) fn variants(rain: &Rain) -> &'static [Variant<'static>] {
    if rain.current_intensity == Some(Intensity::None) {
        DRY
    } else {
        SHOWERS
    }
}
