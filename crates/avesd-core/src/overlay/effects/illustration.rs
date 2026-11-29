use super::Effect;
use crate::overlay::frame::{Canvas, Ink::*, eased};

#[derive(Clone, Copy)]
pub(super) struct Drawing {
    pub seconds: f64,
    pub fields: fn(Moment) -> [f64; 3],
    pub mask: fn(Moment) -> TextMask,
    pub scene: fn(&mut Canvas, Moment),
    pub mark: fn(&mut Canvas, Moment),
}

#[derive(Clone, Copy, PartialEq)]
pub(super) struct TextLine {
    pub joint: f64,
    pub time: f64,
    pub end: f64,
}

#[derive(Clone, Copy)]
pub(super) struct Moment {
    pub p: f64,
    pub variation: f64,
    pub rising: bool,
    pub line: TextLine,
}

impl Moment {
    pub fn level(self) -> f64 {
        let travel = eased(self.p, 0.09, 0.78);
        if self.rising { travel } else { 1. - travel }
    }
}

/// Bounds in logical points from the icon center. The native text keeps its own layout.
#[derive(Default, Clone, Copy, Debug, PartialEq)]
#[repr(C)]
pub struct TextMask {
    pub left: f64,
    pub right: f64,
    pub top: f64,
    pub bottom: f64,
    pub active: bool,
}

impl TextMask {
    pub(super) fn across(left: f64, right: f64) -> Self {
        Self {
            left,
            right,
            top: -32.,
            bottom: 32.,
            active: true,
        }
    }
    pub(super) fn height(top: f64, bottom: f64, end: f64) -> Self {
        Self {
            left: -16.,
            right: end + 16.,
            top,
            bottom,
            active: true,
        }
    }
}

pub(super) fn unmasked(_: Moment) -> TextMask {
    TextMask::default()
}
pub(super) fn mix(a: f64, b: f64, u: f64) -> f64 {
    a + (b - a) * u
}
pub(super) fn captions(p: f64, hits: [f64; 3], span: f64) -> [f64; 3] {
    hits.map(|hit| eased(p, hit, hit + span))
}

pub struct Illustration {
    drawing: Drawing,
    rising: bool,
    line: TextLine,
}

impl Drawing {
    pub(super) fn play(self, rising: bool) -> Effect {
        Effect::Illustration(Illustration {
            drawing: self,
            rising,
            line: TextLine {
                joint: 65.,
                time: 134.,
                end: 172.,
            },
        })
    }
}

impl Illustration {
    pub(super) fn duration(&self) -> f64 {
        self.drawing.seconds
    }

    pub(in crate::overlay) fn set_line(
        &mut self,
        joint: f64,
        time: f64,
        end: f64,
        room: f64,
    ) -> bool {
        if joint.is_finite()
            && time.is_finite()
            && end.is_finite()
            && joint >= 0.
            && time >= joint
            && end >= time
        {
            let line = TextLine {
                joint: joint.min(room),
                time: time.min(room),
                end: end.min(room),
            };
            if line != self.line {
                self.line = line;
                return true;
            }
        }
        false
    }

    fn moment(&self, p: f64, variation: f64) -> Moment {
        Moment {
            p: p.clamp(0., 1.),
            variation,
            rising: self.rising,
            line: self.line,
        }
    }

    pub(in crate::overlay) fn text_mask(&self, p: f64, variation: f64, reading: f64) -> TextMask {
        if p >= 1. || reading >= 1. {
            return TextMask::default();
        }
        let mut mask = (self.drawing.mask)(self.moment(p, variation));
        if mask.active && reading > 0. {
            mask.left = mix(mask.left, -16., reading);
            mask.right = mix(mask.right, self.line.end + 16., reading);
            mask.top = mix(mask.top, -32., reading);
            mask.bottom = mix(mask.bottom, 32., reading);
        }
        mask
    }

    pub(super) fn icon(&self, c: &mut Canvas, t: f64, variation: f64, dismissal: f64) {
        let p = t / self.duration();
        (self.drawing.mark)(c, self.moment(mix(p, 1., dismissal), variation));
    }
    pub(super) fn scenery(
        &self,
        c: &mut Canvas,
        t: f64,
        variation: f64,
        dismissal: f64,
        visible: bool,
    ) -> [f64; 4] {
        let m = self.moment(t / self.duration(), variation);
        if visible {
            (self.drawing.scene)(c, m);
        }
        let [place, change, time] = (self.drawing.fields)(m);
        [eased(m.p, 0., 0.065).max(dismissal), place, change, time]
    }
}

pub(super) fn ring(c: &mut Canvas, x: f64, y: f64, r: f64, age: f64) {
    if age <= 0. || age >= 1. {
        return;
    }
    let radius = 1. + r * (1. - (1. - age).powi(2));
    c.ellipse(x - radius, y - 0.21 * radius, radius * 2., radius * 0.42);
    c.stroke(Sky, 0.92 * (1. - age), 1.15, true);
}
pub(super) fn oval(
    c: &mut Canvas,
    x: f64,
    y: f64,
    rx: f64,
    ry: f64,
    ink: crate::overlay::frame::Ink,
    alpha: f64,
) {
    c.ellipse(x - rx, y - ry, rx * 2., ry * 2.);
    c.fill(ink, alpha);
}

/// A bead tapers toward its point of attachment; (x, y) is its round end.
pub(super) fn bead(c: &mut Canvas, x: f64, y: f64, r: f64, stretch: f64) {
    c.begin();
    c.mov(x, y - r * stretch);
    c.quad(x + r, y, x + r * 0.64, y - r * 0.78);
    c.quad(x - r, y, x, y + r * 1.78);
    c.quad(x, y - r * stretch, x - r * 0.88, y - r * 0.66);
    c.close();
    c.fill(Sky, 0.93);
    c.stroke(Ivory, 0.87, 0.65, true);
    oval(
        c,
        x - r * 0.33,
        y - r * 0.23,
        r * 0.22,
        r * 0.29,
        White,
        0.92,
    );
}
