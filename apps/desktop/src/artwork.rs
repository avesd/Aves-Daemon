use avesd_core::overlay::frame::{Command, Ink, Op};
use std::rc::Rc;
use tiny_skia::{
    BYTES_PER_PIXEL, Color, FillRule, FilterQuality, GradientStop, LineCap, LinearGradient, Mask,
    Paint, Path, PathBuilder, Pixmap, PixmapPaint, PixmapRef, Point, Rect, Shader, SpreadMode,
    Stroke, Transform,
};

pub(crate) fn draw(
    pixmap: &mut Pixmap,
    commands: &[Command],
    transform: Transform,
    opacity: f32,
    glyph: &mut dyn FnMut(char, f32) -> Option<Pixmap>,
) {
    if opacity > 0.0 {
        paint_layer(pixmap, &mut commands.iter(), transform, opacity, glyph);
    }
}

#[derive(Clone)]
struct State {
    transform: Transform,
    opacity: f32,
    clip: Option<Rc<Mask>>,
    shadow: Option<(f32, f32, f32)>,
}

fn paint_layer(
    pixmap: &mut Pixmap,
    commands: &mut std::slice::Iter<'_, Command>,
    transform: Transform,
    opacity: f32,
    glyph: &mut dyn FnMut(char, f32) -> Option<Pixmap>,
) {
    let mut state = State {
        transform,
        opacity,
        clip: None,
        shadow: None,
    };
    let mut stack = Vec::new();
    let mut path = PathBuilder::new();
    let mut gradient = Gradient::default();
    while let Some(cmd) = commands.next() {
        let (x, y, a, b) = (cmd.x as f32, cmd.y as f32, cmd.a as f32, cmd.b as f32);
        match cmd.op {
            Op::Begin => path.clear(),
            Op::Move => path.move_to(x, y),
            Op::LineTo => path.line_to(x, y),
            Op::Quad => path.quad_to(a, b, x, y),
            Op::Close => path.close(),
            Op::Rect | Op::RoundRect | Op::Ellipse => {
                path.clear();
                if let Some(rect) = Rect::from_xywh(x, y, a, b) {
                    match cmd.op {
                        Op::Ellipse => path.push_oval(rect),
                        Op::RoundRect => rounded_rect(&mut path, rect, cmd.tag as f32 / 1000.0),
                        _ => path.push_rect(rect),
                    }
                }
            }
            Op::Arc => unit_arc(&mut path, x, y),
            Op::TransformArc => {
                // Transform the geometry before stroking to preserve the pen width.
                let transform = Transform::from_translate(x, y).pre_scale(a, b);
                let arc = path.finish().and_then(|arc| arc.transform(transform));
                path = PathBuilder::new();
                if let Some(arc) = arc {
                    path.push_path(&arc);
                }
            }
            Op::Fill | Op::Stroke | Op::FillGradient | Op::StrokeGradient | Op::Symbol => {
                // A stroke may reuse the path just filled. Symbols leave it intact.
                let shape = if cmd.op == Op::Symbol {
                    symbol(cmd.tag, x, y, a, b)
                } else {
                    path.clone().finish()
                };
                let Some(shape) = shape else { continue };
                let stroke = match cmd.op {
                    Op::Stroke => Some(Stroke {
                        width: y,
                        line_cap: if a == 1.0 {
                            LineCap::Round
                        } else {
                            LineCap::Butt
                        },
                        ..Stroke::default()
                    }),
                    Op::StrokeGradient => Some(Stroke {
                        width: x,
                        ..Stroke::default()
                    }),
                    _ => None,
                };
                state.paint(pixmap, &shape, stroke, |shadow| match cmd.op {
                    Op::FillGradient | Op::StrokeGradient => gradient.shader(shadow),
                    Op::Symbol => {
                        Shader::SolidColor(if shadow { Color::BLACK } else { Color::WHITE })
                    }
                    _ => Shader::SolidColor(ink(cmd.tag, x, shadow)),
                });
            }
            Op::Clip => {
                if let Some(path) = path.clone().finish() {
                    if let Some(mask) = &mut state.clip {
                        Rc::make_mut(mask).intersect_path(
                            &path,
                            FillRule::Winding,
                            true,
                            state.transform,
                        );
                    } else if let Some(mut mask) = Mask::new(pixmap.width(), pixmap.height()) {
                        mask.fill_path(&path, FillRule::Winding, true, state.transform);
                        state.clip = Some(Rc::new(mask));
                    }
                }
            }
            Op::Save => stack.push(state.clone()),
            Op::Restore => {
                if let Some(saved) = stack.pop() {
                    state = saved;
                }
            }
            Op::Translate => state.transform = state.transform.pre_translate(x, y),
            Op::Rotate => state.transform = state.transform.pre_rotate(x.to_degrees()),
            Op::Scale => state.transform = state.transform.pre_scale(x, y),
            Op::Opacity => state.opacity *= x.clamp(0.0, 1.0),
            Op::BeginLayer => {
                // Fade the flattened layer once so that overlapping shapes stay opaque together.
                let Some(mut layer) = Pixmap::new(pixmap.width(), pixmap.height()) else {
                    return;
                };
                paint_layer(&mut layer, commands, state.transform, 1.0, glyph);
                if let Some((y, rows)) = visible_rows(&layer) {
                    state.blit(pixmap, rows, y, Transform::identity());
                }
            }
            Op::EndLayer => return,
            Op::Gradient => {
                gradient.start = Point::from_xy(x, y);
                gradient.end = Point::from_xy(a, b);
                gradient.stops.clear();
            }
            Op::Stop => gradient.stops.push((cmd.tag, x)),
            Op::Glyph => {
                let Some(mut image) = char::from_u32(cmd.tag).and_then(|ch| glyph(ch, x)) else {
                    continue;
                };
                let color = ink(y as u32, 1.0, false);
                for pixel in image.pixels_mut() {
                    let mut tint = color;
                    tint.apply_opacity(f32::from(pixel.alpha()) / 255.0);
                    *pixel = tint.premultiply().to_color_u8();
                }
                let transform = state
                    .transform
                    .pre_translate(-0.5 * image.width() as f32, -0.5 * image.height() as f32);
                state.blit(pixmap, image.as_ref(), 0, transform);
            }
            Op::Shadow => state.shadow = Some((x, y, a)),
        }
    }
}

