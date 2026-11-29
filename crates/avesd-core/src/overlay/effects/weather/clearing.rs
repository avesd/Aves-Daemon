mod rainbow;
mod sparrow;
mod umbrella;

use super::{Variant, WeatherEffect};
use crate::{
    overlay::{effects::Effect, frame::Canvas},
    random::Random,
};

pub(super) const AT_REST: f64 = 2.78;

pub(super) const VARIANTS: &[Variant<'static>] = &[
    Variant::new("umbrella", &build::<umbrella::Umbrella>),
    Variant::new("sparrow", &build::<sparrow::Sparrow>),
    Variant::new("rainbow", &build::<rainbow::Rainbow>),
];

trait Drawing: Send + Sync {
    fn new(random: &mut Random) -> Self
    where
        Self: Sized;
    fn draw(&self, canvas: &mut Canvas, time: f64);
}

pub struct Clearing(Box<dyn Drawing>);

fn build<T: Drawing + 'static>(seed: u64, _: &str) -> Effect {
    let drawing = T::new(&mut Random::new(seed));
    Effect::Weather(WeatherEffect::Clearing(Clearing(Box::new(drawing))))
}

impl Clearing {
    pub(super) fn draw(&self, canvas: &mut Canvas, time: f64) {
        self.0.draw(canvas, time);
    }
}
