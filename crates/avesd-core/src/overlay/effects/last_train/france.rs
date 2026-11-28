use super::lettering;
use crate::overlay::frame::{Canvas, Ink::*, eased};
use std::f64::consts::TAU;

pub(super) fn clock_minutes(time: &str) -> Option<u16> {
    let (hour, minute) = time.split_once(':')?;
    let hour = hour.parse::<u16>().ok()?;
    let minute = minute.parse::<u16>().ok()?;
    (hour < 24 && minute < 60).then(|| hour * 60 + minute)
}

pub(super) fn icon(c: &mut Canvas, t: f64, minutes: u16) {
    c.ellipse(-9., -9., 18., 18.);
    c.fill(Slate, 1.);
    c.stroke(Silver, 0.87, 0.9, true);
    c.ellipse(-7.85, -7.85, 15.7, 15.7);
    c.fill(Ivory, 1.);
    for i in 0..12 {
        let (dx, dy) = ((i as f64 * TAU / 12.).sin(), -(i as f64 * TAU / 12.).cos());
        let inner = if i % 3 == 0 { 5.45 } else { 6.45 };
        c.line(
            (inner * dx, inner * dy),
            (7.15 * dx, 7.15 * dy),
            Slate,
            0.86,
            0.75,
        );
    }

    // The second hand reaches twelve before the minute wheel engages.
    let seconds = -0.25 * (1. - eased(t, 0.48, 1.25));
    let minute = f64::from(minutes) - 1. + eased(t, 1.25, 1.41);
    let hand = |c: &mut Canvas, turn: f64, length, width, ink| {
        let (x, y) = ((turn * TAU).sin(), -(turn * TAU).cos());
        c.line(
            (-x * 1.15, -y * 1.15),
            (x * length, y * length),
            ink,
            1.,
            width,
        );
    };
    hand(c, seconds, 6.6, 0.88, Brick);
    hand(c, minute / 720., 3.9, 1.65, Slate);
    hand(c, minute / 60., 5.65, 1.12, Slate);
    c.ellipse(-0.95, -0.95, 1.9, 1.9);
    c.fill(Brick, 1.);
}

pub(super) fn scenery(c: &mut Canvas, t: f64, time: &str) {
    c.round_rect(14., -13., 87., 26., 2.3);
    c.fill(Slate, 1.);
    c.stroke(Silver, 0.83, 0.8, true);
    lettering(c, "DÉPARTS", (21., -7.3), 7., 5.2, Ivory);
    c.round_rect(16., -2.1, 83., 13.2, 0.9);
    c.fill(Black, 0.38);
    c.save();
    c.clip();
    let roll = eased(t, 1.50, 2.12);
    c.translate(0., -14. * roll);
    lettering(c, time, (23., 4.6), 10.7, 7.1, Brass);
    let arrow = 84. + 4. * eased(t, 1.33, 1.58);
    c.line((arrow - 8., 4.5), (arrow + 2.3, 4.5), Ivory, 0.94, 1.2);
    c.line((arrow - 0.6, 1.8), (arrow + 2.3, 4.5), Ivory, 0.94, 1.1);
    c.line((arrow + 2.3, 4.5), (arrow - 0.6, 7.2), Ivory, 0.94, 1.1);
    c.line((21., 18.6), (32., 18.6), Silver, 0.48, 0.9);
    c.restore();
}
