use avesd_desktop::{Result, Session, TransientDisplayError};
use std::{
    io::ErrorKind,
    os::{fd::AsFd, unix::fs::FileExt},
    thread,
    time::{Duration, Instant},
};
use wayland_client::{
    Connection, Dispatch, EventQueue, QueueHandle,
    backend::WaylandError,
    delegate_noop,
    protocol::{
        wl_buffer, wl_callback, wl_compositor, wl_region, wl_registry, wl_shm, wl_shm_pool,
        wl_surface,
    },
};
use wayland_protocols_wlr::layer_shell::v1::client::{
    zwlr_layer_shell_v1::{Layer, ZwlrLayerShellV1},
    zwlr_layer_surface_v1::{self, Anchor, KeyboardInteractivity, ZwlrLayerSurfaceV1},
};

#[derive(Default)]
struct State {
    compositor: Option<wl_compositor::WlCompositor>,
    shm: Option<wl_shm::WlShm>,
    shell: Option<ZwlrLayerShellV1>,
    registry_done: bool,
    configured: bool,
    closed: bool,
    busy: [Option<wl_buffer::WlBuffer>; 2],
    scale: i32,
}

delegate_noop!(State: ignore wl_compositor::WlCompositor);
delegate_noop!(State: ignore wl_shm::WlShm);
delegate_noop!(State: ignore wl_shm_pool::WlShmPool);
delegate_noop!(State: ignore wl_region::WlRegion);
delegate_noop!(State: ignore ZwlrLayerShellV1);

impl Dispatch<wl_registry::WlRegistry, ()> for State {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global {
            name,
            interface,
            version,
        } = event
        {
            match interface.as_str() {
                "wl_compositor" if version >= 4 => {
                    state.compositor = Some(registry.bind(name, version.min(6), qh, ()))
                }
                "wl_shm" => state.shm = Some(registry.bind(name, 1, qh, ())),
                "zwlr_layer_shell_v1" => state.shell = Some(registry.bind(name, 1, qh, ())),
                _ => {}
            }
        }
    }
}

impl Dispatch<wl_callback::WlCallback, ()> for State {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        _: wl_callback::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        state.registry_done = true;
    }
}

impl Dispatch<wl_surface::WlSurface, ()> for State {
    fn event(
        state: &mut Self,
        _: &wl_surface::WlSurface,
        event: wl_surface::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_surface::Event::PreferredBufferScale { factor } = event {
            state.scale = factor.clamp(1, 4);
        }
    }
}

impl Dispatch<ZwlrLayerSurfaceV1, ()> for State {
    fn event(
        state: &mut Self,
        layer: &ZwlrLayerSurfaceV1,
        event: zwlr_layer_surface_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_layer_surface_v1::Event::Configure { serial, .. } => {
                layer.ack_configure(serial);
                state.configured = true;
            }
            zwlr_layer_surface_v1::Event::Closed => state.closed = true,
            _ => {}
        }
    }
}

impl Dispatch<wl_buffer::WlBuffer, usize> for State {
    fn event(
        state: &mut Self,
        buffer: &wl_buffer::WlBuffer,
        event: wl_buffer::Event,
        index: &usize,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_buffer::Event::Release = event
            && state.busy[*index].as_ref() == Some(buffer)
        {
            state.busy[*index] = None;
        }
    }
}

impl State {
    // Keep both the initial handshake and buffer waits bounded even if the compositor stalls.
    fn wait(&mut self, queue: &mut EventQueue<Self>, ready: impl Fn(&Self) -> bool) -> Result<()> {
        let start = Instant::now();
        loop {
            queue.flush()?;
            if let Some(guard) = queue.prepare_read() {
                match guard.read() {
                    Ok(_) => {}
                    Err(WaylandError::Io(e)) if e.kind() == ErrorKind::WouldBlock => {}
                    Err(e) => return Err(e.into()),
                }
            }
            queue.dispatch_pending(self)?;
            if self.closed || ready(self) {
                return Ok(());
            }
            if start.elapsed() >= Duration::from_secs(3) {
                return Err(TransientDisplayError("Wayland compositor stopped responding").into());
            }
            thread::sleep(Duration::from_millis(4));
        }
    }
}

pub(crate) fn show(session: &mut Session) -> Result<()> {
    let conn = Connection::connect_to_env()?;
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let mut state = State {
        scale: 1,
        ..State::default()
    };
    conn.display().get_registry(&qh, ());
    conn.display().sync(&qh, ());
    state.wait(&mut queue, |s| s.registry_done)?;
    let shell = state
        .shell
        .take()
        .ok_or("This compositor does not support zwlr_layer_shell_v1. Try XWayland.")?;
    let compositor = state
        .compositor
        .take()
        .ok_or("Wayland requires wl_compositor v4")?;
    let shm = state.shm.take().ok_or("Wayland requires wl_shm")?;
    let surface = compositor.create_surface(&qh, ());
    let layer = shell.get_layer_surface(&surface, None, Layer::Overlay, "avesd".into(), &qh, ());
    let (w, h) = session.size(1.);
    layer.set_size(w, h);
    layer.set_anchor(Anchor::Top | Anchor::Right);
    layer.set_margin(32, 0, 0, 0);
    layer.set_keyboard_interactivity(KeyboardInteractivity::None);
    let empty = compositor.create_region(&qh, ());
    surface.set_input_region(Some(&empty));
    empty.destroy();
    surface.commit();
    state.wait(&mut queue, |s| s.configured)?;
    if state.closed {
        return Err(TransientDisplayError("Compositor closed the overlay before playback").into());
    }

    // A new preferred scale needs fresh storage, even during a static hold.
    // Keep the session and clock alive. Never reuse memory the compositor may still read.
    loop {
        let scale = state.scale;
        state.busy = [None, None];
        surface.set_buffer_scale(scale);
        let (width, height) = (w as i32 * scale, h as i32 * scale);
        let stride = width * 4;
        let size = height * stride;
        let runtime = std::env::var_os("XDG_RUNTIME_DIR")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(std::env::temp_dir);
        let file = tempfile::tempfile_in(runtime)?;
        file.set_len((size * 2) as u64)?;
        let pool = shm.create_pool(file.as_fd(), size * 2, &qh, ());
        let buffers = [0usize, 1].map(|i| {
            pool.create_buffer(
                size * i as i32,
                width,
                height,
                stride,
                wl_shm::Format::Argb8888,
                &qh,
                i,
            )
        });
        pool.destroy();
        while !state.closed && state.scale == scale {
            let start = Instant::now();
            if !session.advance(None, f64::from(scale)) {
                break;
            }
            if let Some(bytes) = session.frame() {
                // Slot 1 is free whenever slot 0 is still owned by the compositor.
                let index = usize::from(state.busy[0].is_some());
                file.write_all_at(bytes, index as u64 * size as u64)?;
                state.busy[index] = Some(buffers[index].clone());
                surface.attach(Some(&buffers[index]), 0, 0);
                surface.damage_buffer(0, 0, width, height);
                surface.commit();
                conn.flush()?;
                session.submitted()?;
            }
            thread::sleep(Duration::from_millis(16).saturating_sub(start.elapsed()));
            state.wait(&mut queue, |s| {
                s.scale != scale || s.busy.iter().any(Option::is_none)
            })?;
        }
        for buffer in buffers {
            buffer.destroy();
        }
        if state.closed || state.scale == scale {
            break;
        }
    }
    layer.destroy();
    surface.destroy();
    conn.flush()?;
    Ok(())
}