// Flattened layers already use destination coordinates. Borrow whole rows so
// the stride stays unchanged and the parent's mask remains in screen space.
fn visible_rows(layer: &Pixmap) -> Option<(i32, PixmapRef<'_>)> {
    let width = layer.width() as usize;
    let pixels = layer.pixels();
    let top = pixels.iter().position(|p| p.alpha() != 0)? / width;
    let bottom = pixels.iter().rposition(|p| p.alpha() != 0)? / width + 1;
    let stride = width * BYTES_PER_PIXEL;
    let data = &layer.data()[top * stride..bottom * stride];
    let rows = PixmapRef::from_bytes(data, layer.width(), (bottom - top) as u32)?;
    Some((top as i32, rows))
}

impl State {
    fn blit(&self, pixmap: &mut Pixmap, image: PixmapRef<'_>, y: i32, transform: Transform) {
        let paint = PixmapPaint {
            opacity: self.opacity,
            quality: FilterQuality::Bilinear,
            ..PixmapPaint::default()
        };
        pixmap.draw_pixmap(0, y, image, &paint, transform, self.clip.as_deref());
    }

    fn paint(
        &self,
        pixmap: &mut Pixmap,
        path: &Path,
        stroke: Option<Stroke>,
        shader: impl Fn(bool) -> Shader<'static>,
    ) {
        let mut render = |mut shader: Shader<'static>, transform, opacity| {
            shader.apply_opacity(opacity);
            let paint = Paint {
                shader,
                ..Paint::default()
            };
            let mask = self.clip.as_deref();
            if let Some(stroke) = &stroke {
                pixmap.stroke_path(path, &paint, stroke, transform, mask);
            } else {
                pixmap.fill_path(path, &paint, FillRule::Winding, transform, mask);
            }
        };
        if let Some((alpha, radius, offset)) = self.shadow {
            // A small binomial kernel softens the flyover shadow without blurring a full panel.
            let taps = [(-radius, 0.25), (0.0, 0.5), (radius, 0.25)];
            let black = shader(true);
            for (x, wx) in taps {
                for (y, wy) in taps {
                    render(
                        black.clone(),
                        self.transform.pre_translate(x, y + offset),
                        self.opacity * alpha * wx * wy,
                    );
                }
            }
        }
        render(shader(false), self.transform, self.opacity);
    }
}

#[derive(Default)]
struct Gradient {
    start: Point,
    end: Point,
    stops: Vec<(u32, f32)>,
}

impl Gradient {
    fn shader(&self, shadow: bool) -> Shader<'static> {
        let span = self.stops.len().saturating_sub(1).max(1) as f32;
        let stops = self
            .stops
            .iter()
            .enumerate()
            .map(|(i, &(tag, alpha))| GradientStop::new(i as f32 / span, ink(tag, alpha, shadow)))
            .collect();
        LinearGradient::new(
            self.start,
            self.end,
            stops,
            SpreadMode::Pad,
            Transform::identity(),
        )
        .unwrap_or(Shader::SolidColor(Color::TRANSPARENT))
    }
}

