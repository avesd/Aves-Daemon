use super::{Options, Session, Source, create, decode_event};
use avesd_core::overlay::effects::variant_keys;
use serde_json::json;
use std::{
    ffi::{CString, c_char},
    sync::LazyLock,
};

macro_rules! sample {
    ($name:literal) => {
        (
            $name,
            include_bytes!(concat!("../../../avesd-events/fixtures/", $name, ".json")).as_slice(),
        )
    };
}

const SAMPLES: &[(&str, &[u8])] = &[
    sample!("flyover"),
    sample!("rain"),
    sample!("rain_dry"),
    sample!("snowfall"),
    sample!("clearing_after_rain"),
    sample!("rising_wind"),
    sample!("sunrise"),
    sample!("bridge_lift"),
    sample!("turning_tide"),
    sample!("turning_tide_rising"),
    sample!("last_train"),
    sample!("last_train_kr"),
    sample!("last_train_fr"),
    sample!("last_train_de"),
    sample!("last_train_ny"),
    sample!("last_train_unmarked"),
    sample!("note"),
];

struct Entry {
    data: &'static [u8],
    variant: Option<&'static str>,
}

struct Gallery {
    entries: Vec<Entry>,
    menu: CString,
}

static GALLERY: LazyLock<Gallery> = LazyLock::new(|| {
    let mut entries = Vec::new();
    let mut menu = Vec::new();
    for &(sample, data) in SAMPLES {
        let event = decode_event(data).expect(sample);
        let choices = variant_keys(&event.payload);
        let mut add = |variant: Option<&'static str>, label: Option<&str>| {
            menu.push(json!({ "sample": sample, "style": label }));
            entries.push(Entry { data, variant });
        };
        if choices.len() == 1 {
            add(None, None);
        } else {
            add(None, Some("random"));
            for key in choices {
                add(Some(key), Some(key));
            }
        }
    }
    let menu = CString::new(serde_json::to_vec(&menu).expect("serialize local preview labels"))
        .expect("JSON escapes NUL");
    Gallery { entries, menu }
});

#[unsafe(no_mangle)]
pub extern "C" fn avesd_local_preview_catalog() -> *const c_char {
    GALLERY.menu.as_ptr()
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_local_preview_play(index: usize, options: Options) -> Option<Box<Session>> {
    let entry = GALLERY.entries.get(index)?;
    create(entry.data, options, Source::Preview(entry.variant))
}
