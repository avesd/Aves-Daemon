use avesd_events::{Event, Payload, detail_reference::DetailReference};
use chrono_tz::Tz;
use serde::Serialize;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) enum DetailTarget<'a> {
    Weather {
        latitude: f64,
        longitude: f64,
    },
    Map {
        label: MapLabel,
        name: &'a str,
        latitude: f64,
        longitude: f64,
    },
    StationSearch {
        query: String,
    },
    Web {
        label: WebLabel,
        url: String,
    },
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) enum MapLabel {
    Bridge,
    Station,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) enum WebLabel {
    Aircraft,
    SunPath,
    BridgeSchedule,
    BridgeStatus,
    TideChart,
}

impl<'a> DetailTarget<'a> {
    pub(super) fn for_event(event: &'a Event) -> Option<Self> {
        let reference = event.detail_ref.as_ref();
        let coordinates = match reference {
            Some(DetailReference::Coordinates {
                latitude,
                longitude,
            }) if (-90.0..=90.0).contains(latitude) && (-180.0..=180.0).contains(longitude) => {
                Some((*latitude, *longitude))
            }
            _ => None,
        };
        match (&event.payload, reference) {
            (Payload::Flyover(flight), _) => {
                let hex = flight.aircraft_id.strip_prefix("icao24:")?;
                if hex.len() != 6 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
                    return None;
                }
                Some(Self::Web {
                    label: WebLabel::Aircraft,
                    url: format!("https://adsb.lol/?icao={}", hex.to_ascii_lowercase()),
                })
            }
            (Payload::Rain(_) | Payload::Weather(_), _) => {
                let (latitude, longitude) = coordinates?;
                Some(Self::Weather {
                    latitude,
                    longitude,
                })
            }
            (Payload::Sunrise(sun), _) => {
                let (lat, lon) = coordinates?;
                let zone = sun.place.time_zone.parse::<Tz>().ok()?;
                let local = event.occurred_at.with_timezone(&zone);
                Some(Self::Web {
                    label: WebLabel::SunPath,
                    url: format!(
                        "https://www.suncalc.org/#/{lat},{lon},12/{}/1/0",
                        local.format("%Y.%m.%d/%H:%M")
                    ),
                })
            }
            (Payload::TurningTide(_), Some(DetailReference::NoaaStation { station_id }))
                if station_id.len() == 7 && station_id.bytes().all(|b| b.is_ascii_digit()) =>
            {
                Some(Self::Web {
                    label: WebLabel::TideChart,
                    url: format!(
                        "https://tidesandcurrents.noaa.gov/waterlevels.html?id={station_id}"
                    ),
                })
            }
            (Payload::BridgeLift(_), Some(DetailReference::TowerBridge)) => Some(Self::Web {
                label: WebLabel::BridgeSchedule,
                url: "https://www.towerbridge.org.uk/bridge-lifts".into(),
            }),
            (Payload::BridgeLift(_), Some(DetailReference::SeawayRegion { region })) => {
                let page = match region.as_str() {
                    "st_catharines_thorold" => "detailsnai?key=BridgeSCT",
                    "port_colborne" => "detailsnai?key=BridgePC",
                    "montreal_south_shore" => "detailsmai?key=BridgeM",
                    _ => return None,
                };
                Some(Self::Web {
                    label: WebLabel::BridgeStatus,
                    url: format!("https://seaway-greatlakes.com/bridgestatus/{page}"),
                })
            }
            (Payload::BridgeLift(bridge), _) => {
                let (latitude, longitude) = coordinates?;
                Some(Self::Map {
                    label: MapLabel::Bridge,
                    name: &bridge.bridge,
                    latitude,
                    longitude,
                })
            }
            (Payload::LastTrain(train), _) => {
                let station = train.station.trim();
                if station.is_empty() {
                    return None;
                }
                if let Some((latitude, longitude)) = coordinates {
                    return Some(Self::Map {
                        label: MapLabel::Station,
                        name: station,
                        latitude,
                        longitude,
                    });
                }
                let place = train.place.place.trim();
                let (locality, region) = place.rsplit_once(',')?;
                if locality.trim().is_empty() || region.trim().is_empty() || place == station {
                    return None;
                }
                let query = if place.to_lowercase().contains(&station.to_lowercase()) {
                    place.to_owned()
                } else {
                    format!("{station}, {place}")
                };
                Some(Self::StationSearch { query })
            }
            _ => None,
        }
    }
}
