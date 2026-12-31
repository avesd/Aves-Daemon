//! An occurrence has a stable ID and timestamp. Its payload describes world facts.
pub mod bridge_lift;
pub mod detail_reference;
pub mod flyover;
pub mod last_train;
pub mod note;
pub mod rain;
pub mod sunrise;
pub mod turning_tide;
pub mod weather;

use chrono::{DateTime, FixedOffset};
use serde::{Deserialize, Serialize};

fn event_id<'de, D: serde::Deserializer<'de>>(deserializer: D) -> Result<String, D::Error> {
    let id = String::deserialize(deserializer)?;
    if id.trim().is_empty() {
        return Err(serde::de::Error::custom("event ID must not be blank"));
    }
    Ok(id)
}

#[derive(Debug, Serialize, Deserialize)]
pub struct Event {
    #[serde(deserialize_with = "event_id")]
    pub id: String,
    pub occurred_at: DateTime<FixedOffset>,
    #[serde(
        default,
        deserialize_with = "detail_reference::optional",
        skip_serializing_if = "Option::is_none"
    )]
    pub detail_ref: Option<detail_reference::DetailReference>,
    #[serde(flatten)]
    pub payload: Payload,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "kind", content = "data", rename_all = "snake_case")]
pub enum Payload {
    Flyover(flyover::Flyover),
    Rain(rain::Rain),
    Weather(weather::Weather),
    Sunrise(sunrise::Sunrise),
    BridgeLift(bridge_lift::BridgeLift),
    TurningTide(turning_tide::TurningTide),
    LastTrain(last_train::LastTrain),
    Note(note::Note),
}

/// Locality and optional localized place name supplied with an observation.
#[derive(Debug, Serialize, Deserialize)]
pub struct Place {
    pub place: String,
    pub time_zone: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub local_name: Option<String>,
}
