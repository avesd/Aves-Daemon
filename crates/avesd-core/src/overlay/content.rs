pub use super::detail_target::{DetailTarget, MapLabel, WebLabel};
use avesd_events::{
    Event, Payload, Place,
    bridge_lift::BridgeLift,
    flyover::Flyover,
    rain::{Intensity, Rain},
    sunrise::Sunrise,
    turning_tide::{Turn, TurningTide},
    weather::Transition,
};
use chrono_tz::{OffsetComponents, Tz};
use serde::Serialize;
use std::cmp::Ordering;

#[derive(Serialize)]
pub struct Content<'a> {
    pub presentation: Presentation<'a>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub detail_target: Option<DetailTarget<'a>>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Presentation<'a> {
    Flyover {
        flight: &'a Flyover,
    },
    Note {
        summary: &'a str,
        detail: Option<&'a str>,
    },
    Observation {
        place: &'a Place,
        clock: Option<Clock>,
        change: Change<'a>,
    },
}

#[derive(Serialize)]
pub struct Clock {
    pub timestamp: i64,
    pub offset_seconds: i64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Change<'a> {
    Raining {},
    Weather {
        transition: Transition,
    },
    Rain {
        trend: Trend,
        previous: Intensity,
        current: Intensity,
    },
    RainReading {
        intensity: Intensity,
        previous: bool,
    },
    SunriseSame {
        daylight_minutes: Option<u16>,
    },
    SunriseEarlier {
        minutes: u32,
        daylight_minutes: Option<u16>,
    },
    SunriseLater {
        minutes: u32,
        daylight_minutes: Option<u16>,
    },
    BridgeLift {
        identifier: Option<&'a str>,
        reason: Option<BridgeLiftReason<'a>>,
        vessel: Option<&'a str>,
        direction: Option<&'a str>,
    },
    HighToFalling {
        next_tide: Option<TidePrediction>,
    },
    LowToRising {
        next_tide: Option<TidePrediction>,
    },
    LastTrain {
        line: &'a str,
        destination: &'a str,
        next_first_in_seconds: Option<u32>,
    },
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub enum BridgeLiftReason<'a> {
    RiverTraffic {},
    Reported { text: &'a str },
}

#[derive(Serialize)]
pub struct TidePrediction {
    pub timestamp: i64,
    pub range_m: Option<f64>,
}

#[derive(Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Trend {
    Intensifying,
    Easing,
    Steady,
}

impl<'a> Content<'a> {
    pub fn new(event: &'a Event) -> Option<Self> {
        let observe = |place, change| Presentation::observation(event, place, change);
        let presentation = match &event.payload {
            Payload::Flyover(flight) => Presentation::Flyover { flight },
            Payload::Note(note) => {
                let summary = note.summary.trim();
                if summary.is_empty() {
                    return None;
                }
                Presentation::Note {
                    summary,
                    detail: note
                        .detail
                        .as_deref()
                        .map(str::trim)
                        .filter(|s| !s.is_empty()),
                }
            }
            Payload::Rain(rain) => observe(&rain.place, Change::rain(rain))?,
            Payload::Weather(weather) => observe(
                &weather.place,
                Change::Weather {
                    transition: weather.transition,
                },
            )?,
            Payload::Sunrise(sunrise) => observe(&sunrise.place, Change::sunrise(sunrise))?,
            Payload::BridgeLift(bridge) => observe(&bridge.place, Change::bridge_lift(bridge))?,
            Payload::TurningTide(tide) => observe(
                &tide.place,
                Change::turning_tide(tide, event.occurred_at.timestamp()),
            )?,
            Payload::LastTrain(train) => observe(
                &train.place,
                Change::LastTrain {
                    line: &train.line,
                    destination: train
                        .destination_name
                        .as_deref()
                        .unwrap_or(&train.destination),
                    next_first_in_seconds: train.next_first_in_seconds.filter(|&s| s > 0),
                },
            )?,
        };
        Some(Self {
            presentation,
            detail_target: DetailTarget::for_event(event),
        })
    }
}

impl<'a> Presentation<'a> {
    fn observation(event: &Event, place: &'a Place, change: Change<'a>) -> Option<Self> {
        let clock = if matches!(change, Change::Raining {}) {
            None
        } else {
            let zone = place.time_zone.parse::<Tz>().ok()?;
            let local = event.occurred_at.with_timezone(&zone);
            let offset = local.offset();
            Some(Clock {
                timestamp: local.timestamp(),
                offset_seconds: (offset.base_utc_offset() + offset.dst_offset()).num_seconds(),
            })
        };
        Some(Self::Observation {
            place,
            clock,
            change,
        })
    }
}

impl<'a> Change<'a> {
    fn rain(rain: &Rain) -> Self {
        match (rain.previous_intensity, rain.current_intensity) {
            (None, None) => Self::Raining {},
            (Some(previous), Some(current)) => {
                let trend = match current.cmp(&previous) {
                    Ordering::Greater => Trend::Intensifying,
                    Ordering::Less => Trend::Easing,
                    Ordering::Equal => Trend::Steady,
                };
                Self::Rain {
                    trend,
                    previous,
                    current,
                }
            }
            (Some(intensity), None) => Self::RainReading {
                intensity,
                previous: true,
            },
            (None, Some(intensity)) => Self::RainReading {
                intensity,
                previous: false,
            },
        }
    }

    fn sunrise(sunrise: &Sunrise) -> Self {
        let delta = sunrise.minutes_later_than_yesterday;
        let minutes = delta.unsigned_abs();
        let daylight_minutes = sunrise.daylight_minutes.filter(|&value| value <= 1440);
        match delta.cmp(&0) {
            Ordering::Equal => Self::SunriseSame { daylight_minutes },
            Ordering::Less => Self::SunriseEarlier {
                minutes,
                daylight_minutes,
            },
            Ordering::Greater => Self::SunriseLater {
                minutes,
                daylight_minutes,
            },
        }
    }

    fn bridge_lift(bridge: &'a BridgeLift) -> Self {
        let vessel = bridge
            .vessel
            .as_deref()
            .map(str::trim)
            .filter(|name| !name.is_empty() && !name.eq_ignore_ascii_case("vessel"));
        let reason = bridge.reason.trim();
        let reason = if reason.eq_ignore_ascii_case("river traffic")
            || reason.eq_ignore_ascii_case("vessel")
        {
            Some(BridgeLiftReason::RiverTraffic {})
        } else if reason.is_empty() || vessel.is_some_and(|name| name.eq_ignore_ascii_case(reason))
        {
            None
        } else {
            Some(BridgeLiftReason::Reported { text: reason })
        };
        let name = bridge.bridge.trim();
        Self::BridgeLift {
            identifier: (!name.is_empty() && !bridge.place.place.contains(name)).then_some(name),
            reason,
            vessel,
            direction: bridge.direction.as_deref(),
        }
    }

    fn turning_tide(tide: &TurningTide, occurred_at: i64) -> Self {
        let next_tide = tide.next_tide.as_ref().and_then(|next| {
            let timestamp = next.timestamp()?;
            (timestamp > occurred_at).then_some(TidePrediction {
                timestamp,
                range_m: next
                    .range_m
                    .filter(|&range| range.is_finite() && range >= 0.0),
            })
        });
        match tide.turn {
            Turn::HighToFalling => Self::HighToFalling { next_tide },
            Turn::LowToRising => Self::LowToRising { next_tide },
        }
    }
}
