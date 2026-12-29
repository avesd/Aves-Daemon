# Aves Daemon for Windows

Use Windows 10 version 1703 or later for [per-monitor DPI awareness](https://learn.microsoft.com/en-us/windows/win32/hidpi/dpi-awareness-context).
Install Rust and the Visual Studio C++ build tools.
From the repository root, run an offline preview in PowerShell.

```powershell
cargo run --locked --release -p avesd-windows -- --preview
```

Run `target\release\avesd-windows.exe` without arguments for live events. Keep the
terminal open and press Ctrl+C to stop. See the [desktop guide](../../README.md)
for shared options.

Each event uses the work area and DPI of the monitor under the pointer when
playback starts. Changes to the work area or display scale reposition the overlay
and its link together. If the monitor disconnects, playback continues on an
available monitor. The Win32 overlay stays above other windows without taking
keyboard focus. Hover over the summary to expand it. Only the detail link
receives clicks and opens the default browser.

To check a build, start a preview and type in another app while hovering over
the summary. Confirm typing continues, a click outside the link reaches that
app, and dragging off the link before releasing does not open the browser.
Repeat on a display with a different scale and with `--reduce-motion`.
