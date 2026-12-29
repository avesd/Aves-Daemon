use avesd_core::overlay::{
    content::Content,
    effects::{Effect, Layout},
    frame::Command,
    playback::{FrameChanges, Panel, Playback},
};
use avesd_events::Event;
use std::ffi::{CString, c_char};

#[cfg(feature = "local-previews")]
mod local_previews;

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
/// A non-null `data` must point to a single allocation containing at least
/// `len` initialized bytes, readable and unmodified for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn avesd_event_is_playable(data: *const u8, len: usize) -> bool {
    if data.is_null() || len > isize::MAX as usize {
        return false;
    }
    decode_event(unsafe { std::slice::from_raw_parts(data, len) })
        .is_some_and(|event| Content::new(&event).is_some())
}

enum Source {
    Event,
    #[cfg(feature = "local-previews")]
    Preview(Option<&'static str>),
}

fn create(data: &[u8], o: Options, source: Source) -> Option<Box<Session>> {
    let event = decode_event(data)?;
    if !o.hold_ms.is_finite()
        || o.hold_ms <= 0.
        || !o.width.is_finite()
        || !o.anchor_x.is_finite()
        || !(0.0..o.width).contains(&o.anchor_x)
    {
        return None;
    }
    let content = Content::new(&event)?;
    let effect = match source {
        #[cfg(feature = "local-previews")]
        Source::Preview(Some(key)) => {
            avesd_core::overlay::effects::named_effect(&event, key, o.seed)?
        }
        _ => Effect::new(&event, o.seed),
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
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_destroy(_session: Option<Box<Session>>) {}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_content(session: &Session) -> *const c_char {
    session.content.as_ptr()
}
#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_hover_fraction(session: &Session) -> f64 {
    session.playback.hover_fraction()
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

#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_uses_text_line(session: &Session) -> bool {
    session.playback.uses_text_line()
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_set_text_line(
    session: &mut Session,
    joint: f64,
    time: f64,
    end: f64,
) {
    session.playback.set_text_line(joint, time, end);
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_layout_changes(
    session: &mut Session,
    joint: f64,
    time: f64,
    end: f64,
) -> FrameChanges {
    session.playback.layout_changes(joint, time, end)
}

#[unsafe(no_mangle)]
pub extern "C" fn avesd_overlay_text_mask(
    session: &Session,
) -> avesd_core::overlay::effects::TextMask {
    session.playback.text_mask()
}
