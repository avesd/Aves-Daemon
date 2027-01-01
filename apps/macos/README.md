# Aves Daemon for macOS

Use the Node version in the root `.nvmrc` and run `pnpm install --frozen-lockfile` at the repository root before the first build. The macOS build generates its menu bar and settings artwork from the pinned `@avesd/logo/geometry` square and standard variants. The compiled application contains the paths and renders the brand mark offline.

## Build channels

| Channel | Root build target | App under `apps/macos/.build/` | Menu bar | Loopback TCP port |
| --- | --- | --- | --- | --- |
| Release | `make build-macos-release` | `distribution/Aves Daemon.app` | Bird | `28373` (AVESD) |
| Local | `make build-macos` | `Aves Daemon Local.app` | Bird and L | `28375` (AVES + L) |
| Test | `make build-macos-test` | `Aves Daemon Test.app` | Bird and T | `28378` (AVES + T) |

Each macOS user can run one instance of each channel. Opening another copy of the same channel brings its settings forward. Hover over the menu bar item for the channel, version, and build number. Each channel has its own preferences, playback history, cache, local event database, and Keychain token. The ports spell the names on a telephone keypad.

The [channel profiles](Sources/AvesdEnvironment/channels.json) define bundle IDs, capabilities and build defaults. The standalone executable uses Local.

Run `make run-macos` from the repository root (or `make run` here) to rebuild and restart Local. To run an optimized Local build, use `make run-macos CONFIGURATION=release`. Test and Release use release optimization by default. Open their app bundles to run them alongside Local.

## Language

The menu bar, settings, event overlays, and VoiceOver descriptions follow the macOS app language. English, Simplified Chinese, Latin American Spanish, and Japanese are available. To set a language for one build channel, select its app under **System Settings → General → Language & Region → Applications**, then reopen it.

[Settings.xcstrings](Localization/Settings.xcstrings) contains the menu and settings copy. [Overlay.xcstrings](Localization/Overlay.xcstrings) contains event summaries, detail rows, and spoken descriptions. The system reads location permission text from [InfoPlist.xcstrings](Localization/InfoPlist.xcstrings). SwiftPM checks the catalog structure, translated text, plural forms and format arguments before compiling resources and generating typed Swift accessors. Validation errors identify the table and the affected key, language or plural form. The standalone executable and all three app channels use these resources. The overlay translates the compact name for known place and alias pairs. It preserves custom aliases, full source names, flight identifiers and personal notes.

Event dictionaries live in `Localization/Dictionaries/<Event>/`. Each catalog covers one field and contains all four languages. Bridge lifts use [BridgeLiftReason](Localization/Dictionaries/BridgeLift/BridgeLiftReason.xcstrings) for common opening reasons and [RiverDirection](Localization/Dictionaries/BridgeLift/RiverDirection.xcstrings) for upriver and downriver travel. The panel and VoiceOver preserve vessel names and custom reasons as supplied.

## Playback previews

In **Aves Daemon Local**, open **Settings… → Previews** and click a row to play it on the screen containing the pointer. The flat list includes personal notes, both tide directions, each supported railway region and the train summary for an unspecified region. Each illustration has its own row. A **Random** row appears when ordinary playback can choose between multiple illustrations. Each row click picks a fresh seed and uses the selected display duration.

**Replay Last Preview** reuses the sample, the illustration actually shown, its seed and its display duration, including after reopening Local. **Export GIF…** saves that selection from the opening frame through dismissal. The export keeps its original seed and duration if you play another preview or visit another settings page. Playback and export from Settings follow the current Reduce Motion preference. GIFs use a fixed 736 × 192 pixel view of the native overlay on a dark background at 25 frames per second. Flight GIFs display the airline code so exports work offline even on a Mac with an empty logo cache.

To compare builds, the Local executable also exports an uninterrupted animation with an explicit seed. Run `make build-macos` and the following commands at the repository root.

```sh
preview="apps/macos/.build/Aves Daemon Local.app/Contents/MacOS/AvesdOverlay"
"$preview" --export-preview --list
"$preview" --export-preview rising_wind/kite_line 194831 kite.gif 3
```

The optional final argument sets the summary hold to 3, 5 or 8 seconds (default 5). A sample without a variant uses its normal selection for the seed. The command prints the resolved variant, seed and output path. Use the same app language, variant, seed and hold when comparing two builds.

