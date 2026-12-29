use avesd_desktop::{Rect, Result, Session};
use std::{
    process::Command,
    thread,
    time::{Duration, Instant},
};
use x11rb::{
    connection::Connection,
    image::{BitsPerPixel, Image, ScanlinePad},
    protocol::{
        Event,
        randr::ConnectionExt as _,
        render::ConnectionExt as _,
        shape::{ConnectionExt as _, SK, SO},
        xproto::*,
    },
    rust_connection::RustConnection,
    wrapper::ConnectionExt as _,
};

fn monitor(conn: &RustConnection, screen: &Screen) -> Result<Rectangle> {
    let pointer = conn
        .query_pointer(screen.root)?
        .reply()
        .ok()
        .filter(|p| p.same_screen);
    if let Some(pointer) = pointer
        && let Ok(cookie) = conn.randr_query_version(1, 5)
        && let Ok(version) = cookie.reply()
        && (version.major_version, version.minor_version) >= (1, 5)
        && let Ok(reply) = conn.randr_get_monitors(screen.root, true)?.reply()
        && let Some(m) = reply.monitors.iter().find(|m| {
            (0..i32::from(m.width)).contains(&(i32::from(pointer.root_x) - i32::from(m.x)))
                && (0..i32::from(m.height)).contains(&(i32::from(pointer.root_y) - i32::from(m.y)))
        })
    {
        return Ok(Rectangle {
            x: m.x,
            y: m.y,
            width: m.width,
            height: m.height,
        });
    }
    Ok(Rectangle {
        x: 0,
        y: 0,
        width: screen.width_in_pixels,
        height: screen.height_in_pixels,
    })
}

fn scale_factor(conn: &RustConnection, root: Window) -> Result<f64> {
    let resources = conn
        .get_property(
            false,
            root,
            AtomEnum::RESOURCE_MANAGER,
            AtomEnum::STRING,
            0,
            65536,
        )?
        .reply()?;
    let dpi = String::from_utf8_lossy(&resources.value)
        .lines()
        .find_map(|line| {
            line.trim()
                .strip_prefix("Xft.dpi:")?
                .trim()
                .parse::<f64>()
                .ok()
        })
        .filter(|dpi| dpi.is_finite() && *dpi > 0.)
        .unwrap_or(96.);
    Ok((dpi / 96.).clamp(1., 4.))
}

fn argb_visual(conn: &RustConnection, screen: usize) -> Result<Visualid> {
    conn.render_query_version(0, 11)?.reply()?;
    let reply = conn.render_query_pict_formats()?.reply()?;
    let argb = reply
        .formats
        .iter()
        .find(|f| {
            let d = f.direct;
            f.depth == 32
                && (d.alpha_shift, d.red_shift, d.green_shift, d.blue_shift) == (24, 16, 8, 0)
                && [d.alpha_mask, d.red_mask, d.green_mask, d.blue_mask] == [255; 4]
        })
        .ok_or("The X server has no ARGB32 format")?;
    reply.screens[screen]
        .depths
        .iter()
        .flat_map(|d| &d.visuals)
        .find(|v| v.format == argb.id)
        .map(|v| v.visual)
        .ok_or_else(|| "This screen has no ARGB32 visual".into())
}

// A server without a compositor would show a black rectangle around the artwork.
// In that case keep a one-bit bounding mask separate from the input region.
struct Cutout {
    pixmap: Pixmap,
    gc: Gcontext,
    mask: Image<'static>,
    visible: bool,
}

