use crate::{Rect, artwork, content::Text, font::Fonts};
use avesd_core::overlay::{
    frame::{Canvas, Ink},
    playback::Playback,
};
use cosmic_text::{Color, Weight};
use tiny_skia::{FillRule, Mask, PathBuilder, Pixmap, PixmapPaint, Transform};

pub const WIDTH: f64 = 368.;
pub const HEIGHT: f64 = 320.;
pub const ANCHOR: f64 = 65.;
const CENTER: f64 = 31.;
const LEFT: f64 = 43.;
const TOP: f64 = 10.;
const CARD: f64 = 285.;
const HEADER: f64 = 42.;
const WHITE: Color = Color::rgb(255, 255, 255);
const MUTED: Color = Color::rgb(180, 206, 217);
const LINK: Color = Color::rgb(157, 224, 246);

pub fn size(scale: f64) -> (u32, u32) {
    (
        (WIDTH * scale).round() as u32,
        (HEIGHT * scale).round() as u32,
    )
}

struct Label {
    x: i32,
    y: i32,
    image: Pixmap,
}

impl Label {
    fn draw(&self, target: &mut Pixmap, opacity: f64, mask: Option<&Mask>) {
        if opacity <= 0. {
            return;
        }
        target.draw_pixmap(
            self.x,
            self.y,
            self.image.as_ref(),
            &PixmapPaint {
                opacity: opacity as f32,
                ..Default::default()
            },
            Transform::identity(),
            mask,
        );
    }
}

pub struct Card {
    scale: f64,
    summary: Vec<(usize, Label)>,
    details: Vec<Label>,
    height: f64,
    pub link: Option<Rect>,
    output: Pixmap,
}

impl Card {
    pub fn has_visible_pixels(&self) -> bool {
        self.output.pixels().iter().any(|pixel| pixel.alpha() != 0)
    }

    pub fn new(text: &Text, scale: f64, player: &mut Playback, fonts: &mut Fonts) -> Self {
        let (w, h) = size(scale);
        let px = |v: f64| (v * scale).round() as i32;
        let mut line = |s: &str, size: f64, width: f64, color, weight| {
            fonts.line(
                s,
                (size * scale) as f32,
                (width * scale) as f32,
                color,
                weight,
            )
        };
        let mut summary = Vec::new();
        let mut x = px(ANCHOR + 19.);
        let mut joints = [None; 2];
        let mut remaining = px(LEFT + CARD - 12.) - x;
        let dot = line("·", 14., 9., MUTED, Weight::MEDIUM);
        let gap = dot.as_ref().map_or(0, |d| d.width() as i32) + px(8.);
        let preferred = line(&text.summary[0], 12., 124., WHITE, Weight::SEMIBOLD)
            .map_or(0., |label| label.width() as f64 / scale);
        let mut parts = [None, None, None];
        for i in (0..3).rev() {
            let reserved = if i == 0 {
                0.
            } else {
                preferred + gap as f64 / scale
            };
            let limit = [232_f64, 122., 64.][i].min(remaining as f64 / scale - reserved);
            if let Some(image) = line(
                &text.summary[i],
                if i == 0 { 15. } else { 12.5 },
                limit,
                WHITE,
                if i == 0 {
                    Weight::SEMIBOLD
                } else {
                    Weight::MEDIUM
                },
            ) {
                remaining -= image.width() as i32 + gap;
                parts[i] = Some(image);
            }
        }
        let mut add = |i, x, image: Pixmap| {
            let y = px(CENTER) - image.height() as i32 / 2;
            summary.push((i, Label { x, y, image }));
        };
        if let Some(code) = &text.airline
            && let Some(image) = line(code, 12., 27., WHITE, Weight::BOLD)
        {
            add(0, px(ANCHOR) - image.width() as i32 / 2, image);
        }
        for (i, part) in parts.into_iter().enumerate() {
            let Some(image) = part else {
                continue;
            };
            if i > 0
                && let Some(dot) = &dot
            {
                joints[i - 1] = Some(f64::from(x + gap / 2) / scale - ANCHOR);
                add(i + 1, x + px(4.), dot.clone());
                x += gap;
            }
            let width = image.width() as i32;
            add(i + 1, x, image);
            x += width;
        }
        let end = f64::from(x) / scale - ANCHOR;
        player.layout_changes(joints[0].unwrap_or(end), joints[1].unwrap_or(end), end);
        let mut details = Vec::new();
        let mut y = TOP + HEADER + 8.;
        let start = px(LEFT + 12.);
        if let Some(image) = line(&text.title, 16., CARD - 24., WHITE, Weight::SEMIBOLD) {
            details.push(Label {
                x: start,
                y: px(y),
                image,
            });
            y += 29.;
        }
        for (label, value) in &text.rows {
            if let Some(image) = line(label, 12., 72., MUTED, Weight::NORMAL) {
                details.push(Label {
                    x: start,
                    y: px(y + 1.),
                    image,
                });
            }
            if let Some(image) = line(value, 13., CARD - 105., WHITE, Weight::NORMAL) {
                details.push(Label {
                    x: px(LEFT + 93.),
                    y: px(y),
                    image,
                });
            }
            y += 22.;
        }
        let link = text.link.as_ref().and_then(|(title, _)| {
            let image = line(
                &format!("{title}  ↗"),
                13.,
                CARD - 24.,
                LINK,
                Weight::SEMIBOLD,
            )?;
            let bounds = Rect {
                x: start,
                y: px(y),
                width: image.width(),
                height: px(26.) as u32,
            };
            details.push(Label {
                x: start,
                y: px(y + 3.),
                image,
            });
            y += 26.;
            Some(bounds)
        });
        if let Some(note) = &text.note
            && let Some(image) = fonts.note(
                note,
                note == &text.summary[0],
                scale as f32,
                px(CARD - 24.) as f32,
                WHITE,
            )
        {
            let top = px(y);
            y += image.height() as f64 / scale;
            details.push(Label {
                x: start,
                y: top,
                image,
            });
        }
        Self {
            scale,
            summary,
            height: if details.is_empty() {
                HEADER
            } else {
                y + 10. - TOP
            },
            details,
            link,
            output: Pixmap::new(w, h).unwrap(),
        }
    }