See the [design guide](../../docs/design.md) for the illustrations' shared behavior.

Hover details use the event already on screen. A last train can include the first subsequent departure for the same line, direction, boarding station and destination. Times use the station's time zone.

For local playback, set the optional `data.rail_region` to `JP`, `KR`, `FR`, `DE` or `US-NY`. Events with a missing or unfamiliar region open directly on the readable summary with a static train icon. Reduce Motion shows each supported region's resting icon and the full summary immediately.

Each event appears on the display under the pointer when playback begins. It stays there as the pointer moves and follows changes to that display’s work area. If the display disconnects, the overlay moves to an available screen.

Hovering opens the details below the summary. Once opening starts, move directly to the details. Moving away closes them.

When an event has a destination, its expanded details end with a text link. Click the link or choose its named action in VoiceOver on the event summary. For weather, macOS opens Weather at the event coordinates and falls back to Windy if the system cannot open the link. Hovering preserves keyboard focus. Clicks anywhere outside the link pass through to the app underneath.

A new preview or incoming event gives the visible event a short fade before the next gesture begins. If several arrive during that fade, the newest takes its place. With Reduce Motion enabled, the complete summary appears in place, the details switch directly between closed and open, and replacements appear immediately.

## Live playback

The app connects automatically to Murmur, the hosted event service. The feed includes events from the selected area and around the world. Kyoto is the default. Choose **Use My Location for Nearby Flights** from the menu bar to request a one-time location fix. The app converts it to a regional cell on the Mac and sends only that cell to Murmur. It refreshes the area after wake or when the last fix is 24 hours old. To follow another place without location access, open **Settings → Data sources → Nearby flights area → Choose Place…**, search by city and country, and select the result. Place searches use Apple’s geocoder. Select **Use Kyoto (Default)** to reset the area. If the saved region is invalid, the app starts with Kyoto. The app remembers which events it has shown for three hours across restarts.

## Local server

Open **Settings → Data sources → Local server** and enable the server. Choose **Copy address** to use this channel's loopback URL. On first start, Avesd adds an enabled **Local server** entry to the end of the Murmur sources. Drag a source by its handle or choose **Move up** or **Move down** from its menu. The order controls the client's round-robin selection among sources that have events. Stopping the server skips its entry and preserves its position.

The server and **Allow immediate display (trigger)** both start off. For pull-only use, enable the server and include its source in polling. For trigger-only use, enable immediate display and turn off polling on its source row. The server keeps prepared candidates across app restarts.

**Copy token** copies a random credential stored in the macOS Keychain. Supply it to the calling script as `AVESD_TOKEN`. Write and trigger requests use `Authorization: Bearer <token>`. **Reset token** invalidates the previous credential immediately. Local processes that can reach the port can read candidates without a token.

| Request | Behavior |
| --- | --- |
| `PUT /v1/events/{id}` | Prepare or update a candidate. After percent-decoding, the UTF-8 bytes of the path ID must match the event ID exactly. Returns `201` for a new candidate and `200` for an update. |
| `GET /v1/regions/{cell}/event` | Use the official regional polling contract with any canonical resolution-six H3 cell and up to 64 repeated `played` IDs of at most 256 UTF-8 bytes each. Personal events apply in every region. Returns the most recently added eligible candidate (`200`), or `204` when there are none. Each read leaves the candidate available. |
| `POST /v1/trigger` | Submit an event for immediate playback, including while another event is visible. Returns `200` with `started` when the event is accepted or already waiting to appear. Returns `already_played` for an event shown within the past three hours. An in-flight poll yields to the trigger. |

Polling and triggers share playback history. An event enters history when macOS presents the panel with its initial frame. This is also when the app reports `overlay_shown` if usage statistics are enabled. A second trigger can replace the panel before the headline fades in. The first event still counts as played. If a newer request replaces a waiting event, the same ID can be submitted again immediately. Polling resumes after the last source whose event appeared.

Use any supported event or send a `note` with a required `data.summary` and optional `data.detail` for hover. Each write accepts one JSON body up to 64 KiB with a content length. An optional top-level RFC 3339 `expires_at` sets the deadline. A candidate otherwise expires three hours after its first submission. Updating its content without an expiry preserves its deadline.

