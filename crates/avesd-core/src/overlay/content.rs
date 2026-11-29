use super::detail_target::DetailTarget;
use avesd_events::{
    Event, Payload, Place, flyover::Flyover, rain::Intensity, turning_tide::Turn,
    weather::Transition,
};
use chrono_tz::{OffsetComponents, Tz};
use serde::Serialize;
use std::cmp::Ordering;

#[derive(Serialize)]
pub struct Content<'a> {
    presentation: Presentation<'a>,
    #[serde(skip_serializing_if = "Option::is_none")]
    detail_target: Option<DetailTarget<'a>>,
    #[serde(skip)]
    pub timetable: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
enum Presentation<'a> {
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
struct Clock {
    timestamp: i64,
    offset_seconds: i64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
enum Change<'a> {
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
enum BridgeLiftReason<'a> {
    RiverTraffic {},
    Reported { text: &'a str },
}

#[derive(Serialize)]
struct TidePrediction {
    timestamp: i64,
    range_m: Option<f64>,
}

#[derive(Serialize)]
#[serde(rename_all = "lowercase")]
enum Trend {
    Intensifying,
    Easing,
    Steady,
}

impl<'a> Content<'a> {
    pub fn new(event: &'a Event) -> Option<Self> {
        let mut timetable = String::new();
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
            payload => {
                let (place, change) = match payload {
                    Payload::Rain(r) => {
                        let change = match (r.previous_intensity, r.current_intensity) {
                            (None, None) => Change::Raining {},
                            (Some(previous), Some(current)) => {
                                let trend = match current.cmp(&previous) {
                                    Ordering::Greater => Trend::Intensifying,
                                    Ordering::Less => Trend::Easing,
                                    Ordering::Equal => Trend::Steady,
                                };
                                Change::Rain {
                                    trend,
                                    previous,
                                    current,
                                }
                            }
                            (Some(intensity), None) => Change::RainReading {
                                intensity,
                                previous: true,
                            },
                            (None, Some(intensity)) => Change::RainReading {
                                intensity,
                                previous: false,
                            },
                        };
                        (&r.place, change)
                    }
                    Payload::Weather(w) => (
                        &w.place,
                        Change::Weather {
                            transition: w.transition,
                        },
                    ),
                    Payload::Sunrise(s) => {
                        let delta = s.minutes_later_than_yesterday;
                        let minutes = delta.unsigned_abs();
                        let daylight_minutes = s.daylight_minutes.filter(|&value| value <= 1440);
                        let change = match delta.cmp(&0) {
                            Ordering::Equal => Change::SunriseSame { daylight_minutes },
                            Ordering::Less => Change::SunriseEarlier {
                                minutes,
                                daylight_minutes,
                            },
                            Ordering::Greater => Change::SunriseLater {
                                minutes,
                                daylight_minutes,
                            },
                        };
                        (&s.place, change)
                    }
                    Payload::BridgeLift(b) => {
                        let vessel = b.vessel.as_deref().map(str::trim).filter(|name| {
                            !name.is_empty() && !name.eq_ignore_ascii_case("vessel")
                        });
                        let reason = b.reason.trim();
                        let reason = if reason.eq_ignore_ascii_case("river traffic")
                            || reason.eq_ignore_ascii_case("vessel")
                        {
                            Some(BridgeLiftReason::RiverTraffic {})
                        } else if reason.is_empty()
                            || vessel.is_some_and(|name| name.eq_ignore_ascii_case(reason))
                        {
                            None
                        } else {
                            Some(BridgeLiftReason::Reported { text: reason })
                        };
                        (
                            &b.place,
                            Change::BridgeLift {
                                reason,
                                vessel,
                                direction: b.direction.as_deref(),
                            },
                        )
                    }
                    Payload::TurningTide(t) => {
                        let next_tide = t.next_tide.as_ref().and_then(|next| {
                            let timestamp = next.timestamp()?;
                            (timestamp > event.occurred_at.timestamp()).then_some(TidePrediction {
                                timestamp,
                                range_m: next
                                    .range_m
                                    .filter(|&range| range.is_finite() && range >= 0.0),
                            })
                        });
                        (
                            &t.place,
                            match t.turn {
                                Turn::HighToFalling => Change::HighToFalling { next_tide },
                                Turn::LowToRising => Change::LowToRising { next_tide },
                            },
                        )
                    }
                    Payload::LastTrain(t) => (
                        &t.place,
                        Change::LastTrain {
                            line: &t.line,
                            destination: t.destination_name.as_deref().unwrap_or(&t.destination),
                            next_first_in_seconds: t.next_first_in_seconds.filter(|&s| s > 0),
                        },
                    ),
                    Payload::Flyover(_) | Payload::Note(_) => unreachable!(),
                };
                let clock = if matches!(change, Change::Raining {}) {
                    None
                } else {
                    let zone = place.time_zone.parse::<Tz>().ok()?;
                    let local = event.occurred_at.with_timezone(&zone);
                    if matches!(change, Change::LastTrain { .. }) {
                        timetable = local.format("%H:%M").to_string();
                    }
                    let offset = local.offset();
                    Some(Clock {
                        timestamp: local.timestamp(),
                        offset_seconds: (offset.base_utc_offset() + offset.dst_offset())
                            .num_seconds(),
                    })
                };
                Presentation::Observation {
                    place,
                    clock,
                    change,
                }
            }
        };
        Some(Self {
            presentation,
            detail_target: DetailTarget::for_event(event),
            timetable,
        })
    }
}
