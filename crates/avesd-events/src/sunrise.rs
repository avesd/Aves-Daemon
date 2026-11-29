use crate::Place;
use serde::{Deserialize, Serialize};

#[derive(Debug, Serialize, Deserialize)]
pub struct Sunrise {
    #[serde(flatten)]
    pub place: Place,
    pub minutes_later_than_yesterday: i32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub daylight_minutes: Option<u16>,
}
