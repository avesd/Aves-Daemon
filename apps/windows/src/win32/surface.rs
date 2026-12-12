use super::check;
use std::{io, ptr::null_mut};
use windows_sys::Win32::{
    Foundation::{HWND, POINT, SIZE},
    Graphics::Gdi::*,
    UI::WindowsAndMessaging::{
        IsWindowVisible, SW_SHOWNOACTIVATE, ShowWindow, ULW_ALPHA, UpdateLayeredWindow,
    },
};

pub struct Surface {
    dc: HDC,
    bitmap: HBITMAP,
    pixels: *mut u8,
    size: SIZE,
}

impl Surface {
    pub fn new(width: u32, height: u32) -> io::Result<Self> {
        let size = SIZE {
            cx: width as i32,
            cy: height as i32,
        };
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: size.cx,
                biHeight: -size.cy, // top-down, matching the renderer
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB,
                ..Default::default()
            },
            ..Default::default()
        };
        unsafe {
            let dc = CreateCompatibleDC(null_mut());
            if dc.is_null() {
                return Err(io::Error::last_os_error());
            }
            let mut pixels = null_mut();
            let bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &mut pixels, null_mut(), 0);
            let surface = Self {
                dc,
                bitmap,
                pixels: pixels.cast(),
                size,
            };
            if bitmap.is_null() || pixels.is_null() || SelectObject(dc, bitmap).is_null() {
                return Err(io::Error::last_os_error());
            }
            Ok(surface)
        }
    }

    pub fn present(&mut self, hwnd: HWND, origin: POINT, frame: &[u8]) -> io::Result<()> {
        let blend = BLENDFUNCTION {
            BlendOp: AC_SRC_OVER as u8,
            BlendFlags: 0,
            SourceConstantAlpha: 255,
            AlphaFormat: AC_SRC_ALPHA as u8,
        };
        assert_eq!(
            frame.len(),
            self.size.cx as usize * self.size.cy as usize * 4
        );
        unsafe {
            // The selected 32-bit DIB has exactly width * 4 bytes per scanline.
            self.pixels
                .copy_from_nonoverlapping(frame.as_ptr(), frame.len());
            check(UpdateLayeredWindow(
                hwnd,
                null_mut(),
                &origin,
                &self.size,
                self.dc,
                &POINT::default(),
                0,
                &blend,
                ULW_ALPHA,
            ))?;
            if IsWindowVisible(hwnd) == 0 {
                ShowWindow(hwnd, SW_SHOWNOACTIVATE);
            }
        }
        Ok(())
    }
}

impl Drop for Surface {
    fn drop(&mut self) {
        unsafe {
            DeleteDC(self.dc);
            DeleteObject(self.bitmap);
        }
    }
}