impl Cutout {
    fn new(
        conn: &RustConnection,
        screen: usize,
        window: Window,
        w: u16,
        h: u16,
    ) -> Result<Option<Self>> {
        let selection = format!("_NET_WM_CM_S{screen}");
        let atom = conn.intern_atom(false, selection.as_bytes())?.reply()?.atom;
        if conn.get_selection_owner(atom)?.reply()?.owner != x11rb::NONE
            || conn.query_extension(b"XWAYLAND")?.reply()?.present
        {
            return Ok(None);
        }
        let pixmap = conn.generate_id()?;
        let gc = conn.generate_id()?;
        conn.create_pixmap(1, pixmap, window, w, h)?;
        conn.create_gc(gc, pixmap, &CreateGCAux::new())?;
        Ok(Some(Self {
            pixmap,
            gc,
            visible: false,
            mask: Image::allocate_native(w, h, 1, conn.setup())?,
        }))
    }

    fn update_mask(&mut self, frame: &[u8]) {
        self.visible = false;
        self.mask.data_mut().fill(0);
        for (y, row) in frame
            .chunks_exact(usize::from(self.mask.width()) * 4)
            .enumerate()
        {
            for (x, pixel) in row.chunks_exact(4).enumerate() {
                if pixel[3] >= 64 {
                    self.visible = true;
                    self.mask.put_pixel(x as u16, y as u16, 1);
                }
            }
        }
    }

    fn update(&mut self, conn: &RustConnection, window: Window, frame: &[u8]) -> Result<()> {
        self.update_mask(frame);
        self.mask.put(conn, self.pixmap, self.gc, 0, 0)?;
        conn.shape_mask(SO::SET, SK::BOUNDING, window, 0, 0, self.pixmap)?;
        Ok(())
    }
}

#[test]
fn cutout_tracks_the_pixels_left_on_expose() {
    let mut cutout = Cutout {
        pixmap: 0,
        gc: 0,
        mask: Image::allocate(
            2,
            1,
            ScanlinePad::Pad8,
            1,
            BitsPerPixel::B1,
            x11rb::image::ImageOrder::LsbFirst,
        ),
        visible: false,
    };
    for alpha in [0, 1, 63, 64, 0] {
        cutout.update_mask(&[0, 0, 0, alpha, 0, 0, 0, 0]);
        assert_eq!(cutout.visible, alpha >= 64);
        assert_eq!(cutout.mask.get_pixel(0, 0), u32::from(alpha >= 64));
    }
}

fn set_input(conn: &RustConnection, window: Window, link: Option<Rect>) -> Result<()> {
    let region = link.map(|r| Rectangle {
        x: r.x as i16,
        y: r.y as i16,
        width: r.width as u16,
        height: r.height as u16,
    });
    conn.shape_rectangles(
        SO::SET,
        SK::INPUT,
        ClipOrdering::UNSORTED,
        window,
        0,
        0,
        region.as_slice(),
    )?
    .check()?;
    Ok(())
}

fn over_link(event: &ButtonPressEvent, link: Option<Rect>) -> bool {
    link.is_some_and(|r| r.contains((i32::from(event.event_x), i32::from(event.event_y))))
}

fn open(url: &str) {
    let mut command = Command::new("xdg-open");
    command.arg(url);
    thread::spawn(move || match command.status() {
        Ok(status) if status.success() => {}
        Ok(status) => eprintln!("xdg-open exited with {status}"),
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => {
            eprintln!("Install xdg-utils to open detail links with xdg-open.");
        }
        Err(err) => eprintln!("Cannot open the detail link: {err}"),
    });
}

