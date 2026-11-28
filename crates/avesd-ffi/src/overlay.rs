use avesd_core::overlay::{
    content::Content,
    effects::{Effect, Layout, named_effect, variant_key},
    frame::Command,
    playback::{FrameChanges, Panel, Playback},
};
use avesd_events::Event;
use std::ffi::{CStr, CString, c_char};

pub struct Session {
    playback: Playback,
    content: CString,
}
#[repr(C)]
pub struct Options {
    seed: u64,
    hold_ms: f64,
    width: f64,
    anchor_x: f64,
    reduced: bool,
}
#[repr(C)]
pub struct Frame {
    panel: Panel,
    icon: *const Command,
    icon_count: usize,
    scenery: *const Command,
    scenery_count: usize,
}
fn decode_event(data: &[u8]) -> Option<Event> {
    let event: Event = serde_json::from_slice(data).ok()?;
    (!event.id.trim().is_empty()).then_some(event)
}

/// Checks whether a wire event can produce overlay content.
///
/// # Safety
/// A non-null `data` must point to `len` readable bytes for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn avesd_event_is_playable(data: *const u8, len: usize) -> bool {
    if data.is_null() || len > isize::MAX as usize {
        return false;
    }
    decode_event(unsafe { std::slice::from_raw_parts(data, len) })
        .is_some_and(|event| Content::new(&event, false).is_some())
}

enum Source<'a> {
    Event,
    Preview(Option<&'a str>),
}

fn create(data: &[u8], o: Options, source: Source<'_>) -> Option<Box<Session>> {
    let event = decode_event(data)?;
    if !o.hold_ms.is_finite()
        || o.hold_ms <= 0.
        || !o.width.is_finite()
        || !o.anchor_x.is_finite()
        || !(0.0..o.width).contains(&o.anchor_x)
    {
        return None;
    }
    let content = Content::new(&event, matches!(source, Source::Preview(_)))?;
    let effect = match source {
        Source::Preview(Some(key)) => {
            named_effect(&event.payload, key, o.seed, &content.timetable)?
        }
        _ => Effect::new(&event.payload, o.seed, &content.timetable),
    };
    let layout = Layout {
        width: o.width,
        anchor_x: o.anchor_x,
    };
    let playback = Playback::with_effect(effect, o.seed, o.reduced, o.hold_ms, layout);
    Some(Box::new(Session {
        playback,
        content: CString::new(serde_json::to_vec(&content).ok()?).ok()?,
    }))
}
/// Creates a session from one UTF-8 JSON event record.
///
/// # Safety
/// A non-null `data` must point to a single allocation containing at least
/// `len` initialized bytes, readable and unmodified for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn avesd_overlay_create(
    data: *const u8,
    len: usize,
    o: Options,
) -> Option<Box<Session>> {
    if data.is_null() || len > isize::MAX as usize {
        return None;
    }
    create(
        unsafe { std::slice::from_raw_parts(data, len) },
        o,
        Source::Event,
    )
}
fn sample(kind: u32) -> Option<&'static [u8]> {
    Some(match kind {
        0 => include_bytes!("../../avesd-events/fixtures/flyover.json"),
        1 => include_bytes!("../../avesd-events/fixtures/rain.json"),
        2 => include_bytes!("../../avesd-events/fixtures/sunrise.json"),
        3 => include_bytes!("../../avesd-events/fixtures/bridge_lift.json"),
        4 => include_bytes!("../../avesd-events/fixtures/turning_tide.json"),
        5 => include_bytes!("../../avesd-events/fixtures/last_train.json"),
        6 => include_bytes!("../../avesd-events/fixtures/snowfall.json"),
        7 | 9 | 10 => include_bytes!("../../avesd-events/fixtures/clearing_after_rain.json"),
        8 => include_bytes!("../../avesd-events/fixtures/rising_wind.json"),
        _ => return None,
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_preview(kind: u32, o: Options) -> Option<Box<Session>> {
    let key = match kind {
        9 => Some("sparrow"),
        10 => Some("rainbow"),
        _ => None,
    };
    create(sample(kind)?, o, Source::Preview(key))
}

#[repr(C)]
pub struct StringView {
    data: *const u8,
    len: usize,
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_preview_variant_key(kind: u32, index: usize) -> StringView {
    let key = sample(kind)
        .and_then(decode_event)
        .and_then(|event| variant_key(&event.payload, index));
    match key {
        Some(key) => StringView {
            data: key.as_ptr(),
            len: key.len(),
        },
        None => StringView {
            data: std::ptr::null(),
            len: 0,
        },
    }
}

/// # Safety
/// A non-null key must point to a readable, NUL-terminated string for this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn avesd_overlay_preview_named(
    kind: u32,
    key: *const c_char,
    o: Options,
) -> Option<Box<Session>> {
    if key.is_null() {
        return None;
    }
    let key = unsafe { CStr::from_ptr(key) }.to_str().ok()?;
    create(sample(kind)?, o, Source::Preview(Some(key)))
}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_destroy(_session: Option<Box<Session>>) {}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_content(session: &Session) -> *const c_char {
    session.content.as_ptr()
}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_advance(session: &mut Session, ms: f64, inside: bool) -> bool {
    session.playback.advance(ms, inside)
}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_begin_replacement(session: &mut Session, ms: f64) {
    session.playback.begin_replacement(ms);
}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_advance_changes(
    session: &mut Session,
    ms: f64,
    inside: bool,
) -> FrameChanges {
    session.playback.advance_changes(ms, inside)
}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_frame(session: &Session) -> Frame {
    let p = &session.playback;
    Frame {
        panel: p.panel,
        icon: p.icon.0.as_ptr(),
        icon_count: p.icon.0.len(),
        scenery: p.scenery.0.as_ptr(),
        scenery_count: p.scenery.0.len(),
    }
}
