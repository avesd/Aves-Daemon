use super::{Effect, bridge_lift, flyover, last_train, note, rain, sunrise, turning_tide, weather};
use crate::random::Random;
use avesd_events::{Event, Payload};

pub(super) struct Variant<'a> {
    #[cfg(feature = "local-previews")]
    key: &'static str,
    build: &'a dyn Fn(u64) -> Effect,
}

impl<'a> Variant<'a> {
    pub(super) const fn new(_key: &'static str, build: &'a dyn Fn(u64) -> Effect) -> Self {
        Self {
            #[cfg(feature = "local-previews")]
            key: _key,
            build,
        }
    }

    pub(super) const fn original(build: &'a dyn Fn(u64) -> Effect) -> Self {
        Self::new("original", build)
    }
}

fn with_variants<R>(event: &Event, visit: impl FnOnce(&[Variant<'_>]) -> R) -> R {
    match &event.payload {
        Payload::Note(_) => visit(note::VARIANTS),
        Payload::Flyover(_) => visit(flyover::VARIANTS),
        Payload::Rain(event) => visit(rain::variants(event)),
        Payload::Sunrise(_) => visit(sunrise::VARIANTS),
        Payload::BridgeLift(_) => visit(bridge_lift::VARIANTS),
        Payload::TurningTide(tide) => turning_tide::with_variants(tide, visit),
        Payload::LastTrain(train) => last_train::with_variants(train, event.occurred_at, visit),
        Payload::Weather(event) => visit(weather::variants(event.transition)),
    }
}

#[cfg(feature = "local-previews")]
pub fn variant_keys(event: &Event) -> Vec<&'static str> {
    with_variants(event, |variants| variants.iter().map(|v| v.key).collect())
}

fn choose<'a, 'b>(variants: &'a [Variant<'b>], seed: u64) -> &'a Variant<'b> {
    // Choosing an illustration leaves its motion stream at the original seed.
    Random::new(!seed)
        .choose(variants)
        .expect("every event has artwork")
}

pub(super) fn random(event: &Event, seed: u64) -> Effect {
    with_variants(event, |variants| (choose(variants, seed).build)(seed))
}

#[cfg(feature = "local-previews")]
pub fn selected_variant_key(event: &Event, seed: u64) -> &'static str {
    with_variants(event, |variants| choose(variants, seed).key)
}

#[cfg(feature = "local-previews")]
pub fn named_effect(event: &Event, key: &str, seed: u64) -> Option<Effect> {
    with_variants(event, |variants| {
        let variant = variants.iter().find(|v| v.key == key)?;
        Some((variant.build)(seed))
    })
}
