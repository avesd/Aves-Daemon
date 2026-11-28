use super::{ClearingStyle, Effect, Samples, TrainBoard, WeatherEffect, rain::RainShower};
use avesd_events::{Payload, turning_tide::Turn, weather::Transition};

type Variant<'a> = (&'static str, &'a dyn Fn(u64, &str) -> Effect);

/// Bind the event's facts before a caller inspects or constructs any artwork.
fn with_variants<R>(payload: &Payload, visit: impl FnOnce(&[Variant<'_>]) -> R) -> R {
    let choices: &[Variant<'_>] = match payload {
        Payload::Note(_) => &[("original", &|_, _| Effect::Note)],
        Payload::Flyover(_) => &[("original", &|_, _| Effect::Flyover)],
        Payload::Rain(_) => &[("original", &|seed, _| Effect::Rain(RainShower::new(seed)))],
        Payload::Sunrise(_) => &[("original", &|_, _| Effect::Sunrise)],
        Payload::BridgeLift(_) => &[("original", &|_, _| Effect::BridgeLift)],
        Payload::TurningTide(event) => &[("original", &move |_, _| Effect::TurningTide {
            rising: matches!(event.turn, Turn::LowToRising),
        })],
        Payload::LastTrain(train) => &[("original", &move |_, time| {
            Effect::LastTrain(TrainBoard::new(train, time))
        })],
        Payload::Weather(weather) => match weather.transition {
            Transition::Snowfall => &[("original", &|seed, _| {
                Effect::Weather(WeatherEffect::snowfall(seed))
            })],
            Transition::RisingWind => &[("original", &|seed, _| {
                Effect::Weather(WeatherEffect::wind(seed))
            })],
            Transition::ClearingAfterRain => &[
                ("umbrella", &|seed, _| {
                    Effect::Weather(WeatherEffect::clearing(ClearingStyle::Umbrella, seed))
                }),
                ("sparrow", &|seed, _| {
                    Effect::Weather(WeatherEffect::clearing(ClearingStyle::Sparrow, seed))
                }),
                ("rainbow", &|seed, _| {
                    Effect::Weather(WeatherEffect::clearing(ClearingStyle::Rainbow, seed))
                }),
            ],
        },
    };
    visit(choices)
}

pub fn variant_key(payload: &Payload, index: usize) -> Option<&'static str> {
    with_variants(payload, |choices| choices.get(index).map(|&(key, _)| key))
}

pub(super) fn random(payload: &Payload, seed: u64, local_time: &str) -> Effect {
    with_variants(payload, |choices| {
        // Selection has its own stream. A named replay can reuse the exact motion seed.
        let (_, build) = choices[Samples(!seed).index(choices.len())];
        build(seed, local_time)
    })
}

pub fn named_effect(payload: &Payload, key: &str, seed: u64, local_time: &str) -> Option<Effect> {
    with_variants(payload, |choices| {
        let (_, build) = choices.iter().find(|(candidate, _)| *candidate == key)?;
        Some(build(seed, local_time))
    })
}
