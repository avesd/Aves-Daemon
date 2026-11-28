use crate::Place;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Transition {
    Snowfall,
    ClearingAfterRain,
    RisingWind,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Weather {
    #[serde(flatten)]
    pub place: Place,
    pub transition: Transition,
}
