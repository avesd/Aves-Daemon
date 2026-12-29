# Aves Daemon for Linux

Install a system sans-serif font. From the repository root, try an offline
preview and then start live polling.

```sh
cargo run --locked --release -p avesd-linux -- --preview
cargo run --locked --release -p avesd-linux
```

See the [desktop guide](../../README.md) for event files and playback options.
Press Ctrl+C in the terminal to stop the client.

## X11 and XWayland

With `DISPLAY` set, the client opens an unmanaged window near the top right of
the monitor under the pointer. Without RandR monitor information it uses the
X screen. Scaling follows the X resource `Xft.dpi`, defaulting to 96. The X
server must provide a 32-bit ARGB visual, X Render and X Shape 1.1. A
compositing manager provides smooth transparency. Without one, the client
uses a binary mask around the visible pixels.

The overlay leaves keyboard focus in the active app. Hover over the summary
for details. Only the expanded link accepts clicks. Install `xdg-utils` to
open links in the default browser. XWayland can limit pointer tracking when
the underlying window is a native Wayland application.

## Native Wayland

Without `DISPLAY`, the client uses `zwlr_layer_shell_v1`, `wl_compositor` v4
or later and `wl_shm`. The compositor selects the output. The overlay appears
at its top right with an empty input region. All clicks pass through and
playback ends automatically. Hover details and links are unavailable in this
mode. When the compositor changes the preferred buffer scale, the overlay
redraws at that scale without restarting playback. On desktops without layer shell, use XWayland.

To try native playback in a Wayland session that also provides XWayland, run
`env -u DISPLAY cargo run --locked --release -p avesd-linux -- --preview`.
