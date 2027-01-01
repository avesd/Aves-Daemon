use crate::language::{Language, Message as M};
use avesd_core::overlay::content::{
    BridgeLiftReason, Change, Content, DetailTarget, MapLabel, Presentation, Trend, WebLabel,
};
use avesd_events::{rain::Intensity, weather::Transition};
use chrono::{DateTime, Datelike, Timelike};
use chrono_tz::Tz;
use percent_encoding::{NON_ALPHANUMERIC, utf8_percent_encode};

#[derive(Default)]
pub struct Text {
    pub airline: Option<String>,
    pub rain: bool,
    pub note: Option<String>,
    pub summary: [String; 3],
    pub title: String,
    pub rows: Vec<(&'static str, String)>,
    pub link: Option<(&'static str, String)>,
}

fn link(target: DetailTarget, language: Language) -> (&'static str, String) {
    let t = |message| language.text(message);
    match target {
        DetailTarget::Web { label, url } => (
            match label {
                WebLabel::Aircraft => t(M::TrackAircraft),
                WebLabel::SunPath => t(M::SunPath),
                WebLabel::BridgeSchedule => t(M::BridgeSchedule),
                WebLabel::BridgeStatus => t(M::BridgeStatus),
                WebLabel::TideChart => t(M::TideChart),
            },
            url,
        ),
        DetailTarget::Weather {
            latitude,
            longitude,
        } => (
            t(M::Weather),
            format!("https://www.windy.com/{latitude}/{longitude}"),
        ),
        DetailTarget::Map {
            label,
            latitude,
            longitude,
            ..
        } => (
            match label {
                MapLabel::Bridge => t(M::BridgeMap),
                MapLabel::Station => t(M::StationMap),
            },
            format!(
                "https://www.openstreetmap.org/?mlat={latitude}&mlon={longitude}#map=16/{latitude}/{longitude}"
            ),
        ),
        DetailTarget::StationSearch { query } => (
            t(M::StationSearch),
            format!(
                "https://www.openstreetmap.org/search?query={}",
                utf8_percent_encode(&query, NON_ALPHANUMERIC)
            ),
        ),
    }
}

fn intensity(value: Intensity, language: Language) -> &'static str {
    let t = |message| language.text(message);
    match value {
        Intensity::None => t(M::Dry),
        Intensity::Light => t(M::LightRain),
        Intensity::Moderate => t(M::ModerateRain),
        Intensity::Heavy => t(M::HeavyRain),
    }
}

impl Text {
    pub fn new(content: Content, language: Language) -> Self {
        let t = |message| language.text(message);
        let intensity = |value| intensity(value, language);
        let mut text = Text {
            link: content.detail_target.map(|target| link(target, language)),
            ..Text::default()
        };
        match content.presentation {
            Presentation::Note { summary, detail } => {
                text.summary[0] = summary.into();
                text.note = Some(detail.unwrap_or(summary).into());
            }
            Presentation::Flyover { flight: f } => {
                text.airline = Some(f.airline_code.as_deref().unwrap_or("✈").into());
                text.summary[0] = match (&f.origin, &f.destination) {
                    (Some(from), Some(to)) => format!("{from} → {to}"),
                    (None, Some(to)) => format!("→ {to}"),
                    (Some(from), None) => from.clone(),
                    (None, None) => f.callsign.as_ref().unwrap_or(&f.aircraft_id).clone(),
                };
                if let Some(call) = &f.callsign
                    && call != &text.summary[0]
                {
                    text.summary[1] = call.clone();
                }
                text.summary[2] = f.aircraft_type.clone().unwrap_or_default();
                text.title = f.airline_name.as_ref().unwrap_or(&f.aircraft_id).clone();
                for (label, field) in [
                    (t(M::Flight), &f.flight_number),
                    (t(M::From), &f.origin_name),
                    (t(M::To), &f.destination_name),
                    (t(M::Aircraft), &f.model),
                ] {
                    if let Some(value) = field {
                        text.rows.push((label, value.clone()));
                    }
                }
                if let Some(feet) = f.barometric_altitude_ft {
                    text.rows.push((t(M::Altitude), format!("{feet:.0} ft")));
                }
                if let Some(speed) = f.ground_speed_kt.filter(|v| *v >= 0.) {
                    text.rows.push((t(M::Speed), format!("{speed:.0} kt")));
                }
            }
            Presentation::Observation {
                place,
                clock,
                change,
            } => {
                text.summary[0] = language.place_name(place).to_owned();
                text.title = place.place.clone();
                let timestamp = clock.as_ref().map(|c| c.timestamp);
                if let Some(clock) = clock
                    && let Some(local) =
                        DateTime::from_timestamp(clock.timestamp + clock.offset_seconds, 0)
                {
                    text.summary[2] = local.format("%H:%M").to_string();
                    text.rows.push((
                        t(M::LocalTime),
                        format!("{}  {}", text.summary[2], place.time_zone),
                    ));
                }
                let dated = |seconds| {
                    let zone = place.time_zone.parse::<Tz>().ok()?;
                    let local = DateTime::from_timestamp(seconds, 0)?.with_timezone(&zone);
                    let occurrence = DateTime::from_timestamp(timestamp?, 0)?.with_timezone(&zone);
                    let pattern = if local.year() == occurrence.year() {
                        t(M::DateFormat)
                    } else {
                        t(M::DateWithYear)
                    };
                    let clock = if local.second() == 0 { "%R" } else { "%T" };
                    Some(local.format(&pattern.replace("%H:%M", clock)).to_string())
                };
                text.rain = matches!(
                    change,
                    Change::Raining {} | Change::Rain { .. } | Change::RainReading { .. }
                );
                let rows = &mut text.rows;
                let count = rows.len();
                let summary = match change {
                    Change::Raining {} => t(M::Raining),
                    Change::Weather { transition } => match transition {
                        Transition::Snowfall => t(M::Snowfall),
                        Transition::ClearingAfterRain => t(M::Clearing),
                        Transition::RisingWind => t(M::Wind),
                    },
                    Change::Rain {
                        trend,
                        previous,
                        current,
                    } => {
                        rows.push((
                            t(M::Rain),
                            format!("{} → {}", intensity(previous), intensity(current)),
                        ));
                        match (current, trend) {
                            (Intensity::None, Trend::Steady) => t(M::Dry),
                            (Intensity::None, _) => t(M::RainStopped),
                            (_, Trend::Intensifying) => t(M::RainIncreasing),
                            (_, Trend::Easing) => t(M::RainEasing),
                            (_, Trend::Steady) => t(M::SteadyRain),
                        }
                    }
                    Change::RainReading {
                        intensity: value,
                        previous,
                    } => {
                        if previous {
                            rows.push((t(M::Earlier), intensity(value).into()));
                            t(M::Rain)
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
                                language.sunrise_delta(minutes, true)
                            }
                            Change::SunriseLater { minutes, .. } => {
                                language.sunrise_delta(minutes, false)
                            }
                            _ => t(M::SameTime).into(),
                        };
                        rows.push((t(M::Sunrise), delta));
                        if let Some(m) = daylight_minutes {
                            rows.push((t(M::Daylight), language.daylight(m)));
                        }
                        t(M::Sunrise)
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
                                BridgeLiftReason::RiverTraffic {} => t(M::Traffic),
                                BridgeLiftReason::Reported { text } => text,
                            };
                            rows.push((t(M::Reason), value.into()));
                        }
                        if let Some(value) = vessel {
                            rows.push((t(M::Vessel), value.into()));
                        }
                        if let Some(value) = direction {
                            let direction = match value.trim().to_ascii_lowercase().as_str() {
                                "upriver" => t(M::Upriver),
                                "downriver" => t(M::Downriver),
                                _ => value,
                            };
                            rows.push((t(M::Direction), direction.into()));
                        }
                        t(M::BridgeLift)
                    }
                    Change::HighToFalling { ref next_tide }
                    | Change::LowToRising { ref next_tide } => {
                        let high = matches!(change, Change::HighToFalling { .. });
                        if let Some(next) = next_tide
                            && let Some(at) = dated(next.timestamp)
                        {
                            rows.push((if high { t(M::NextLow) } else { t(M::NextHigh) }, at));
                            if let Some(range) = next.range_m {
                                rows.push((t(M::Range), format!("{range:.2} m")));
                            }
                        }
                        if high {
                            t(M::TideFalling)
                        } else {
                            t(M::TideRising)
                        }
                    }
                    Change::LastTrain {
                        line,
                        destination,
                        next_first_in_seconds,
                    } => {
                        rows.push((t(M::Train), format!("{line} → {destination}")));
                        if let (Some(departure), Some(gap)) = (timestamp, next_first_in_seconds)
                            && let Some(next) = dated(departure + i64::from(gap))
                        {
                            rows.push((t(M::FirstTrain), next));
                            let mut interval = format!("{}:{:02}", gap / 3600, gap / 60 % 60);
                            if gap % 60 != 0 {
                                interval.push_str(&format!(":{:02}", gap % 60));
                            }
                            rows.push((t(M::Interval), interval));
                        }
                        t(M::LastTrain)
                    }
                };
                text.summary[1] = summary.into();
                if rows.len() == count {
                    rows.push((t(M::Event), summary.into()));
                }
            }
        }
        text
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use avesd_events::Event;

    fn render(data: &[u8], locale: &str) -> Text {
        let event: Event = serde_json::from_slice(data).unwrap();
        Text::new(Content::new(&event).unwrap(), Language::from_locale(locale))
    }

    #[test]
    fn localized_events_follow_the_system_locale_and_keep_event_data() {
        let example = include_bytes!("../../../crates/avesd-events/fixtures/public/sunrise.json");
        for (tag, title, delta) in [
            ("en-US", "Sunrise", "1 min later than yesterday"),
            ("zh_Hans_CN", "日出", "比昨天晚 1 分钟"),
            ("es-MX", "Amanecer", "1 min después que ayer"),
            ("ja_JP.UTF-8", "日の出", "昨日より1分遅め"),
            ("fr", "Sunrise", "1 min later than yesterday"),
        ] {
            let event = render(example, tag);
            assert_eq!(event.title, "Lisbon, Portugal");
            assert_eq!(event.summary[1], title);
            assert!(
                event
                    .rows
                    .iter()
                    .any(|(label, value)| *label == title && value == delta)
            );
        }
    }

    #[test]
    fn partial_flight_and_unchanged_dry_readings_avoid_false_transitions() {
        let flight = render(br#"{"id":"flight","kind":"flyover","occurred_at":"2026-12-01T01:00:00Z","data":{"aircraft_id":"unknown","callsign":"UAL839","destination":"SYD"}}"#, "en");
        assert_eq!(flight.summary, ["→ SYD", "UAL839", ""]);
        assert!(flight.link.is_none());
        for (previous, expected) in [("none", "Dry"), ("light", "Rain stopped")] {
            let data = format!(
                r#"{{"id":"rain","kind":"rain","occurred_at":"2026-12-01T01:00:00Z","data":{{"place":"Kyoto","time_zone":"Asia/Tokyo","previous_intensity":"{previous}","current_intensity":"none"}}}}"#
            );
            assert_eq!(render(data.as_bytes(), "en").summary[1], expected);
        }
    }

    #[test]
    fn next_train_preserves_elapsed_seconds_and_station_year() {
        let train = render(br#"{"id":"train","kind":"last_train","occurred_at":"2026-12-31T14:59:00Z","data":{"place":"Ueno","time_zone":"Asia/Tokyo","station":"Ueno","line":"G","destination":"Asakusa","next_first_in_seconds":86461}}"#, "en");
        assert!(
            train
                .rows
                .iter()
                .any(|(_, value)| value.contains("2027") && value.contains("00:00:01"))
        );
        assert_eq!(train.rows.last().unwrap().1, "24:01:01");
    }

    #[test]
    fn compact_place_uses_the_locale_and_preserves_the_full_title() {
        let wind = render(
            include_bytes!("../../../crates/avesd-events/fixtures/public/rising_wind.json"),
            "es-419",
        );
        assert_eq!(wind.summary[0], "Singapur");
        assert_eq!(wind.title, "Singapore");
    }

    #[test]
    fn japanese_localizes_the_next_day_and_bridge_direction() {
        let train = render(
            include_bytes!("../../../crates/avesd-events/fixtures/public/last_train.json"),
            "ja",
        );
        assert_eq!(train.summary[0], "上野駅");
        assert_eq!(train.summary[1], "終電");
        assert!(
            train
                .rows
                .iter()
                .any(|(label, value)| *label == "次の始発" && value.starts_with("11月23日 05:15"))
        );
        let bridge = render(
            include_bytes!("../../../crates/avesd-events/fixtures/public/bridge_lift.json"),
            "ja-JP",
        );
        assert!(bridge.rows.contains(&("進行方向", "上流へ".into())));
        assert!(bridge.rows.contains(&("通航船舶", "Dixie Queen".into())));
        assert_eq!(bridge.link.unwrap().0, "開橋時刻を見る");
    }
}
