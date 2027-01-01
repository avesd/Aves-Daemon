use cosmic_text::{
    Attrs, BorrowedWithFontSystem, Buffer, Color, FontSystem, Metrics, Shaping, SwashCache, Weight,
    Wrap,
};
use tiny_skia::{ColorU8, Pixmap};

pub(crate) struct Fonts {
    system: FontSystem,
    cache: SwashCache,
}

impl Fonts {
    pub fn new() -> crate::Result<Self> {
        let system = FontSystem::new();
        if system.db().faces().next().is_none() {
            return Err("Install a system font such as DejaVu Sans to display events".into());
        }
        Ok(Self {
            system,
            cache: SwashCache::new(),
        })
    }

    pub fn language(&self) -> crate::language::Language {
        crate::language::Language::from_locale(self.system.locale())
    }

    pub fn glyph(&mut self, ch: char, size: f32) -> Option<Pixmap> {
        self.line(
            &ch.to_string(),
            size,
            size * 2.,
            Color::rgb(255, 255, 255),
            Weight::MEDIUM,
        )
    }

    // Shape each field once per screen scale. Clip at a complete cluster and shape
    // the shortened line again so the ellipsis participates in bidi layout.
    pub fn line(
        &mut self,
        text: &str,
        size: f32,
        limit: f32,
        color: Color,
        weight: Weight,
    ) -> Option<Pixmap> {
        let mut text = text
            .chars()
            .take(512)
            .collect::<String>()
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ");
        if text.is_empty() || limit < 1. {
            return None;
        }
        let height = (size * 1.45).ceil();
        let mut buffer = Buffer::new(&mut self.system, Metrics::new(size, height));
        let mut line = buffer.borrow_with(&mut self.system);
        line.set_wrap(Wrap::None);
        let attrs = Attrs::new().weight(weight);
        line.set_text(&text, &attrs, Shaping::Advanced);
        let width = line.layout_runs().next()?.line_w;
        if width > limit {
            let fit = size * (limit / width).max(0.8);
            line.set_metrics(Metrics::new(fit, height));
        }
        let run = line.layout_runs().next()?;
        if run.line_w.round() > limit.floor() {
            let mut width = size;
            let mut end = 0;
            let mut glyphs: Vec<_> = run.glyphs.iter().collect();
            glyphs.sort_by_key(|g| g.start);
            for glyph in glyphs {
                width += glyph.w;
                if width > limit {
                    break;
                }
                end = glyph.end;
            }
            text.truncate(end);
            text.push('…');
            line.set_text(&text, &attrs, Shaping::Advanced);
        }
        let w = line.layout_runs().next()?.line_w.ceil().min(limit) as u32;
        Self::paint(&mut line, &mut self.cache, color, w, height as u32)
    }

    pub fn note(
        &mut self,
        text: &str,
        summary: bool,
        scale: f32,
        width: f32,
        color: Color,
    ) -> Option<Pixmap> {
        // Keep shaping bounded even if the supplied note extends far beyond the card.
        let text = text
            .char_indices()
            .nth(512)
            .map_or(text, |(end, _)| &text[..end]);
        let mut buffer = Buffer::new(&mut self.system, Metrics::new(12. * scale, 18. * scale));
        let mut lines = buffer.borrow_with(&mut self.system);
        lines.set_wrap(Wrap::WordOrGlyph);
        let height = (20. * scale).ceil();
        if summary {
            // The summary can shrink from 15 to 12 points before it truncates.
            lines.set_size(Some(232. * scale), Some(2. * height));
            lines.set_text(
                text,
                &Attrs::new().weight(Weight::SEMIBOLD),
                Shaping::Advanced,
            );
            if lines.layout_runs().count() == 1 {
                return None;
            }
        }
        lines.set_metrics(Metrics::new(14. * scale, height));
        lines.set_size(Some(width), Some(height * 10.));
        lines.set_text(text, &Attrs::new(), Shaping::Advanced);
        let rows = lines.layout_runs().take(10).count();
        Self::paint(
            &mut lines,
            &mut self.cache,
            color,
            width as u32,
            rows as u32 * height as u32,
        )
    }

    fn paint(
        line: &mut BorrowedWithFontSystem<'_, Buffer>,
        cache: &mut SwashCache,
        color: Color,
        w: u32,
        height: u32,
    ) -> Option<Pixmap> {
        let mut image = Pixmap::new(w, height)?;
        line.draw(cache, color, |x, y, _, _, c| {
            if x >= 0 && y >= 0 && x < w as i32 && y < height as i32 {
                let i = (y as u32 * w + x as u32) as usize;
                let pixel = ColorU8::from_rgba(c.r(), c.g(), c.b(), c.a()).premultiply();
                if pixel.alpha() >= image.pixels()[i].alpha() {
                    image.pixels_mut()[i] = pixel;
                }
            }
        });
        Some(image)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn note_hover_skips_a_complete_summary_and_wraps_the_message() {
        let mut fonts = Fonts::new().unwrap();
        let ink = Color::rgb(255, 255, 255);
        assert!(fonts.note("Ready", true, 1., 261., ink).is_none());
        for summary in [true, false] {
            let message = format!("京都 👨‍👩‍👧‍👦 — {}", "ready ".repeat(14));
            let image = fonts.note(&message, summary, 1., 261., ink).unwrap();
            assert!(image.height() > 20 && image.height() <= 200);
            assert!(
                image
                    .pixels()
                    .iter()
                    .skip(261 * 20)
                    .any(|pixel| pixel.alpha() != 0)
            );
        }
    }
}