To try a particular animation during development, enable immediate display and send its [sample JSON](../../crates/avesd-events/fixtures/) as the body of `POST /v1/trigger`. Use a fresh `id` to replay the same sample within three hours.

```sh
base=http://127.0.0.1:28375  # Aves Daemon Local
event='{"id":"build-42","kind":"note","occurred_at":"2026-11-24T15:42:00Z","data":{"summary":"Build ready","detail":"42 checks passed."}}'

curl --fail-with-body -X PUT "$base/v1/events/build-42" \
  -H "Authorization: Bearer $AVESD_TOKEN" -H 'Content-Type: application/json' --data-binary "$event"
curl "$base/v1/regions/862e6140fffffff/event"

curl --fail-with-body "$base/v1/trigger" \
  -H "Authorization: Bearer $AVESD_TOKEN" -H 'Content-Type: application/json' --data-binary "$event"
```

An invalid token returns `401`. A valid token with immediate display disabled returns `403`. Invalid event data, mismatched IDs and past expiry dates return `422`. A storage or playback failure returns `503`; a failed playback can be retried with the same ID.

## Agent connections

The macOS app includes a local MCP server at `Contents/Helpers/avesd-mcp`. Its only tool, `show_note`, takes a short `summary` and optional hover `detail`. Ask a connected agent to show a note when a build finishes or needs your attention. A successful call means playback was accepted. The screen-edge panel preserves keyboard focus.

1. Open **Settings → Data sources → Agent connections** and choose **Connect Agent…**.
2. Select your client and give the connection a recognizable name. On first setup, the sheet explains when authorization will also enable the local server and immediate display for authorized scripts. You can add connections while access is paused. To resume delivery, turn on agent notes, the local server, and immediate display in Settings.
3. Choose **Allow and Copy Setup**. For Codex or Claude Code, run the copied user-level setup command in Terminal. For Claude Desktop or another client that reads `mcpServers` JSON, merge the copied server entry into its MCP configuration. Each connection has a stable registration name shown in Settings, so several grants can coexist in one client. Reconnect the client and ask it to use `show_note`.

If copying fails after authorization, choose **Copy Setup** on the saved connection. This reuses the same registration and key. If the app cannot save the connection, the setup sheet stays open with your choices.

The helper requires MCP revision `2026-07-28`. Each request must supply the protocol version and client capabilities in `_meta`. Use `server/discover` to check capabilities. Update the MCP client before reconnecting.

Agent access starts off in every build channel. Turning it off blocks the next call from all agents and keeps their connections for later. **Revoke** invalidates only the selected connection, including calls from an already running helper. The local server and immediate display switches also apply. To stop launching the helper, disable or remove Avesd in the MCP client. It exits when the client closes its standard input.

Each connection has a separate key in an owner-only file under the channel's Application Support directory. The copied configuration contains the helper and credential file paths. The helper encrypts each note for the connected app and verifies its receipt. The app checks the grant, the message authentication and a one-minute delivery deadline before submitting a personal note for immediate display. Script tokens, queued events, and the regional feed use the existing local server contract.

If the helper loses the receipt, it retries the same encrypted delivery once within its deadline. The app uses the delivery ID to recognize a note it already accepted. If the helper still cannot confirm the outcome, the tool reports that the note may already have appeared. A separate tool call creates a new delivery, so agents should avoid resending automatically after an unknown outcome.

## Typography

The Settings wordmark uses the system's Futura Medium. The flyover uses the macOS serif face for airline names and the system UI face for details, including their localized Chinese glyphs. Flight codes use IBM Plex Mono Medium, the only bundled font. The app registers it for its own process. The font and its OFL notice come from the [pinned Google Fonts distribution](https://github.com/google/fonts/tree/06bfe0d62a98375cb09c942fa18e68bd32cff057/ofl/ibmplexmono).

## Settings

Choose **Settings…** from the menu bar, or reopen the running app from Finder. The same settings window comes to the front. Closing it leaves the menu bar app running. Choose **Quit Aves Daemon** to exit.

Use the persistent sidebar to switch settings pages. Changes take effect while the app is running.

