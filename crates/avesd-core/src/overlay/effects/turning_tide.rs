mod mooring;
mod pool;
mod shell;
mod steps;

use super::{Effect, variants::Variant};
use avesd_events::turning_tide::{Turn, TurningTide};
pub(super) use mooring::draw;

pub(super) fn with_variants<R>(tide: &TurningTide, visit: impl FnOnce(&[Variant<'_>]) -> R) -> R {
    let rising = matches!(tide.turn, Turn::LowToRising);
    visit(&[
        Variant::original(&|_, _| Effect::TurningTide { rising }),
        Variant::new("harbor_steps", &|_, _| steps::ART.play(rising)),
        Variant::new("tidal_shell", &|_, _| shell::ART.play(rising)),
        Variant::new("rock_pool", &|_, _| pool::ART.play(rising)),
    ])
}
