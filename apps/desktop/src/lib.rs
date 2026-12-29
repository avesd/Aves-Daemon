//! Shared playback for the native Windows and Linux hosts.
mod artwork;
mod card;
mod content;
mod feed;
mod font;
mod language;

use avesd_core::{
    overlay::{content::Content, effects::Layout, playback::Playback},
    region,
};
use avesd_events::Event;
use card::Card;
use content::Text;
use font::Fonts;
use std::{
    env, fs,
    time::{Instant, SystemTime, UNIX_EPOCH},
};

pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

impl Rect {
    pub fn contains(self, (x, y): (i32, i32)) -> bool {
        (0..self.width as i32).contains(&(x - self.x))
            && (0..self.height as i32).contains(&(y - self.y))
    }
}

/// A temporary failure of the display server. Live playback can try again later.
#[derive(Debug)]
pub struct TransientDisplayError(pub &'static str);

impl std::fmt::Display for TransientDisplayError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.0)
    }
}

impl std::error::Error for TransientDisplayError {}

pub struct Session<'a> {
    pending: Option<(&'a mut feed::History, &'a str)>,
    fonts: &'a mut Fonts,
    player: Playback,
    text: Text,
    card: Option<Card>,
    scale: f64,
    started: Option<Instant>,
    dirty: bool,
    link_hovered: bool,
}

impl<'a> Session<'a> {
    fn new(
        event: &'a Event,
        reduced: bool,
        seed: u64,
        fonts: &'a mut Fonts,
        history: Option<&'a mut feed::History>,
    ) -> Result<Self> {
        let content = Content::new(event).ok_or("Unsupported event")?;
        let language = fonts.language();
        let layout = Layout {
            width: card::WIDTH,
            anchor_x: card::ANCHOR,
        };
        Ok(Self {
            pending: history.map(|h| (h, event.id.as_str())),
            fonts,
            player: Playback::new(event, seed, reduced, 5000., layout),
            text: Text::new(content, language),
            card: None,
            scale: 0.,
            started: None,
            dirty: true,
            link_hovered: false,
        })
    }

    pub fn size(&self, scale: f64) -> (u32, u32) {
        card::size(scale)
    }

    /// The pointer, window extent and link rectangle all use physical pixels.
    pub fn advance(&mut self, pointer: Option<(i32, i32)>, scale: f64) -> bool {
        if self.scale != scale {
            self.card = Some(Card::new(&self.text, scale, &mut self.player, self.fonts));
            self.scale = scale;
            self.dirty = true;
        }
        let now = Instant::now();
        let elapsed = now.duration_since(*self.started.get_or_insert(now));
        let inside = pointer.is_some_and(|point| {
            self.card
                .as_ref()
                .is_some_and(|card| card.contains(&self.player, point))
        });
        self.dirty |= self.player.advance(elapsed.as_secs_f64() * 1000., inside);
        let hovered = self
            .link()
            .zip(pointer)
            .is_some_and(|(rect, pt)| rect.contains(pt));
        self.dirty |= self.link_hovered != hovered;
        self.link_hovered = hovered;
        self.player.panel.alive
    }

    /// Return a tightly packed, premultiplied BGRA frame only when it changes.
    pub fn frame(&mut self) -> Option<&[u8]> {
        if !self.dirty || !self.player.panel.alive {
            return None;
        }
        let card = self.card.as_mut()?;
        self.dirty = false;
        Some(card.draw(&self.text, &self.player, self.fonts, self.link_hovered))
    }

    /// Call after the host submits a frame successfully. The opening frame can be transparent.
    pub fn submitted(&mut self) -> Result<()> {
        if self.pending.is_some()
            && self.card.as_ref().is_some_and(Card::has_visible_pixels)
            && let Some((history, id)) = self.pending.take()
        {
            history.record(id)?;
        }
        Ok(())
    }

    pub fn link(&self) -> Option<Rect> {
        let panel = self.player.panel;
        if panel.alive && panel.open_fraction == 1. {
            self.card.as_ref()?.link
        } else {
            None
        }
    }

    pub fn url(&self) -> Option<&str> {
        self.link()?;
        Some(&self.text.link.as_ref()?.1)
    }
}

const KYOTO: u64 = 0x862e6140fffffff;
const USAGE: &str = "Aves Daemon [--preview | --event FILE | --location LAT LON] [--reduce-motion]
Without a file or preview, poll Murmur for the selected area (default Kyoto).
Press Ctrl+C to stop.";

