use cosmic_text::{Attrs, Buffer, Color, FontSystem, Metrics, Shaping, SwashCache, Weight, Wrap};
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
        let mut image = Pixmap::new(w, height as u32)?;
        line.draw(&mut self.cache, color, |x, y, _, _, c| {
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