pub(crate) fn show(session: &mut Session) -> Result<()> {
    let (conn, index) =
        x11rb::connect(None).map_err(|e| format!("Cannot connect to X11 or XWayland: {e}"))?;
    let screen = &conn.setup().roots[index];
    let shape = conn.shape_query_version()?.reply()?;
    if (shape.major_version, shape.minor_version) < (1, 1) {
        return Err("X Shape 1.1 is required for click-through overlays".into());
    }
    let area = monitor(&conn, screen)?;
    let scale = scale_factor(&conn, screen.root)?;
    let (width, height) = session.size(scale);
    let (w, h) = (u16::try_from(width)?, u16::try_from(height)?);
    let x = i32::from(area.x) + i32::from(area.width.saturating_sub(w));
    let y = i32::from(area.y) + i32::from(area.height.saturating_sub(h)).min((32. * scale) as i32);
    let visual = argb_visual(&conn, index)?;
    let colormap = conn.generate_id()?;
    let window = conn.generate_id()?;
    conn.create_colormap(ColormapAlloc::NONE, colormap, screen.root, visual)?;
    conn.create_window(
        32,
        window,
        screen.root,
        x.try_into()?,
        y.try_into()?,
        w,
        h,
        0,
        WindowClass::INPUT_OUTPUT,
        visual,
        &CreateWindowAux::new()
            .override_redirect(1)
            .border_pixel(0)
            .background_pixel(0)
            .colormap(colormap)
            .event_mask(EventMask::BUTTON_PRESS | EventMask::BUTTON_RELEASE | EventMask::EXPOSURE),
    )?
    .check()?;
    conn.change_property8(
        PropMode::REPLACE,
        window,
        AtomEnum::WM_NAME,
        AtomEnum::STRING,
        b"Aves Daemon",
    )?;
    let property = conn.intern_atom(false, b"_NET_WM_WINDOW_TYPE")?;
    let notification = conn.intern_atom(false, b"_NET_WM_WINDOW_TYPE_NOTIFICATION")?;
    conn.change_property32(
        PropMode::REPLACE,
        window,
        property.reply()?.atom,
        AtomEnum::ATOM,
        &[notification.reply()?.atom],
    )?;
    set_input(&conn, window, None)?;
    let mut cutout = Cutout::new(&conn, index, window, w, h)?;
    let back = conn.generate_id()?;
    let gc = conn.generate_id()?;
    conn.create_pixmap(32, back, window, w, h)?;
    conn.create_gc(gc, back, &CreateGCAux::new().graphics_exposures(0))?;
    let mut mapped = false;
    let mut pressed = false;
    let mut link = None;
    loop {
        let start = Instant::now();
        let mut redraw = false;
        while let Some(event) = conn.poll_for_event()? {
            match event {
                Event::Error(error) => return Err(format!("X11 error: {error:?}").into()),
                Event::Expose(_) => redraw = true,
                Event::ButtonPress(e) if e.detail == 1 => pressed = over_link(&e, link),
                Event::ButtonRelease(e) if e.detail == 1 => {
                    if pressed
                        && over_link(&e, link)
                        && let Some(url) = session.url()
                    {
                        open(url);
                    }
                    pressed = false;
                }
                _ => {}
            }
        }
        // Pointer motion events are unavailable outside the link's input region.
        let point = conn
            .query_pointer(window)?
            .reply()
            .ok()
            .filter(|mouse| mouse.same_screen)
            .map(|mouse| (i32::from(mouse.win_x), i32::from(mouse.win_y)));
        if !session.advance(point, scale) {
            return Ok(());
        }
        if link != session.link() {
            pressed = false;
            link = session.link();
            set_input(&conn, window, link)?;
        }
        if let Some(bytes) = session.frame() {
            Image::new(
                w,
                h,
                ScanlinePad::Pad32,
                32,
                BitsPerPixel::B32,
                x11rb::image::ImageOrder::LsbFirst,
                bytes.into(),
            )?
            .put(&conn, back, gc, 0, 0)?;
            if let Some(cutout) = &mut cutout {
                cutout.update(&conn, window, bytes)?;
            }
            if !mapped {
                conn.map_window(window)?;
                mapped = true;
            }
            redraw = true;
        }
        if redraw {
            conn.copy_area(back, window, gc, 0, 0, 0, 0, w, h)?;
            conn.flush()?;
            if cutout.as_ref().is_none_or(|mask| mask.visible) {
                session.submitted()?;
            }
        }
        thread::sleep(Duration::from_millis(16).saturating_sub(start.elapsed()));
    }
}
