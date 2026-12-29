use avesd_desktop::{Rect, Result, Session};
use std::{
    io,
    ptr::{null, null_mut},
    thread,
    time::{Duration, Instant},
};
use windows_sys::{
    Win32::{
        Foundation::{HWND, LPARAM, LRESULT, POINT, RECT, WPARAM},
        Graphics::Gdi::{
            BLACK_BRUSH, GetMonitorInfoW, GetStockObject, HMONITOR, MONITOR_DEFAULTTONEAREST,
            MONITORINFO, MonitorFromPoint, MonitorFromWindow, PtInRect,
        },
        System::{
            Com::{
                COINIT_APARTMENTTHREADED, COINIT_DISABLE_OLE1DDE, CoInitializeEx, CoUninitialize,
            },
            LibraryLoader::GetModuleHandleW,
        },
        UI::{
            HiDpi::{
                DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, GetDpiForWindow,
                SetProcessDpiAwarenessContext,
            },
            Input::KeyboardAndMouse::{GetCapture, ReleaseCapture, SetCapture},
            Shell::ShellExecuteW,
            WindowsAndMessaging::*,
        },
    },
    core::{PCWSTR, w},
};

mod surface;

const CLASS: PCWSTR = w!("AvesdOverlay");

pub fn run() -> Result<()> {
    unsafe {
        check(SetProcessDpiAwarenessContext(
            DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
        ))?;
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            lpszClassName: CLASS,
            hInstance: GetModuleHandleW(null()),
            hCursor: LoadCursorW(null_mut(), IDC_HAND),
            hbrBackground: GetStockObject(BLACK_BRUSH),
            ..Default::default()
        };
        check(RegisterClassW(&class).into())?;
    }
    avesd_desktop::run(show)
}

fn check(success: i32) -> io::Result<()> {
    if success == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

unsafe extern "system" fn window_proc(hwnd: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    match msg {
        WM_MOUSEACTIVATE => return MA_NOACTIVATE as LRESULT,
        WM_DPICHANGED | WM_DISPLAYCHANGE | WM_SETTINGCHANGE => unsafe {
            // These notifications can be sent synchronously, outside the message pump.
            // Invalidate the press immediately; recalculate layout before the next frame.
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, 1);
            if GetCapture() == hwnd {
                ReleaseCapture();
            }
        },
        _ => {}
    }
    unsafe { DefWindowProcW(hwnd, msg, w, l) }
}

struct Window(HWND);

impl Window {
    fn create(work: RECT, owner: HWND) -> io::Result<Self> {
        let mut style = WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
        if owner.is_null() {
            style |= WS_EX_TRANSPARENT;
        }
        // Create on the selected monitor before requesting this window's DPI.
        let hwnd = unsafe {
            CreateWindowExW(
                style,
                CLASS,
                w!("Aves Daemon"),
                WS_POPUP,
                work.left,
                work.top,
                1,
                1,
                owner,
                null_mut(),
                GetModuleHandleW(null()),
                null(),
            )
        };
        if hwnd.is_null() {
            return Err(io::Error::last_os_error());
        }
        Ok(Self(hwnd))
    }

    fn move_to(&self, x: i32, y: i32) -> io::Result<()> {
        check(unsafe {
            SetWindowPos(
                self.0,
                null_mut(),
                x,
                y,
                0,
                0,
                SWP_NOACTIVATE | SWP_NOSIZE | SWP_NOZORDER,
            )
        })
    }

    fn placement_changed(&self) -> bool {
        unsafe { GetWindowLongPtrW(self.0, GWLP_USERDATA) != 0 }
    }

    fn place_link(&self, origin: POINT, link: Option<Rect>) -> io::Result<()> {
        unsafe {
            if GetCapture() == self.0 {
                ReleaseCapture();
            }
            if let Some(rect) = link {
                check(SetWindowPos(
                    self.0,
                    HWND_TOPMOST,
                    origin.x + rect.x,
                    origin.y + rect.y,
                    rect.width as i32,
                    rect.height as i32,
                    SWP_NOACTIVATE | SWP_SHOWWINDOW,
                ))?;
            } else {
                ShowWindow(self.0, SW_HIDE);
            }
        }
        Ok(())
    }

