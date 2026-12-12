Aves Daemon for Windows and Linux

Extract the archive. Open a terminal in the extracted folder and try an
offline flight. The preview exits after one event.

Windows x64 (PowerShell)
    .\avesd-windows.exe --preview

Linux x64
    ./avesd-linux --preview

Omit --preview to start live playback from Murmur. The default area is Kyoto.
Use --location LAT LON to choose another area. Only the regional cell is sent
for location. Add --reduce-motion to skip animations. Press Ctrl+C to stop.

Run one live client at a time. Offline previews can run alongside it.

Hover for details on Windows and X11. Native Wayland requires layer shell
and shows the summary only. Linux needs a system font and a graphical session.

For the next release, download and extract the new archive.
https://github.com/avesd/Aves-Daemon/releases/latest
