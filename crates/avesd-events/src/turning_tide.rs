use crate::Place;
use serde::{Deserialize, Serialize};

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Turn {
    HighToFalling,
    LowToRising,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct TurningTide {
    #[serde(flatten)]
    pub place: Place,
    pub turn: Turn,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_tide: Option<NextTide>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct NextTide {
    pub at: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub range_m: Option<f64>,
}

impl NextTide {
    pub fn timestamp(&self) -> Option<i64> {
        chrono::DateTime::parse_from_rfc3339(&self.at)
            .ok()
            .map(|date| date.timestamp())
    }
}
