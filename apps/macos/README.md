# Aves Daemon for macOS

Use the Node version in the root `.nvmrc` and run `pnpm install --frozen-lockfile` at the repository root before the first build. The macOS build generates its menu bar and settings artwork from the pinned `@avesd/logo/geometry` square and standard variants. The compiled application contains the paths and renders the brand mark offline.

## Build channels

| Channel | Root build target | App under `apps/macos/.build/` | Menu bar | Loopback TCP port |
| --- | --- | --- | --- | --- |
| Release | `make build-macos-release` | `distribution/Aves Daemon.app` | Bird | `28373` (AVESD) |
| Local | `make build-macos` | `Aves Daemon Local.app` | Bird and L | `28375` (AVES + L) |
| Test | `make build-macos-test` | `Aves Daemon Test.app` | Bird and T | `28378` (AVES + T) |

Each macOS user can run one instance of each channel. Opening another copy of the same channel brings its settings forward. Hover over the menu bar item for the channel, version, and build number. Each channel has its own preferences, playback history, cache, local event database, and Keychain token. The ports spell the names on a telephone keypad.

The [channel profiles](Sources/AvesdEnvironment/channels.json) define the bundle identities, ports, badges, build defaults, and availability of software updates and usage statistics. Make, SwiftPM, and the bundle configuration script use the selected profile when building the app. The [AvesdEnvironment module](Sources/AvesdEnvironment/AppEnvironment.swift) embeds the same profiles and selects one at startup by bundle ID. The standalone executable selects Local. The app passes that environment's URLs, preferences, and capabilities to the features that use them.

Run `make run-macos` from the repository root (or `make run` here) to rebuild and restart Local. To run an optimized Local build, use `make run-macos CONFIGURATION=release`. Test and Release use release optimization by default. Open their app bundles to run them alongside Local.

## Language

The menu bar, settings, event overlays, and VoiceOver descriptions follow the macOS app language. English, Simplified Chinese, and Latin American Spanish are available. To set a language for one build channel, select its app under **System Settings → General → Language & Region → Applications**, then reopen it.

[Settings.xcstrings](Localization/Settings.xcstrings) contains the menu and settings copy. [Overlay.xcstrings](Localization/Overlay.xcstrings) contains event summaries, detail rows, and spoken descriptions. The system reads location permission text from [InfoPlist.xcstrings](Localization/InfoPlist.xcstrings). SwiftPM checks the translations and their format arguments, compiles the resources, and generates typed Swift accessors for each UI catalog. The standalone executable and all three app channels use these resources. Event sources supply place names, flight identifiers, and personal notes verbatim.

Event dictionaries live in `Localization/Dictionaries/<Event>/`. Each catalog covers one field and contains all three languages. Bridge lifts use [BridgeLiftReason](Localization/Dictionaries/BridgeLift/BridgeLiftReason.xcstrings) for common opening reasons and [RiverDirection](Localization/Dictionaries/BridgeLift/RiverDirection.xcstrings) for upriver and downriver travel. The panel and VoiceOver preserve vessel names and custom reasons as supplied.

## Playback previews

In **Aves Daemon Local**, open **Settings… → Previews** and click a row to play it on the screen containing the pointer. The flat list includes personal notes, both tide directions, each supported railway region and the train summary for an unspecified region. Each illustration has its own row. A **Random** row appears when ordinary playback can choose between multiple illustrations. Each row click picks a fresh seed and uses the selected display duration.

**Replay Last Preview** reuses the sample, the illustration actually shown, its seed and its display duration, including after reopening Local. **Export GIF…** saves that selection from the opening frame through dismissal. Playback and export from Settings follow the current Reduce Motion preference. GIFs use the native overlay on a dark background at 25 frames per second. Flight GIFs display the airline code so exports work offline even on a Mac with an empty logo cache.

To compare builds, the Local executable also exports an uninterrupted animation with an explicit seed. Run `make build-macos` and the following commands at the repository root.

```sh
preview="apps/macos/.build/Aves Daemon Local.app/Contents/MacOS/AvesdOverlay"
"$preview" --export-preview --list
"$preview" --export-preview rising_wind/kite_line 194831 kite.gif 3
```

The optional final argument sets the summary hold to 3, 5 or 8 seconds (default 5). A sample without a variant uses its normal selection for the seed. The command prints the resolved variant, seed and output path. Use the same app language, variant, seed and hold when comparing two builds.

Rain events choose between drops rippling beneath the icon, beads merging and running along a window sill, and a drop bouncing from an umbrella across the summary. An explicit current intensity of `none` opens on the static precipitation summary. Events share the same screen position, summary width, hover behavior, and display duration.

