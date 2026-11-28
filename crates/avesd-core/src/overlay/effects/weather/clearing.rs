mod rainbow;
mod sparrow;
mod umbrella;

use crate::overlay::{effects::Samples, frame::Canvas};

pub(super) const AT_REST: f64 = 2.78;

#[derive(Clone, Copy)]
pub enum ClearingStyle {
    Umbrella,
    Sparrow,
    Rainbow,
}

pub enum Clearing {
    Umbrella(umbrella::Umbrella),
    Sparrow(sparrow::Sparrow),
    Rainbow(rainbow::Rainbow),
}

impl Clearing {
    pub(super) fn new(style: ClearingStyle, random: &mut Samples) -> Self {
        match style {
            ClearingStyle::Umbrella => Self::Umbrella(umbrella::Umbrella::new(random)),
            ClearingStyle::Sparrow => Self::Sparrow(sparrow::Sparrow::new(random)),
            ClearingStyle::Rainbow => Self::Rainbow(rainbow::Rainbow::new(random)),
        }
    }

    pub(super) fn draw(&self, c: &mut Canvas, t: f64) {
        match self {
            Self::Umbrella(scene) => scene.draw(c, t),
            Self::Sparrow(scene) => scene.draw(c, t),
            Self::Rainbow(scene) => scene.draw(c, t),
        }
    }
}
