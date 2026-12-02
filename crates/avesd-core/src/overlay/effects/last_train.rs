mod france;
mod germany;
mod japan;
mod korea;
mod long_island;

use super::super::frame::{Canvas, Ink, Ink::*, eased};
use super::{Effect, variants::Variant};
use avesd_events::last_train::LastTrain;
use chrono::{DateTime, FixedOffset, NaiveTime, Timelike};
use chrono_tz::Tz;

pub(super) fn with_variants<R>(
    train: &LastTrain,
    departure: DateTime<FixedOffset>,
    visit: impl FnOnce(&[Variant<'_>]) -> R,
) -> R {
    visit(&[Variant::original(&|_| {
        let board = match train.place.time_zone.parse::<Tz>() {
            Ok(zone) => TrainBoard::new(train, departure.with_timezone(&zone).time()),
            Err(_) => TrainBoard::Unmarked,
        };
        Effect::LastTrain(board)
    })])
}

pub enum TrainBoard {
    Japan { name: String, time: String },
    Korea(String),
    France { minutes: u16, time: String },
    Germany,
    LongIsland(String),
    Unmarked,
}

impl TrainBoard {
    fn new(train: &LastTrain, time: NaiveTime) -> Self {
        let display = || time.format("%H:%M").to_string();
        match train.rail_region.as_deref() {
            Some("JP") => Self::Japan {
                name: japan::board_name(&train.destination).to_owned(),
                time: display(),
            },
            Some("KR") => Self::Korea(display()),
            Some("FR") => Self::France {
                minutes: (time.hour() * 60 + time.minute()) as u16,
                time: display(),
            },
            Some("DE") => Self::Germany,
            Some("US-NY") => Self::LongIsland(display()),
            _ => Self::Unmarked,
        }
    }

    pub(super) fn icon(&self, c: &mut Canvas, t: f64) {
        match self {
            Self::Japan { .. } => japan::icon(c, t),
            Self::Korea(_) => korea::icon(c, t),
            Self::France { minutes, .. } => france::icon(c, t, *minutes),
            Self::Germany => germany::icon(c),
            Self::LongIsland(_) => long_island::icon(c, t),
            Self::Unmarked => {
                c.round_rect(-6.5, -8., 13., 14., 3.);
                c.stroke(Silver, 1., 1.2, true);
                c.round_rect(-4.5, -5.5, 9., 5., 1.);
                c.fill(Silver, 0.9);
                for x in [-3.5, 3.5] {
                    c.ellipse(x - 0.9, 2., 1.8, 1.8);
                    c.fill(Ivory, 1.);
                    c.line((x, 6.), (x * 1.65, 8.5), Silver, 1., 1.);
                }
            }
        }
    }

    pub(super) fn scenery(&self, c: &mut Canvas, t: f64, variation: f64) {
        if t <= 0. || t >= 2.60 {
            return;
        }
        c.opacity(eased(t, 0., 0.24) * (1. - eased(t, 2.21, 2.60)));
        c.layer();
        match self {
            Self::Japan { name, time } => japan::scenery(c, t, variation, name, time),
            Self::Korea(time) => korea::scenery(c, t, time),
            Self::France { time, .. } => france::scenery(c, t, time),
            Self::Germany => germany::scenery(c, t),
            Self::LongIsland(time) => long_island::scenery(c, t, time),
            Self::Unmarked => {}
        }
        c.end_layer();
    }
}

fn lettering(c: &mut Canvas, text: &str, at: (f64, f64), size: f64, advance: f64, ink: Ink) {
    c.save();
    c.translate(at.0, at.1);
    for ch in text.chars() {
        c.glyph(ch, size, ink);
        c.translate(advance, 0.);
    }
    c.restore();
}

#[cfg(test)]
mod tests {
    use super::*;
    use avesd_events::Place;

    #[test]
    fn selects_the_board_from_the_rail_region() {
        let mut train = LastTrain {
            place: Place {
                place: "Central".into(),
                time_zone: "Asia/Tokyo".into(),
                local_name: None,
            },
            rail_region: None,
            station: "Central".into(),
            line: "Local".into(),
            destination: "West End".into(),
            destination_name: None,
            next_first_in_seconds: None,
        };
        for region in [
            Some("JP"),
            Some("KR"),
            Some("FR"),
            Some("DE"),
            Some("US-NY"),
            None,
            Some("?"),
        ] {
            train.rail_region = region.map(str::to_owned);
            let board = TrainBoard::new(&train, NaiveTime::from_hms_opt(23, 54, 0).unwrap());
            assert!(
                matches!(
                    (region, board),
                    (Some("JP"), TrainBoard::Japan { .. })
                        | (Some("KR"), TrainBoard::Korea(_))
                        | (Some("FR"), TrainBoard::France { minutes: 1434, .. })
                        | (Some("DE"), TrainBoard::Germany)
                        | (Some("US-NY"), TrainBoard::LongIsland(_))
                        | (None | Some("?"), TrainBoard::Unmarked)
                ),
                "{region:?}"
            );
        }
    }
}
