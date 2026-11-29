use serde::{Deserialize, Deserializer, Serialize, de::IgnoredAny};

#[derive(Debug, Deserialize, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum DetailReference {
    Coordinates { latitude: f64, longitude: f64 },
    TowerBridge,
    SeawayRegion { region: String },
    NoaaStation { station_id: String },
}

pub(crate) fn optional<'de, D>(deserializer: D) -> Result<Option<DetailReference>, D::Error>
where
    D: Deserializer<'de>,
{
    // An unfamiliar or malformed reference must not prevent the event from playing.
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Reference {
        Known(DetailReference),
        Other(IgnoredAny),
    }
    Ok(match Reference::deserialize(deserializer)? {
        Reference::Known(reference) => Some(reference),
        Reference::Other(_) => None,
    })
}