Events use the [shared event and playback contracts](../../README.md#event-data-and-playback). The [session adapter](Sources/AvesdOverlay/Overlay/OverlaySession.swift) measures the native hover area and reads one frame per tick. The [Canvas renderer](Sources/AvesdOverlay/Overlay/ArtworkCanvas.swift) paints the two artwork layers while SwiftUI manages text, accessibility, and window layout.

The summary row provides a 20-point icon slot and a separate information slot. Each gesture shares its origin with the icon and can extend into the surrounding panel. Observation summaries give the event and time priority when a long place name needs truncation. The details show the full place name. The resting icon stays in the row when the details open.

Hover details use the event already on screen. A flight can show pressure altitude in feet and ground speed in knots. Tower Bridge can identify the vessel and its direction. Sunrise can show the length of daylight. Tides can show the next predicted high or low, its time and the predicted range. A last train can show the next first train to the same destination from this station on the same line and direction. The panel gives its scheduled date and time in the station’s time zone and the elapsed time between the two departures. Missing details are omitted. Local previews include an overnight gap in Tokyo and a two-week gap in Germany.

| Event | Sample | Gesture |
| --- | --- | --- |
| Snow begins | Kyoto at 09:00 | A turning snow crystal catches on a twig as smaller flakes settle along it. |
| Clearing after rain | London at 14:00 | A wet umbrella folds, a sparrow hops out from an eave, or a rainbow appears as the shower recedes. |
| Wind picking up | Singapore at 16:00 | A gust fills a windsock and bends the reeds, swings a glass chime by its paper strip, spins a folded pinwheel, pulls a kite line taut, or sweeps sand over a shorebird’s tracks. One print survives behind a stone. |
| Sunrise | Lisbon at 07:26 | First light catches a lighthouse lantern and casts a long shadow from the tower. |
| Bridge lift | Tower Bridge at 15:40 | Two rigid truss leaves rotate around their bearings. The near stone tower and its complete suspension approach remain in the icon slot. |
| Turning tide | Saint-Malo at 16:08 | A moored boat pulls on its line, water crosses harbor steps, foam washes over a scallop, or a rock pool connects to the sea. Each follows the reported tide direction. |
| Last train | Ueno Station at 23:54 | The Japanese departure tiles flip to blank and the icon turns from 発 to 終. |

Snow bends a small twig at contact, and the last reed releases its seed as it rebounds.

Last trains use the railway region in the event. The five current gestures share the same panel and show the full destination in the summary or details. A Japanese split-flap board uses a complete short local name when it fits. A Korean 막차 sign clears its dot-matrix departure time. A French station clock ticks to the departure minute as its line rolls off the Départs board. A German carriage diagram pulls away from the platform sections. A New York commuter ticket receives a punch and slips away. Times on the artwork come from the event's station time zone.

For local playback, set the optional `data.rail_region` to `JP`, `KR`, `FR`, `DE` or `US-NY`. Events with a missing or unfamiliar region open directly on the readable summary with a static train icon. Reduce Motion shows each supported region's resting icon and the full summary immediately.

The plane enters from outside the panel and its last contrail clears the right edge. The lighthouse, bridge tower, and other illustrated icons gradually appear in place. Once the gesture settles, the summary stays for the selected duration (five seconds by default), fading in place over the last half second.

Rest the pointer on the summary for 150 ms, even during the opening gesture, to reveal the remaining text and open the details. A fine line traces the frame clockwise as the background fills in behind the stationary summary over 460 ms. Moving away closes the details and leaves the revealed text readable. Hovering during dismissal restores the summary smoothly from its current brightness.

When an event has a destination, its expanded details end with a text link. Click the link or choose its named action in VoiceOver on the event summary. For weather, macOS opens Weather at the event coordinates and falls back to Windy if the system cannot open the link. Hovering preserves keyboard focus. Clicks anywhere outside the link pass through to the app underneath.

A new preview or incoming event gives the visible event a short fade before the next gesture begins. If several arrive during that fade, the newest takes its place. With Reduce Motion enabled, the complete summary appears in place, the details switch directly between closed and open, and replacements appear immediately.

The click-through AppKit panel hosts a SwiftUI view. The summary stays anchored as the frame reveals the details below it. SwiftUI lays out the text and draws the plane and contrails in a Canvas.

## Live playback

The open-source app connects automatically to Murmur, a free, closed-source event service. The feed includes events from the selected area and around the world. Kyoto is the default. Choose **Use My Location for Nearby Flights** from the menu bar to request a one-time location fix. The app converts it to a regional cell on the Mac and sends only that cell to Murmur. It refreshes the area after wake or when the last fix is 24 hours old. To follow another place without location access, open **Settings → Data sources → Nearby flights area → Choose Place…**, search by city and country, and select the result. Place searches use Apple’s geocoder. Select **Use Kyoto (Default)** to reset the area. The app remembers which events it has shown for three hours across restarts.

## Local server

Open **Settings → Data sources → Local server** and enable the server. Choose **Copy address** to use this channel's loopback URL. On first start, Avesd adds an enabled **Local server** entry to the end of the Murmur sources. Drag a source by its handle or choose **Move up** or **Move down** from its menu. The order controls the client's round-robin selection among sources that have events. Stopping the server skips its entry and preserves its position.

The server and **Allow immediate display (trigger)** both start off. For pull-only use, enable the server and include its source in polling. For trigger-only use, enable immediate display and turn off polling on its source row. The server keeps prepared candidates across app restarts.

**Copy token** copies a random credential stored in the macOS Keychain. Supply it to the calling script as `AVESD_TOKEN`. Write and trigger requests use `Authorization: Bearer <token>`. **Reset token** invalidates the previous credential immediately. Local processes that can reach the port can read candidates without a token.

| Request | Behavior |
| --- | --- |
| `PUT /v1/events/{id}` | Prepare or update a candidate. The percent-encoded path ID must match the event ID. Returns `201` for a new candidate and `200` for an update. |
| `GET /v1/regions/{cell}/event` | Use the official regional polling contract with any canonical resolution-six H3 cell and up to 64 repeated `played` IDs of at most 256 UTF-8 bytes each. Personal events apply in every region. Returns the most recently added eligible candidate (`200`), or `204` when there are none. Each read leaves the candidate available. |
| `POST /v1/trigger` | Submit an event for immediate playback, including while another event is visible. Returns `200` with `started` when the event is accepted or already waiting to appear. Returns `already_played` for an event shown within the past three hours. An in-flight poll yields to the trigger. |

Polling and triggers share playback history. An event enters that history when its panel appears. If a newer request replaces a waiting event, the same ID can be submitted again immediately. Polling resumes after the last source whose event appeared.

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

## Typography

The Settings wordmark uses the system's Futura Medium. The flyover uses the macOS serif face for airline names and the system UI face for details, including their localized Chinese glyphs. Flight codes use IBM Plex Mono Medium, the only bundled font. The app registers it for its own process. The font and its OFL notice come from the [pinned Google Fonts distribution](https://github.com/google/fonts/tree/06bfe0d62a98375cb09c942fa18e68bd32cff057/ofl/ibmplexmono).

## Settings

Choose **Settings…** from the menu bar, or reopen the running app from Finder. The same settings window comes to the front. Closing it leaves the menu bar app running. Choose **Quit Aves Daemon** to exit.

Use the persistent sidebar to switch settings pages. Changes take effect while the app is running.

- **Display** lets you choose 3, 5, or 8 seconds.
- **Previews** gives Local builds a [one-click gallery](#playback-previews).
- **Data sources** lists each source and its latest request result. Add a regional API base URL to use the selected area, or enter a complete fixed event URL. Edit a source to rename or remove it. Turn off every source to pause polling playback. On upgrade, an existing custom feed becomes the sole enabled fixed source. Its default name follows the app language until you rename it. New installations start with the regional Murmur service.
- **Rhythm** controls the base interval and optional increase after playback. Defaults are 5 minutes initially, 5 minutes per increase, and a 15-minute maximum. A round without playback restores the base interval. Fixed mode always uses the base interval. Changes to the schedule or source list restart the wait.
- **Maintenance** contains the airline logo cache. Release builds also offer anonymous usage statistics and, when configured, software updates.

**Share anonymous usage statistics** is off by default. Turning it on starts PostHog US for the Release app. It records `app_started` on subsequent launches, `overlay_shown` when a panel appears, and `overlay_expanded` the first time its details open during that playback. The overlay events include the kind of content and its source (`poll` or `local_trigger`).

Events use a random installation ID and include the app version and build. Location, source URLs, event IDs, and displayed text stay out of analytics. Turning the switch off stops new events immediately. Previously queued events may finish sending. Local and Test builds keep statistics disabled.

To disable statistics for a single launch, quit the Release app and run `open --env DO_NOT_TRACK=1 -b ai.avesd.daemon`. When the app starts with `DO_NOT_TRACK=1`, it skips PostHog initialization and shows a disabled switch in **Settings → Maintenance**. Launching it again without the override restores your saved preference.

Each round checks eligible sources concurrently. Other sources can start while a due regional check waits for a new device location. At most one event plays. When several sources offer events, selection starts after the last source that played. A source's retry delay applies only to that source. Playback IDs are remembered for three hours across launches. Network sources receive only IDs they have supplied. The built-in local queue uses the full playback history and skips candidates whose deadline has passed before they appear.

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

Run `make validate` from the repository root to check the drawing ABI, multi-source polling, and authenticated loopback playback, including duplicate suppression across restarts.