    fn pump(&self, overlay: &Window, url: Option<&str>) -> bool {
        unsafe {
            let mut msg = MSG::default();
            while PeekMessageW(&mut msg, null_mut(), 0, 0, PM_REMOVE) != 0 {
                match msg.message {
                    WM_QUIT => return false,
                    WM_LBUTTONDOWN if msg.hwnd == self.0 => {
                        SetCapture(self.0);
                    }
                    WM_LBUTTONUP if msg.hwnd == self.0 && GetCapture() == self.0 => {
                        ReleaseCapture();
                        let mut bounds = RECT::default();
                        if !overlay.placement_changed()
                            && !self.placement_changed()
                            && GetWindowRect(self.0, &mut bounds) != 0
                            && PtInRect(&bounds, msg.pt) != 0
                            && let Some(url) = url
                        {
                            open_link(url);
                        }
                    }
                    _ => {
                        DispatchMessageW(&msg);
                    }
                }
            }
            IsWindow(self.0) != 0
        }
    }
}

impl Drop for Window {
    fn drop(&mut self) {
        unsafe { DestroyWindow(self.0) };
    }
}

fn open_link(url: &str) {
    if !url.starts_with("https://") || url.contains('\0') {
        return;
    }
    let target: Vec<_> = url.encode_utf16().chain([0]).collect();
    let status = unsafe {
        let com = CoInitializeEx(
            null(),
            (COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE) as u32,
        );
        let status = ShellExecuteW(
            null_mut(),
            w!("open"),
            target.as_ptr(),
            null(),
            null(),
            SW_SHOWNORMAL,
        ) as isize;
        if com >= 0 {
            CoUninitialize();
        }
        status
    };
    if status <= 32 {
        eprintln!("Could not open the detail link (ShellExecuteW code {status})");
    }
}

fn pointer() -> Option<POINT> {
    let mut pos = POINT::default();
    (unsafe { GetCursorPos(&mut pos) } != 0).then_some(pos)
}

fn pointer_monitor() -> HMONITOR {
    unsafe { MonitorFromPoint(pointer().unwrap_or_default(), MONITOR_DEFAULTTONEAREST) }
}

fn work_area(screen: HMONITOR) -> io::Result<RECT> {
    let mut monitor = MONITORINFO {
        cbSize: size_of::<MONITORINFO>() as u32,
        ..Default::default()
    };
    check(unsafe { GetMonitorInfoW(screen, &mut monitor) })?;
    Ok(monitor.rcWork)
}

fn placement(
    overlay: &Window,
    session: &Session,
    work: RECT,
) -> Result<(f64, POINT, surface::Surface)> {
    let scale = f64::from(unsafe { GetDpiForWindow(overlay.0) }) / 96.;
    if scale == 0. {
        return Err(io::Error::last_os_error().into());
    }
    let (width, height) = session.size(scale);
    let origin = POINT {
        x: work.right - width as i32,
        y: work.top + (32. * scale).round() as i32,
    };
    Ok((scale, origin, surface::Surface::new(width, height)?))
}

fn show(session: &mut Session) -> Result<()> {
    let mut screen = pointer_monitor();
    let work = work_area(screen)?;
    let overlay = Window::create(work, null_mut())?;
    let (mut scale, mut origin, mut surface) = placement(&overlay, session, work)?;
    // Windows passes clicks through the artwork. A separate owned window catches
    // only clicks on the link. Alpha zero would also make this window pass through.
    let target = Window::create(work, overlay.0)?;
    check(unsafe { SetLayeredWindowAttributes(target.0, 0, 1, LWA_ALPHA) })?;
    let mut active = None;
    while target.pump(&overlay, session.url()) {
        let start = Instant::now();
        if overlay.placement_changed() || target.placement_changed() {
            target.place_link(origin, None)?;
            active = None;
            let work = work_area(screen).or_else(|_| {
                screen = pointer_monitor();
                work_area(screen)
            })?;
            // A monitor may have moved or disappeared. Resolve DPI on its replacement.
            if unsafe { MonitorFromWindow(overlay.0, MONITOR_DEFAULTTONEAREST) } != screen {
                overlay.move_to(work.left, work.top)?;
            }
            (scale, origin, surface) = placement(&overlay, session, work)?;
            overlay.move_to(origin.x, origin.y)?;
            unsafe {
                SetWindowLongPtrW(overlay.0, GWLP_USERDATA, 0);
                SetWindowLongPtrW(target.0, GWLP_USERDATA, 0);
            }
        }
        let local = pointer().map(|pos| (pos.x - origin.x, pos.y - origin.y));
        if !session.advance(local, scale) {
            break;
        }
        if let Some(frame) = session.frame() {
            surface.present(overlay.0, origin, frame)?;
            session.submitted()?;
        }
        if session.link() != active {
            active = session.link();
            target.place_link(origin, active)?;
        }
        thread::sleep(Duration::from_millis(16).saturating_sub(start.elapsed()));
    }
    Ok(())
}
