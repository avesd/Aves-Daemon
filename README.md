# Aves Daemon

A quiet, playful desktop tool. The macOS prototype shows aircraft flyovers, changes in the weather, sunrises, bridge lifts, turning tides, and last trains at the screen edge and keeps keyboard focus in the active app.

On macOS, scripts can also prepare events or display a personal note through the optional [local Murmur server](apps/macos/README.md#local-server).
Local MCP clients can [connect to Aves Daemon](apps/macos/README.md#agent-connections) to display a note with the user's permission.

Read the [design principles](docs/design.md) when designing or reviewing a screen-edge event.

## Source layout

[macOS](apps/macos/README.md), [Windows](apps/windows/README.md) and [Linux](apps/linux/README.md) own their native windows and input. The [Rust core](crates/avesd-core/) owns playback and drawing, [avesd-events](crates/avesd-events/) defines the event model, and the [C ABI](crates/avesd-ffi/include/avesd.h) connects Swift to the core.

On macOS, the [app delegate](apps/macos/Sources/AvesdOverlay/OverlayApp.swift) connects the menu, settings and event sources. The [overlay presenter](apps/macos/Sources/AvesdOverlay/Overlay/OverlayPresenter.swift) places the panel, advances its frames and loads airline marks.

[EventPolling](apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift) reads enabled sources concurrently and chooses which event to present. [MurmurHTTPClient](apps/macos/Sources/AvesdOverlay/Polling/MurmurHTTPClient.swift) handles regional and fixed HTTP feeds. The built-in queue reads [LocalEventStore](apps/macos/Sources/AvesdOverlay/LocalServer/LocalEventStore.swift) directly. Both polling and immediate triggers record an event in [PlaybackHistory](apps/macos/Sources/AvesdOverlay/Polling/PlaybackHistory.swift) when the [overlay session](apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift) confirms it appeared.

## Event data and playback

Each event's [effects](crates/avesd-core/src/overlay/effects/) register their illustrations beside the drawing code. Live playback chooses an eligible illustration once using the [seeded random engine](crates/avesd-core/src/random.rs). Each new illustration in a registered sample appears in the Local macOS [Previews page](apps/macos/README.md#playback-previews) after its label is translated.

The [overlay core](crates/avesd-core/src/overlay/) derives language-independent presentation data and a seeded playback instance from one event. The native client formats event text in the user's language. Each [effect](crates/avesd-core/src/overlay/effects/) emits ordered vector commands for the icon and the surrounding scenery. The playback clock controls field visibility, hover expansion, dismissal, and Reduce Motion.

Use the weather [`DockingScene`](crates/avesd-core/src/overlay/effects/weather.rs) when the same object moves into the icon slot and holds its final pose as the summary appears. A [`TextLineScene`](crates/avesd-core/src/overlay/effects/illustration.rs) uses the measured positions of localized text for gestures such as a bead rolling along a window sill. Both use the shared [drawing primitives](crates/avesd-core/src/overlay/frame.rs).

The native renderer reads each frame through the [C header](crates/avesd-ffi/include/avesd.h).

The [event model](crates/avesd-events/src/detail_reference.rs) accepts an optional top-level `detail_ref` with event coordinates, a NOAA station ID, Tower Bridge or a Seaway region. The [overlay core](crates/avesd-core/src/overlay/detail_target.rs) selects at most one destination from the reference and event facts. The macOS client shows a localized text link at the end of the expanded details and opens its destination on request. Preparing the link is local.

### Public event samples

Aves Daemon Service owns the public JSON examples in `packages-shared/event-contract/fixtures/`.
The desktop keeps a [bundled copy](crates/avesd-events/fixtures/public/) for offline builds, tests and previews.
The other [preview samples](crates/avesd-events/fixtures/) cover desktop-specific cases, including notes and regional train illustrations.

To check the bundled filenames and bytes against a service checkout, run this from the desktop repository root.
The test also sends each public event through the desktop FFI used by macOS. Ordinary desktop validation checks the bundled samples offline.

```sh
export MURMUR_EVENT_FIXTURES=/absolute/path/to/Aves-Daemon-Service/packages-shared/event-contract/fixtures
cargo test --locked -p avesd-ffi public_event_samples
```

After changing examples in the service repository, copy its JSON files into `crates/avesd-events/fixtures/public/`,
remove any retired files from that directory, then rerun the command.
When adding or retiring a gallery sample, update the [ordered preview list](crates/avesd-ffi/src/overlay/local_previews.rs).

## Development

Use the Node version in `.nvmrc` and the pnpm version in `package.json`. Run
`pnpm install --frozen-lockfile` at the repository root. Run `make validate`.

Run `make run-macos` to build and restart Aves Daemon Local. Use `make build-macos-test`
for a separate, optimized test app. All three [macOS build channels](apps/macos/README.md#build-channels)
can run side by side. Run `make` to list the available targets.

### Windows and Linux clients

The [Windows](apps/windows/README.md) and [Linux](apps/linux/README.md) clients
run from a terminal. [GitHub Releases](https://github.com/avesd/Aves-Daemon/releases)
lists the available downloads. Extract the x64 archive for your OS and
follow the included `README.txt` to try a flight offline or start live playback.

To build from source, use the command for your OS from the repository root.
Each command plays a bundled flight once and exits.

```sh
cargo run --locked --release -p avesd-windows -- --preview
cargo run --locked --release -p avesd-linux -- --preview
```

The [shared desktop code](apps/desktop/src/lib.rs) uses the Rust event model
and playback clock directly. It draws event summaries in English, Simplified Chinese, Latin American Spanish,
or Japanese, according to the system locale. Other locales use English.
The host needs system fonts with the selected language's glyphs. Source names,
flight identifiers and personal notes retain their original text. Win32 and X11 support hover details and
clickable links. Native Wayland uses a display-only overlay on compositors
with layer shell. These clients do not include the macOS settings window,
local server, MCP helper or updater.

Pass these options to the executable or after `--` with Cargo.

- Omit preview options to poll Murmur immediately, then every 5–15 minutes
  unless the server requests a longer wait. Press Ctrl+C to stop.
- Use `--location 35.0116 135.7681` to select a latitude and longitude.
  Kyoto is the default. Only the resolution-six H3 cell is used in the URL.
- Use `--event crates/avesd-events/fixtures/public/rising_wind.json` to play
  one event file offline. Like `--preview`, this leaves live history unchanged.
- Add `--reduce-motion` to start with the complete summary.

Only one live client can use a state directory at a time. Offline previews
can run alongside it. Live playback records an event when the first visible
frame is submitted. A temporary Wayland timeout leaves polling active.

Live playback remembers recent event IDs for three hours. A poll sends up to
64 of them to Murmur to avoid repeats. The file is `%LOCALAPPDATA%\avesd\played.json`
on Windows and `$XDG_STATE_HOME/avesd/played.json` on Linux, with
`~/.local/state` as the default state directory. The first poll starts with an
empty history if the file is missing. An unreadable or malformed file stops
polling and stays intact. Restore a valid copy or move the file aside to
start fresh. Events with blank IDs are rejected before playback.

## Maintenance

Run `make update-preview` to review candidate toolchain, dependency and Actions updates. On macOS, `make update-all` applies them, validates the workspace and builds the Release app. It requires the pinned Node and pnpm versions, installed dependencies, rustup, and Xcode with Swift 6.2 or newer. See the [maintenance targets](make/maintenance.mk) for individual steps. Set `GH_TOKEN` if upstream metadata requests hit the anonymous GitHub rate limit.

Rustup selects the pinned compiler. The workspace's `rust-version` declares its minimum supported compiler. Local builds use the Xcode selected by `DEVELOPER_DIR` or `xcode-select`. Release builds on CI use `.xcode-version`.

## Credits

Rain summaries use [MET Norway](https://www.met.no/en) forecasts under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Aircraft data comes from [adsb.lol](https://www.adsb.lol/) under [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

## macOS client releases

The client owns [apps/macos/version.json](apps/macos/version.json). After validating
a change to client behavior, [record or update its pending changeset](.agents/skills/stage-changeset/SKILL.md) before handoff.
From the root, use `make changeset TARGET=apps/macos BUMP=minor SUMMARY="Describe the client change."`
or choose the client in the interactive `make changeset` prompt.
Preview with `make version-dry-run TARGET=apps/macos` and apply with
`make version-packages TARGET=apps/macos`. The client keeps its quarterly
changelog and ledger under `apps/macos/.changeset/history/`. Each applied release increments the manifest's integer `build` once.
Each channel embeds `version` as `CFBundleShortVersionString` and `build`
as `CFBundleVersion`. Rebuilding the same manifest reuses both values.
Prepare a new changeset release for each distinct distributed update.

If version application is interrupted, rerun `make version-packages` in the same
worktree. The command finishes only the recorded release. Run it again to apply
any new changesets. A dry run requires the interrupted release to finish first.
Keep the local recovery state under `.changeset/.release-apply/` until it finishes.

Run `make build-macos-release` to build the Swift executable and Rust library
in release mode for the current Mac's architecture. The local release bundle
is `apps/macos/.build/distribution/Aves Daemon.app`. Developer ID signing
and notarization are separate distribution steps.

To enable Sparkle in this bundle, set both `UPDATE_FEED_URL` (the stable HTTPS
appcast URL) and `UPDATE_PUBLIC_KEY` (the base64 Ed25519 public key from
Sparkle's `generate_keys`) when running `make build-macos-release`.
Omit both to build the Release app with updating disabled. Local and Test builds exclude Sparkle.
Keep the signing private
key with the publisher and supply the same public configuration on subsequent
releases. Apply the configured signing mode, archive the app preserving framework
symlinks, then use Sparkle's `generate_appcast` with the matching private key.
Upload the archive before the feed. See the [client update experience](apps/macos/README.md#software-updates).

The [desktop release workflow](docs/macos-release.md) publishes the Apple
Silicon app and Sparkle feed alongside the Windows and Linux x64 archives
when the client version and build increase on `main`.
