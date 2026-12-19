use avesd_core::overlay::content::{
    BridgeLiftReason, Change, Content, DetailTarget, MapLabel, Presentation, Trend, WebLabel,
};
use avesd_events::{rain::Intensity, weather::Transition};
use chrono::DateTime;
use chrono_tz::Tz;
use percent_encoding::{NON_ALPHANUMERIC, utf8_percent_encode};

#[derive(Default)]
pub struct Text {
    pub airline: Option<String>,
    pub rain: bool,
    pub summary: [String; 3],
    pub title: String,
    pub rows: Vec<(&'static str, String)>,
    pub link: Option<(&'static str, String)>,
}

fn link(target: DetailTarget) -> (&'static str, String) {
    match target {
        DetailTarget::Web { label, url } => (
            match label {
                WebLabel::Aircraft => "Track aircraft",
                WebLabel::SunPath => "View sun path",
                WebLabel::BridgeSchedule => "View lift schedule",
                WebLabel::BridgeStatus => "View bridge status",
                WebLabel::TideChart => "View tide chart",
            },
            url,
        ),
        DetailTarget::Weather {
            latitude,
            longitude,
        } => (
            "View local weather",
            format!("https://www.windy.com/{latitude}/{longitude}"),
        ),
        DetailTarget::Map {
            label,
            latitude,
            longitude,
            ..
        } => (
            match label {
                MapLabel::Bridge => "View bridge",
                MapLabel::Station => "View station",
            },
            format!(
                "https://www.openstreetmap.org/?mlat={latitude}&mlon={longitude}#map=16/{latitude}/{longitude}"
            ),
        ),
        DetailTarget::StationSearch { query } => (
            "Find station",
            format!(
                "https://www.openstreetmap.org/search?query={}",
                utf8_percent_encode(&query, NON_ALPHANUMERIC)
            ),
        ),
    }
}

fn intensity(value: Intensity) -> &'static str {
    match value {
        Intensity::None => "Dry",
        Intensity::Light => "Light rain",
        Intensity::Moderate => "Moderate rain",
        Intensity::Heavy => "Heavy rain",
    }
}

impl Text {
    pub fn new(content: Content) -> Self {
        let mut text = Text {
            link: content.detail_target.map(link),
            ..Text::default()
        };
        match content.presentation {
            Presentation::Note { summary, detail } => {
                text.summary[0] = summary.into();
                text.title = summary.into();
                if let Some(value) = detail {
                    text.rows.push(("Note", value.into()));
                }
            }
            Presentation::Flyover { flight: f } => {
                text.airline = Some(f.airline_code.as_deref().unwrap_or("✈").into());
                let from = f
                    .origin
                    .as_deref()
                    .or(f.callsign.as_deref())
                    .unwrap_or(&f.aircraft_id);
                text.summary[0] = f
                    .destination
                    .as_ref()
                    .map_or_else(|| from.into(), |to| format!("{from} → {to}"));
                if let Some(call) = &f.callsign
                    && call != from
                {
                    text.summary[1] = call.clone();
                }
                text.summary[2] = f.aircraft_type.clone().unwrap_or_default();
                text.title = f.airline_name.as_ref().unwrap_or(&f.aircraft_id).clone();
                for (label, field) in [
                    ("Flight", &f.flight_number),
                    ("From", &f.origin_name),
                    ("To", &f.destination_name),
                    ("Aircraft", &f.model),
                ] {
                    if let Some(value) = field {
                        text.rows.push((label, value.clone()));
                    }
                }
                if let Some(feet) = f.barometric_altitude_ft {
                    text.rows.push(("Altitude", format!("{feet:.0} ft")));
                }
                if let Some(speed) = f.ground_speed_kt.filter(|v| *v >= 0.) {
                    text.rows.push(("Speed", format!("{speed:.0} kt")));
                }
            }
            Presentation::Observation {
                place,
                clock,
                change,
            } => {
                text.summary[0] = place.place.split(',').next().unwrap_or_default().to_owned();
                text.title = place.place.clone();
                let timestamp = clock.as_ref().map(|c| c.timestamp);
                if let Some(clock) = clock
                    && let Some(local) =
                        DateTime::from_timestamp(clock.timestamp + clock.offset_seconds, 0)
                {
                    text.summary[2] = local.format("%H:%M").to_string();
                    text.rows.push((
                        "Local time",
                        format!("{}  {}", text.summary[2], place.time_zone),
                    ));
                }
                let dated = |t| {
                    let zone = place.time_zone.parse::<Tz>().ok()?;
                    Some(
                        DateTime::from_timestamp(t, 0)?
                            .with_timezone(&zone)
                            .format("%b %e, %H:%M %Z")
                            .to_string(),
                    )
                };
                text.rain = matches!(
                    change,
                    Change::Raining {} | Change::Rain { .. } | Change::RainReading { .. }
                );
                let rows = &mut text.rows;
                let count = rows.len();
                let summary = match change {
                    Change::Raining {} => "Raining",
                    Change::Weather { transition } => match transition {
                        Transition::Snowfall => "Snowfall",
                        Transition::ClearingAfterRain => "Clearing after rain",
                        Transition::RisingWind => "Wind picking up",
                    },
                    Change::Rain {
                        trend,
                        previous,
                        current,
                    } => {
                        rows.push((
                            "Rain",
                            format!("{} → {}", intensity(previous), intensity(current)),
                        ));
                        match (current, trend) {
                            (Intensity::None, _) => "Rain stopped",
                            (_, Trend::Intensifying) => "Rain picking up",
                            (_, Trend::Easing) => "Rain easing",
                            (_, Trend::Steady) => "Steady rain",
                        }
                    }
                    Change::RainReading {
                        intensity: value,
                        previous,
                    } => {
                        if previous {
                            rows.push(("Earlier", intensity(value).into()));
                            "Rain"
                        } else {
                            intensity(value)
                        }
                    }
                    Change::SunriseSame { daylight_minutes }
                    | Change::SunriseEarlier {
                        daylight_minutes, ..
                    }
                    | Change::SunriseLater {
                        daylight_minutes, ..
                    } => {
                        let delta = match change {
                            Change::SunriseEarlier { minutes, .. } => {
                                format!("{minutes} min earlier than yesterday")
                            }
                            Change::SunriseLater { minutes, .. } => {
                                format!("{minutes} min later than yesterday")
                            }
                            _ => "Within a minute of yesterday".into(),
                        };
                        rows.push(("Sunrise", delta));
                        if let Some(m) = daylight_minutes {
                            rows.push(("Daylight", format!("{} h {} min", m / 60, m % 60)));
                        }
                        "Sunrise"
                    }
                    Change::BridgeLift {
                        identifier,
                        reason,
                        vessel,
                        direction,
                    } => {
                        if let Some(name) = identifier {
                            text.title = format!("{name} · {}", place.place);
                        }
                        if let Some(reason) = reason {
                            let value = match reason {
                                BridgeLiftReason::RiverTraffic {} => "River traffic",
                                BridgeLiftReason::Reported { text } => text,
                            };
                            rows.push(("Reason", value.into()));
                        }
                        if let Some(value) = vessel {
                            rows.push(("Vessel", value.into()));
                        }
                        if let Some(value) = direction {
                            rows.push(("Direction", value.into()));
                        }
                        "Bridge lift"
                    }
                    Change::HighToFalling { ref next_tide }
                    | Change::LowToRising { ref next_tide } => {
                        let high = matches!(change, Change::HighToFalling { .. });
                        if let Some(next) = next_tide
                            && let Some(at) = dated(next.timestamp)
                        {
                            rows.push((if high { "Next low" } else { "Next high" }, at));
                            if let Some(range) = next.range_m {
                                rows.push(("Range", format!("{range:.2} m")));
                            }
                        }
                        if high { "Tide falling" } else { "Tide rising" }
                    }
                    Change::LastTrain {
                        line,
                        destination,
                        next_first_in_seconds,
                    } => {
                        rows.push(("Train", format!("{line} → {destination}")));
                        if let (Some(t), Some(gap)) = (timestamp, next_first_in_seconds)
                            && let Some(next) = dated(t + i64::from(gap))
                        {
                            rows.push(("First train", next));
                        }
                        "Last train"
                    }
                };
                text.summary[1] = summary.into();
                if rows.len() == count {
                    rows.push(("Event", summary.into()));
                }
            }
        }
        text
    }
}