- **Display** sets the summary duration to 3, 5, or 8 seconds after the gesture, including dismissal.
- **Previews** gives Local builds a [one-click gallery](#playback-previews).
- **Data sources** lists each source and its latest request result. Add a regional API base URL to use the selected area, or enter a complete fixed event URL. Edit a source to rename or remove it. Turn off every source to pause polling playback. On upgrade, an existing custom feed becomes the sole enabled fixed source. Its default name follows the app language until you rename it. New installations start with the regional Murmur service.
- **Rhythm** controls the base interval and optional increase after playback. Defaults are 5 minutes initially, 5 minutes per increase, and a 15-minute maximum. A round without playback restores the base interval. Fixed mode always uses the base interval. Confirm a whole number between 1 and 1440 minutes with Return or by leaving the field. An unfinished edit keeps the current wait. Changes to the schedule or source list restart the wait.
- **Maintenance** contains the airline logo cache. Release builds also offer anonymous usage statistics and, when configured, software updates.

**Share anonymous usage statistics** is off by default. Turning it on starts PostHog US for the Release app. It records `app_started` on subsequent launches, `overlay_shown` when a panel appears, and `overlay_expanded` the first time its details open during that playback. The overlay events include the kind of content and its source (`poll` or `local_trigger`).

Events use a random installation ID and include the app version and build. Location, source URLs, event IDs, and displayed text stay out of analytics. Turning the switch off stops new events immediately. Previously queued events may finish sending. Local and Test builds keep statistics disabled.

To disable statistics for a single launch, quit the Release app and run `open --env DO_NOT_TRACK=1 -b ai.avesd.daemon`. When the app starts with `DO_NOT_TRACK=1`, it skips PostHog initialization and shows a disabled switch in **Settings → Maintenance**. Launching it again without the override restores your saved preference.

Each round checks eligible sources concurrently. Other sources can start while a due regional check waits for a new device location. At most one event plays. When several sources offer events, selection starts after the last source that played. Regional results and retry deadlines follow the selected cell. A different cell starts with a waiting status. Returning before a retry deadline restores it. Fixed and local sources keep their own results. An invalid event fails validation before selection. A valid event can be received without winning a turn. A selected event that cannot be displayed reports that failure, and only a visible overlay counts as played. Playback IDs are remembered for three hours across launches. Network sources receive only IDs they have supplied. Changing a feed address or mode starts a new supplier history. Renaming or reordering a source preserves its history. The built-in local queue uses the full playback history and skips candidates whose deadline has passed before they appear.

The interval preview on **Rhythm** shows the base wait and the next two waits after consecutive plays. The sidebar pairs the bird with the Aves Daemon wordmark. The bird traces in when the window opens. Hovering the brand or focusing it with the keyboard slides the D and fades it into a lowercase d. The bird nods and morphs to the standard mark. Activating the brand opens the About sheet with the product website, release version, and build number. Reduce Motion switches directly between the two brand states. Settings persist across launches. The **Airline logos** section controls preloading, shows the number and size of cached marks, and can clear those marks. Downloading an individual flight's logo on demand still works with preloading off.

## Software updates

Local and Test exclude the updater and its menu and settings controls.
In a Release build configured with an update feed and public key, Sparkle asks for permission to check for updates on
the second launch. With permission, the app checks approximately daily. A dot
on the menu bar bird and the **Update Available** menu item announce the new
version. Choose the item to read the release notes and install and relaunch
or defer the update. **Check for Updates…** also works with automatic checks off.

**Settings → Maintenance → Software updates** controls automatic checks and optional automatic
download and installation. With automatic installation enabled, Sparkle can
install a downloaded update when the app quits. A long-running app may still
offer to install and relaunch.

## Airline marks

With preloading enabled, the first flyover with an airline mark warms the cache for United, Delta, and Lufthansa. The client requests monochrome SVGs from the [Soaring Symbols 0.4 release line](https://github.com/soaring-symbols/soaring-symbols#cdn). Its [brand asset notice](https://github.com/soaring-symbols/soaring-symbols/blob/main/DISCLAIMER.md) describes rights in the individual marks.

SVGs live under the user caches directory in `<bundle-id>/airline-logos/`. The standalone Swift executable uses the Local channel. Cached images older than 30 days are refreshed in the background. The cache evicts the oldest SVGs above 4 MiB. When a logo is unavailable at reveal time, the airline code stays in place for the entire pass.

On macOS, run `make validate` from the repository root to check the drawing ABI, multi-source polling, and authenticated loopback playback, including duplicate suppression across restarts.