    fn bottom(&self, fraction: f64) -> f64 {
        TOP + HEADER + (self.height - HEADER) * fraction
    }

    pub fn contains(&self, player: &Playback, (x, y): (i32, i32)) -> bool {
        (LEFT..LEFT + CARD).contains(&(x as f64 / self.scale))
            && (TOP..self.bottom(player.hover_fraction())).contains(&(y as f64 / self.scale))
    }

    pub fn draw(
        &mut self,
        text: &Text,
        player: &Playback,
        fonts: &mut Fonts,
        link_hovered: bool,
    ) -> &[u8] {
        let panel = &player.panel;
        let bottom = self.bottom(panel.open_fraction);
        let out = &mut self.output;
        out.fill(tiny_skia::Color::TRANSPARENT);
        let mut glyph = |ch, size| fonts.glyph(ch, size);
        let s = self.scale as f32;
        let scaled = Transform::from_scale(s, s);
        let anchor = scaled.pre_translate(ANCHOR as f32, CENTER as f32);
        let mut surface = Canvas::default();
        let open = panel.surface_opacity;
        // Only the bottom edge unfolds. Keep the text row and hit area aligned.
        // The plane reveals the surface along with the route, never an empty banner.
        let revealed = (panel.reveal_edge - LEFT + 10.).clamp(0., CARD);
        surface.round_rect(LEFT, TOP, revealed, bottom - TOP, 13.);
        surface.gradient(
            (LEFT, TOP),
            (LEFT + CARD, bottom),
            &[
                (Ink::Slate, 0.80 + 0.20 * open),
                (Ink::Black, 0.72 + 0.22 * open),
            ],
        );
        let visible = self
            .summary
            .iter()
            .fold(panel.fields[0], |v, (i, _)| v.max(panel.fields[*i]));
        surface.opacity(visible);
        surface.fill_gradient();
        surface.stroke(Ink::White, 0.24, 0.75, false);
        if open > 0. && !self.details.is_empty() {
            surface.line(
                (LEFT + 12., TOP + HEADER),
                (LEFT + CARD - 12., TOP + HEADER),
                Ink::White,
                0.18 * open,
                0.7,
            );
        }
        if revealed > 0. {
            artwork::draw(out, &surface.0, scaled, 1., &mut glyph);
        }
        let mask = |left: f64, top: f64, right: f64, bottom: f64| {
            let mut mask = Mask::new(out.width(), out.height()).unwrap();
            if let Some(rect) =
                tiny_skia::Rect::from_ltrb(left as f32, top as f32, right as f32, bottom as f32)
            {
                mask.fill_path(
                    &PathBuilder::from_rect(rect),
                    FillRule::Winding,
                    true,
                    scaled,
                );
            }
            mask
        };
        let detail_mask =
            (open > 0. && open < 1.).then(|| mask(LEFT, TOP + HEADER, LEFT + CARD, bottom));
        let bounds = player.text_mask();
        let text_mask = if bounds.active {
            Some(mask(
                ANCHOR + bounds.left,
                CENTER + bounds.top,
                ANCHOR + bounds.right,
                CENTER + bounds.bottom,
            ))
        } else if panel.reveal_edge < WIDTH {
            Some(mask(0., 0., panel.reveal_edge, HEIGHT))
        } else {
            None
        };
        for label in &self.details {
            label.draw(out, open, detail_mask.as_ref());
        }
        if link_hovered && let Some(link) = self.link {
            let mut paint = tiny_skia::Paint::default();
            paint.set_color_rgba8(LINK.r(), LINK.g(), LINK.b(), LINK.a());
            if let Some(line) = tiny_skia::Rect::from_xywh(
                link.x as f32,
                link.y as f32 + (21. * s).round(),
                link.width as f32,
                s.round().max(1.),
            ) {
                out.fill_rect(line, &paint, Transform::identity(), None);
            }
        }
        for (i, label) in &self.summary {
            label.draw(out, panel.fields[*i], text_mask.as_ref());
        }
        if text.rain && player.icon.0.is_empty() {
            let mut drop = Canvas::default();
            drop.symbol(0, -5., -7., 10., 14.);
            artwork::draw(out, &drop.0, anchor, panel.fields[0] as f32, &mut glyph);
        } else {
            artwork::draw(
                out,
                &player.icon.0,
                anchor,
                panel.fields[0] as f32,
                &mut glyph,
            );
        }
        artwork::draw(out, &player.scenery.0, anchor, 1., &mut glyph);
        let bytes = out.data_mut();
        for pixel in bytes.chunks_exact_mut(4) {
            pixel.swap(0, 2);
            if panel.opacity < 1. {
                for c in pixel {
                    *c = (*c as f64 * panel.opacity).round() as u8;
                }
            }
        }
        bytes
    }
}