pub fn run(show: fn(&mut Session) -> Result<()>) -> Result<()> {
    let mut reduced = false;
    let mut sample = None;
    let mut cell = None;
    let mut args = env::args_os().skip(1);
    while let Some(arg) = args.next() {
        match arg.to_str() {
            Some("--help" | "-h") => {
                println!("{USAGE}");
                return Ok(());
            }
            Some("--reduce-motion") => reduced = true,
            Some("--preview") if sample.is_none() && cell.is_none() => {
                sample = Some(
                    include_bytes!("../../../crates/avesd-events/fixtures/public/flyover.json")
                        .to_vec(),
                );
            }
            Some("--event") if sample.is_none() && cell.is_none() => {
                sample = Some(fs::read(args.next().ok_or(USAGE)?)?);
            }
            Some("--location") if sample.is_none() && cell.is_none() => {
                let mut coord = || {
                    args.next()
                        .and_then(|s| s.to_str()?.parse::<f64>().ok())
                        .ok_or(USAGE)
                };
                cell = Some(region::cell(coord()?, coord()?).ok_or("Invalid coordinates")?);
            }
            _ => return Err(USAGE.into()),
        }
    }
    let mut fonts = Fonts::new()?;
    let mut play = |event: &Event, history: Option<&mut feed::History>| {
        let seed = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
        show(&mut Session::new(
            event, reduced, seed, &mut fonts, history,
        )?)
    };
    if let Some(data) = sample {
        play(&serde_json::from_slice(&data)?, None)
    } else {
        feed::poll(cell.unwrap_or(KYOTO), |event, history| {
            play(event, Some(history))
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_first_submitted_nontransparent_frame_updates_history() {
        let event: Event = serde_json::from_slice(include_bytes!(
            "../../../crates/avesd-events/fixtures/public/flyover.json"
        ))
        .unwrap();
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("played.json");
        let mut history = feed::History::open(path.clone()).unwrap();
        let mut fonts = Fonts::new().unwrap();
        let mut session = Session::new(&event, false, 1, &mut fonts, Some(&mut history)).unwrap();
        assert!(session.advance(None, 1.));
        session.frame().unwrap();
        session.submitted().unwrap();
        assert!(!path.exists());
        session.started = Some(Instant::now() - std::time::Duration::from_secs(1));
        assert!(session.advance(None, 1.));
        session.frame().unwrap();
        assert!(!path.exists());
        session.submitted().unwrap();
        session.submitted().unwrap();
        let saved: Vec<(String, i64)> = serde_json::from_slice(&fs::read(path).unwrap()).unwrap();
        assert_eq!(saved.len(), 1);
        assert_eq!(saved[0].0, event.id);
    }

    #[test]
    fn only_the_expanded_link_can_intercept_input_at_display_scale() {
        let event = serde_json::from_slice(include_bytes!(
            "../../../crates/avesd-events/fixtures/public/flyover.json"
        ))
        .unwrap();
        let mut fonts = Fonts::new().unwrap();
        let mut session = Session::new(&event, false, 1, &mut fonts, None).unwrap();
        let scale = 1.5;
        let header = Some((300, 45));
        assert!(session.advance(header, scale));
        assert!(session.frame().unwrap().iter().all(|&byte| byte == 0));
        assert!(session.link().is_none());
        // A pass through the header is not enough. A deliberate hover can
        // travel ahead of the expanding edge without enabling clicks early.
        let at = |ms| Some(Instant::now() - std::time::Duration::from_millis(ms));
        session.started = at(200);
        assert!(session.advance(header, scale));
        session.started = at(300);
        assert!(session.advance(Some((240, 113)), scale));
        assert!(session.link().is_none());
        session.started = at(1000);
        assert!(session.advance(Some((210, 140)), scale));
        let link = session.link().expect("hover should reveal link");
        assert_eq!(session.url(), Some("https://adsb.lol/?icao=a1b2c3"));
        let (width, height) = session.size(scale);
        let frame = session.frame().unwrap();
        assert_eq!(frame.len(), (width * height * 4) as usize);
        let pixel = ((link.y as u32 + link.height / 2) * width + link.x as u32) * 4;
        assert!(frame[pixel as usize + 3] > 0);
        let resting = frame.to_vec();
        assert!(session.advance(Some((link.x + 1, link.y + 1)), scale));
        assert_eq!(session.link(), Some(link));
        assert_ne!(session.frame().unwrap(), resting);
        assert!(session.advance(header, scale));
        assert_eq!(session.frame().unwrap(), resting);
        for scale in [2., 1., 1.5] {
            assert!(session.advance(Some((100, 40)), scale));
            let (w, h) = session.size(scale);
            let moved = session
                .link()
                .expect("scale change must preserve expansion");
            assert!((moved.x as f64 / scale - link.x as f64 / 1.5).abs() <= 1.);
            assert!((moved.y as f64 / scale - link.y as f64 / 1.5).abs() <= 1.);
            assert!(moved.x as u32 + moved.width <= w && moved.y as u32 + moved.height <= h);
            assert_eq!(session.frame().unwrap().len(), (w * h * 4) as usize);
        }
        // Crossing the old link during collapse must not reopen an invisible body.
        session.player.advance(2000., true);
        session.player.advance(2320., false);
        assert!(session.player.panel.expansion > 0. && session.player.panel.open_fraction < 0.01);
        assert!(session.url().is_none());
        for ms in [2340, 2420] {
            session.started = at(ms);
            assert!(session.advance(Some((link.x + 1, link.y + 1)), scale));
        }
        assert_eq!(session.player.panel.expansion, 0.);
    }
}
