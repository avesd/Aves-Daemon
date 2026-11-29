mod bridge_lift;
mod flyover;
mod illustration;
pub use illustration::TextMask;
mod last_train;
pub use last_train::TrainBoard;
mod note;
pub mod rain;
mod sunrise;
mod turning_tide;
mod variants;
mod weather;
#[cfg(feature = "local-previews")]
pub use variants::{named_effect, selected_variant_key, variant_keys};
pub use weather::WeatherEffect;

use super::frame::{Canvas, eased};
use avesd_events::Payload;
use rain::RainShower;

const SUNRISE_CUES: [f64; 3] = [4.25, 4.50, 4.87];
const BRIDGE_LIFT_CUES: [f64; 3] = [4.81, 5.04, 5.35];
const TURNING_TIDE_CUES: [f64; 3] = [5.35, 5.62, 5.97];
const LAST_TRAIN_CUES: [f64; 3] = [2.48, 2.76, 3.02];
const FIELD_FADE: f64 = 0.42;

pub enum Effect {
    Still,
    Note,
    Flyover,
    Rain(RainShower),
    Weather(WeatherEffect),
    Illustration(illustration::Illustration),
    Sunrise,
    BridgeLift,
    TurningTide { rising: bool },
    LastTrain(TrainBoard),
}
pub struct Layout {
    pub width: f64,
    pub anchor_x: f64,
}
impl Effect {
    pub fn new(payload: &Payload, seed: u64, local_time: &str) -> Self {
        variants::random(payload, seed, local_time)
    }
    pub fn duration(&self) -> f64 {
        match self {
            Self::Illustration(art) => art.duration(),
            Self::Note => 0.65,
            Self::Flyover => 2.45,
            Self::Rain(r) => r.duration_ms / 1000.,
            Self::Weather(_) => weather::CUES[2] + FIELD_FADE,
            Self::Sunrise => 6.1,
            Self::BridgeLift => 5.85,
            Self::TurningTide { .. } => TURNING_TIDE_CUES[2] + FIELD_FADE,
            Self::Still | Self::LastTrain(TrainBoard::Unmarked) => 0.,
            Self::LastTrain(_) => LAST_TRAIN_CUES[2] + FIELD_FADE,
        }
    }
    pub(super) fn reveal_edge(&self, width: f64, progress: f64) -> f64 {
        if matches!(self, Self::Flyover) {
            (flyover::center_x(width, progress) - 16.).min(width)
        } else {
            width
        }
    }
    pub fn sample(
        &self,
        t: f64,
        v: f64,
        dismissal: f64,
        layout: &Layout,
        icon: &mut Canvas,
        scenery: &mut Canvas,
    ) -> [f64; 4] {
        self.draw_icon(t, v, dismissal, layout, icon);
        self.draw_scenery(t, v, dismissal, layout, scenery)
    }

    /// Returns true once this playback can reuse the icon for every subsequent frame.
    pub(super) fn draw_icon(
        &self,
        t: f64,
        v: f64,
        dismissal: f64,
        layout: &Layout,
        icon: &mut Canvas,
    ) -> bool {
        icon.0.clear();
        let icon_time = t + (self.duration() - t) * dismissal;
        match self {
            Self::Illustration(art) => art.icon(icon, t, v, dismissal),
            Self::Note => note::icon(icon, icon_time),
            Self::Sunrise => sunrise::icon(icon, icon_time),
            Self::Weather(scene) => return scene.icon(icon, t, dismissal),
            Self::BridgeLift => {
                bridge_lift::icon(icon);
                return true;
            }
            Self::TurningTide { rising } => turning_tide::draw(
                icon,
                true,
                icon_time,
                v,
                layout.width - layout.anchor_x,
                *rising,
            ),
            Self::LastTrain(board) => board.icon(icon, icon_time),
            Self::Still | Self::Rain(_) | Self::Flyover => return true,
        }
        false
    }

    pub(super) fn draw_scenery(
        &self,
        t: f64,
        v: f64,
        dismissal: f64,
        layout: &Layout,
        scenery: &mut Canvas,
    ) -> [f64; 4] {
        scenery.0.clear();
        let active = t < self.duration();
        let visible = active && dismissal < 1.;
        if visible && dismissal > 0. && !matches!(self, Self::Note) {
            scenery.opacity(1. - dismissal);
        }
        let room = layout.width - layout.anchor_x;
        let [a, b, c] = match self {
            Self::Illustration(art) => return art.scenery(scenery, t, v, dismissal, visible),
            Self::Note => return [eased(t, 0., 0.28), eased(t, 0.10, 0.55), 1., 1.],
            Self::Rain(rain) => {
                return if visible {
                    rain.draw(t, scenery)
                } else {
                    rain.frame(t * 1000., !active).field_opacity
                };
            }
            Self::Flyover => {
                if visible && t > 0. {
                    flyover::scenery(
                        scenery,
                        flyover::center_x(layout.width, t / self.duration()) - layout.anchor_x,
                    );
                }
                return [1.; 4];
            }
            Self::Sunrise => {
                if visible {
                    sunrise::scenery(scenery, t, v, room);
                }
                SUNRISE_CUES
            }
            Self::BridgeLift => {
                if visible {
                    bridge_lift::scenery(scenery, t, v);
                }
                BRIDGE_LIFT_CUES
            }
            Self::TurningTide { rising } => {
                if visible {
                    turning_tide::draw(scenery, false, t, v, room, *rising);
                }
                TURNING_TIDE_CUES
            }
            Self::Weather(scene) => {
                if visible {
                    scene.scenery(scenery, t, room);
                }
                weather::CUES
            }
            Self::Still | Self::LastTrain(TrainBoard::Unmarked) => return [1.; 4],
            Self::LastTrain(board) => {
                if visible {
                    board.scenery(scenery, t, v);
                }
                LAST_TRAIN_CUES
            }
        };
        [
            eased(t, 0., 0.36),
            eased(t, a, a + FIELD_FADE),
            eased(t, b, b + FIELD_FADE),
            eased(t, c, c + FIELD_FADE),
        ]
    }
}