fn ink(tag: u32, alpha: f32, shadow: bool) -> Color {
    if tag == Ink::Clear as u32 {
        return Color::TRANSPARENT;
    }
    let [r, g, b] = if shadow {
        [0, 0, 0]
    } else {
        match tag {
            t if t == Ink::Ivory as u32 => [230, 240, 230],
            t if t == Ink::Silver as u32 => [184, 204, 201],
            t if t == Ink::Brass as u32 => [242, 209, 156],
            t if t == Ink::Slate as u32 => [51, 71, 82],
            t if t == Ink::Brick as u32 => [135, 94, 79],
            t if t == Ink::Black as u32 => [0, 0, 0],
            t if t == Ink::Coral as u32 => [230, 135, 120],
            t if t == Ink::Sage as u32 => [156, 194, 161],
            t if t == Ink::Sky as u32 => [133, 181, 209],
            _ => [255, 255, 255],
        }
    };
    Color::from_rgba8(r, g, b, (alpha.clamp(0.0, 1.0) * 255.0).round() as u8)
}

fn rounded_rect(path: &mut PathBuilder, rect: Rect, radius: f32) {
    let (x, y, right, bottom) = (rect.left(), rect.top(), rect.right(), rect.bottom());
    let r = radius.min(0.5 * rect.width().min(rect.height()));
    let k = r * 0.5522848;
    path.move_to(x + r, y);
    path.line_to(right - r, y);
    path.cubic_to(right - r + k, y, right, y + r - k, right, y + r);
    path.line_to(right, bottom - r);
    path.cubic_to(
        right,
        bottom - r + k,
        right - r + k,
        bottom,
        right - r,
        bottom,
    );
    path.line_to(x + r, bottom);
    path.cubic_to(x + r - k, bottom, x, bottom - r + k, x, bottom - r);
    path.line_to(x, y + r);
    path.cubic_to(x, y + r - k, x + r - k, y, x + r, y);
    path.close();
}

fn unit_arc(path: &mut PathBuilder, start: f32, sweep: f32) {
    path.clear();
    let segments = (sweep.abs() / 90.0).ceil().max(1.0) as u32;
    let angle = sweep.to_radians() / segments as f32;
    let k = 4.0 / 3.0 * (angle * 0.25).tan();
    let (mut y, mut x) = start.to_radians().sin_cos();
    path.move_to(x, y);
    for i in 1..=segments {
        let (v, u) = (start.to_radians() + angle * i as f32).sin_cos();
        path.cubic_to(x - k * y, y + k * x, u + k * v, v - k * u, u, v);
        (x, y) = (u, v);
    }
}

fn symbol(tag: u32, x: f32, y: f32, width: f32, height: f32) -> Option<Path> {
    let mut p = PathBuilder::new();
    let transform = Transform::from_translate(x, y);
    let transform = if tag == 0 {
        p.move_to(0.5, 0.0);
        p.cubic_to(0.42, 0.19, 0.0, 0.46, 0.0, 0.68);
        p.cubic_to(0.0, 1.1, 1.0, 1.1, 1.0, 0.68);
        p.cubic_to(1.0, 0.46, 0.58, 0.19, 0.5, 0.0);
        transform.pre_scale(width, height)
    } else {
        // The plane is centered at the anchor and faces right, with a fixed aspect ratio.
        p.move_to(12.0, 0.0);
        p.quad_to(11.4, -1.7, 8.0, -1.7);
        for (x, y) in [
            (3.0, -1.7),
            (-2.0, -10.0),
            (-4.2, -10.0),
            (-1.9, -1.7),
            (-8.4, -1.2),
            (-10.5, -4.0),
            (-12.0, -4.0),
            (-11.1, 0.0),
            (-12.0, 4.0),
            (-10.5, 4.0),
            (-8.4, 1.2),
            (-1.9, 1.7),
            (-4.2, 10.0),
            (-2.0, 10.0),
            (3.0, 1.7),
            (8.0, 1.7),
        ] {
            p.line_to(x, y);
        }
        p.quad_to(11.4, 1.7, 12.0, 0.0);
        transform.pre_scale(width / 24.0, width / 24.0)
    };
    p.close();
    p.finish()?.transform(transform)
}

#[cfg(test)]
mod tests {
    use super::*;
    use avesd_core::overlay::frame::Canvas;

    #[test]
    fn clipped_nested_layer_keeps_the_final_row_at_its_original_position() {
        let mut scene = Canvas::default();
        scene.rect(1., 3., 1., 1.);
        scene.clip();
        scene.layer();
        scene.layer();
        scene.rect(0., 3., 3., 1.);
        scene.fill(Ink::Ivory, 1.);
        scene.end_layer();
        scene.end_layer();

        let mut image = Pixmap::new(3, 4).unwrap();
        draw(
            &mut image,
            &scene.0,
            Transform::identity(),
            1.,
            &mut |_, _| None,
        );
        let alpha = image.pixels().iter().map(|p| p.alpha()).collect::<Vec<_>>();
        assert_eq!(alpha, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 0]);
    }
}
