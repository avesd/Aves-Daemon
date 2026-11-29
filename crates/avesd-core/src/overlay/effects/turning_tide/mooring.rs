use crate::overlay::frame::{Canvas, Ink::*, eased};

pub(in crate::overlay::effects) fn draw(
    c: &mut Canvas,
    icon: bool,
    t: f64,
    v: f64,
    room: f64,
    rising: bool,
) {
    let fall = eased(t, 1., 5.15);
    let fall = if rising { 1. - fall } else { fall };
    let moving = 4. * fall * (1. - fall);
    let heave = (t * 2.1 + v).sin() * moving;
    // At low water the bow is pulled slightly closer to the fixed quay.
    let x = (room - 28.).clamp(32., 125.) + v * 4. - 4. * fall;
    let level = 5. + 42. * fall + 0.48 * heave;
    let roll = -0.035 + 0.067 * fall + 0.020 * heave;
    let (sin, cos) = roll.sin_cos();
    let (eye_x, eye_y) = (-12.9, -3.9);
    let dx = x + eye_x * cos - eye_y * sin - 3.;
    let dy = level + eye_x * sin + eye_y * cos - 0.8;
    let sag = (22. + v * 1.3) * (1. - fall).powf(0.68) + 0.35;
    let point = |u: f64| (3. + dx * u, 0.8 + dy * u + 4. * sag * u * (1. - u));
    let rope = |c: &mut Canvas, a: f64, b: f64| {
        let (sx, sy) = point(a);
        let (ex, ey) = point(b);
        c.begin();
        c.mov(sx, sy);
        c.quad(
            ex,
            ey,
            sx + dx * (b - a) / 2.,
            sy + (dy + 4. * sag * (1. - 2. * a)) * (b - a) / 2.,
        );
        c.gradient(
            (0., level + 2.6),
            (0., level + 7.8),
            &[(Brass, 1.), (Silver, 0.68), (Sky, 0.46)],
        );
        c.stroke_gradient(1.45);
    };
    let collar = 5.6 / dx;
    let depart = 1. - eased(t, 5.03, 5.74);
    if icon {
        c.round_rect(-8., -6., 3., 12., 1.);
        c.fill(Slate, 1.);
        c.stroke(Silver, 1., 0.85, false);
        c.line((-5.3, -0.9), (-2.9, -0.9), Silver, 1., 1.45);
        c.ellipse(-3.5, -3.5, 7., 8.);
        c.stroke(Ivory, 1., 1.4, false);
        // The short rope settles back against the ring as the boat clears.
        rope(c, 0., collar * (0.33 + 0.67 * depart));
        return;
    }
    if depart == 0. {
        return;
    }
    c.opacity(eased(t, 0., 0.46) * depart);
    // A slack line can dip into the water twice. Mark the surface only at its intersections.
    let waterline = level + 4.2;
    let slope = dy + 4. * sag;
    let discriminant = slope * slope - 16. * sag * (waterline - 0.8);
    if discriminant > 0. {
        let root = discriminant.sqrt();
        for u in [(slope - root) / (8. * sag), (slope + root) / (8. * sag)] {
            if (collar..1.).contains(&u) {
                let contact = point(u).0;
                let glint = eased(root, 0., 18.) * eased(1. - u, 0., 0.12);
                c.line(
                    (contact - 3., waterline),
                    (contact + 3., waterline + 0.15),
                    Silver,
                    glint * 0.46,
                    0.68,
                );
            }
        }
    }
    c.line(
        (x - 22., level + 4.3),
        (x - 6., level + 4.3),
        Silver,
        0.48,
        0.75,
    );
    c.line(
        (x + 4., level + 4.3),
        (x + 21., level + 4.0),
        Silver,
        0.45,
        0.75,
    );
    c.line(
        (x - 11., level + 7.2),
        (x + 4., level + 7.2),
        Silver,
        0.35,
        0.65,
    );
    c.save();
    c.translate(x, level);
    c.rotate(roll);
    c.begin();
    c.mov(-16., -3.1);
    c.quad(15.4, -2.1, -6., -0.8);
    c.to(13.5, 2.);
    c.quad(-16., -3.1, -5., 8.6);
    c.close();
    c.fill(Slate, 1.);
    c.stroke(Silver, 1., 1., false);
    c.begin();
    c.mov(-15., -2.7);
    c.quad(15., -2., -7., -0.5);
    c.stroke(Brass, 1., 1.15, false);
    c.face(
        &[(-3., -2.), (-1.4, -7.2), (6., -7.2), (8.4, -2.2)],
        Ivory,
        1.,
        Some(Slate),
    );
    c.face(
        &[(-0.7, -6.3), (1.5, -6.3), (1.5, -3.8), (-1.4, -3.8)],
        Slate,
        1.,
        None,
    );
    c.face(
        &[(2.7, -6.3), (5.4, -6.3), (6.3, -3.8), (2.7, -3.8)],
        Slate,
        1.,
        None,
    );
    c.line((-2.1, -7.45), (6.3, -7.45), Silver, 1., 0.9);
    c.line((-13., -2.8), (eye_x, eye_y), Brass, 1., 0.9);
    c.ellipse(eye_x - 0.72, eye_y - 0.72, 1.44, 1.44);
    c.stroke(Ivory, 1., 0.72, true);
    c.restore();
    rope(c, collar * (0.33 + 0.67 * depart), 1.);
}
