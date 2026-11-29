mod rainbow;
mod sparrow;
mod umbrella;

use super::{AT_REST, DockingScene, Variant, docking_scene};

pub(super) const VARIANTS: &[Variant<'static>] = &[
    Variant::new("umbrella", &docking_scene::<umbrella::Umbrella>),
    Variant::new("sparrow", &docking_scene::<sparrow::Sparrow>),
    Variant::new("rainbow", &docking_scene::<rainbow::Rainbow>),
];
