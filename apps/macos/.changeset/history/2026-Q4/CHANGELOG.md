# Changelog

## 1.0.0

- Use Aves Daemon in Japanese on macOS, including settings, event overlays, VoiceOver descriptions and location permission prompts.
  Change intent: `change-472c0e38-d392-42b4-8a4a-d2cc37bfd960` (minor).

- Reject invalid local expiry times and reset supplier history when a feed address changes its encoded path.
  Change intent: `change-5840be42-7667-448f-934a-ff0d527cfce2` (patch).

- Show regional source results and retry deadlines for the selected area. Distinguish invalid events, received events, display failures and actual playback.
  Change intent: `change-8a63dde0-4d47-486d-95a0-3287b1796b9d` (patch).

- Resume polling after the local source when an immediate event appears, even if polling is off for that source.
  Change intent: `change-9c1e39fc-ebc2-4fa9-882d-6045c58aee8b` (patch).

- If copying agent setup fails, retry Copy Setup on the saved connection without granting access again.
  Change intent: `change-bba1a6fd-3a23-468b-bd08-bd072190a5a1` (patch).

- Keep the overlay and its link aligned when displays change. Move directly into details as they open. Local preview GIFs now include the whole boat and lighthouse shadow.
  Change intent: `change-d3fdbcb4-c3b5-4981-9f23-ee3381d9525f` (patch).

- Connect with MCP 2026-07-28 and server/discover. Add custom event sources again if they were saved only as a single URL. Events tracked only in older playback history may play again.
  Change intent: `change-f8957fda-ae8a-47a8-b1b4-2ea2d4986bf1` (major).

## 0.5.0

- Show and announce the bridge identifier when the location alone does not identify the bridge.
  Change intent: `change-e38c1e0e-75e1-4b4f-a677-09703d8f9665` (minor).

## 0.4.1

- Share settings row layout and switch presentation across macOS preferences.
  Change intent: `change-8378e269-908b-4a0f-b366-557ebcff2628` (patch).

## 0.4.0

- Try the new Windows x64 and Linux x64 desktop previews. Extract the archive and run the client from a terminal with --preview for an offline flight. Omit --preview for live playback. One live client can run per user state directory.
  Change intent: `change-35b4dfd1-ad84-4b7e-8a46-c75ca803275c` (minor).

- Keep playback history private to each feed, preserve retry delays across source edits and rotate fairly after local triggers.
  Change intent: `change-8bc46304-5656-444a-adfa-06183c1b2ee9` (patch).

## 0.3.2

- Pausing polling now cancels an event still waiting to appear. It can play after you resume or request it explicitly.
  Change intent: `change-5d665bcd-d8e9-4f62-819a-64ac8eb1f11f` (patch).

- Require local event updates to use the same UTF-8 identifier in the URL and the event body. Play notes with byte-distinct Unicode IDs independently, including after restarting.
  Change intent: `change-6710db87-d1f5-4570-a44b-fa3df87e1026` (patch).

- Recheck the device location at the usual polling interval after a temporary failure or a change of area. Each feed continues to honor its own retry delay.
  Change intent: `change-ca6ddc14-c9c0-4479-bd76-3ff38ea4e338` (patch).

- Update PostHog to 4.2.7 for the Release app's optional anonymous usage statistics.
  Change intent: `change-cde63acf-e1ef-4ba5-885e-12a7cdff9ef1` (patch).

## 0.3.1

- Refactor localized event details, train artwork and local playback requests while preserving immediate trigger receipts and playback history.
  Change intent: `change-40d1c007-77a1-4ed2-a1ac-7744f016bc37` (patch).

## 0.3.0

- Reorganize source polling and playback history on macOS while preserving source rotation and suppressing repeat events across launches. Polled events, immediate local triggers and Local previews now share the presenter that places and animates the screen-edge panel.
  Change intent: `change-3ce6dc7d-b3d4-4f2c-9e51-ac637dbfce1e` (patch).

- Connect local MCP clients in Settings to show personal notes. Each connection has its own registration name. You can add a connection while agent notes are paused and revoke it at any time. If a receipt is lost, the helper retries the same note once and reports whether delivery could be confirmed.

  Existing client entries continue to work. When replacing an entry, use the registration name shown in Settings.
  Change intent: `change-e53e417d-b565-47c3-866b-d28962e1e4df` (minor).

## 0.2.0

- Use the macOS app language for menus, settings, event overlays and VoiceOver descriptions. The app supports English, Simplified Chinese and Latin American Spanish.
  Change intent: `change-17da0efc-9c5b-4c89-a009-4b0d6aa27d14` (minor).

- Regional polls wait for a fresh device location when one is due while other sources continue. Local playback skips expired events, including immediate triggers that expire while the previous event fades. An event enters playback history only when it appears, so a request replaced before display can be retried.
  Change intent: `change-1acccca4-9fb5-4d9b-a631-e5986e413376` (patch).

- The Release app offers anonymous usage statistics for launches and overlay playback. Sharing is off by default. Set `DO_NOT_TRACK=1` to disable it for a launch.
  Change intent: `change-256315e0-d26b-4e60-a434-acc2110ae6fe` (minor).

- Play new illustrations for snowfall, clearing skies, rising wind and turning tides. Last trains use artwork specific to the rail network when the event supplies a supported region.
  Change intent: `change-51c3c964-ed10-47db-8004-95be1427a3fc` (minor).

- Use less memory while waiting for the first event after launch. Create the detail link window when a link first appears. Polling saves playback history only when it changes.
  Change intent: `change-8521581d-6034-4211-95b2-6fbec753f185` (patch).

- Run Release, Local and Test side by side with separate settings, playback histories and local-server tokens. Update scripts using port 47831 to the address in Settings → Data sources → Local server for the intended channel. Use 28373 for Release, 28375 for Local or 28378 for Test.
  Change intent: `change-88539cfe-d090-488b-8764-232c21d2ed1e` (minor).

- Update PostHog to 4.1.3 for the Release app’s optional anonymous usage statistics.
  Change intent: `change-9814b0da-dcee-43ff-8742-6bb51a5df5e8` (patch).

- The Apple Silicon release download uses the stable filename `Aves-Daemon-macos.zip`. Update download scripts that construct the old versioned filename.
  Change intent: `change-988e9a21-a8a3-4a34-9be6-f06373b595a7` (patch).

- Expand an event to see details such as aircraft speed, daylight duration or the next predicted tide. Open the available weather, map or source link with a click or the event's VoiceOver action.
  Change intent: `change-a87150e5-012c-43a3-abbc-5184b8313aa6` (minor).

- The sample formerly under Display now lives in the Previews gallery in Aves Daemon Local. Choose an illustration, replay the same animation after reopening the app, or export it as a GIF.
  Change intent: `change-b755e377-0c9d-44e7-987d-a1da27174eae` (minor).

- Show the available rain intensity when only one reading arrives. The sunrise detail and VoiceOver now describe a change of less than a minute as within a minute of yesterday's sunrise.
  Change intent: `change-e33ce4f4-4b8d-4022-b7ad-37b6d80dcbda` (patch).

## 0.1.0

- Show each flight callsign once in its summary.
  Change intent: `flight-summary` (patch).

- Play incoming events with adaptive intervals and remember played events for three hours. Choose a place or use the Mac’s approximate location for nearby flights.
  Change intent: `live-playback` (minor).

- Prepare events and trigger personal notes through a local Murmur server. Arrange polling sources in the order they take turns.
  Change intent: `local-murmur-server` (minor).

- Try a sample flyover at the selected duration in Display settings and see the client version in About.
  Change intent: `macos-flyover` (minor).

- Check for software updates from the menu bar and choose automatic checks and installation in Preferences on update-enabled builds.
  Change intent: `macos-software-updates` (minor).

- Label UTC event times explicitly in the overlay.
  Change intent: `overlay-utc` (patch).

- Show rain showers in the same screen-edge panel as aircraft flyovers.
  Change intent: `rain-preview` (minor).

- Show sunrises, bridge lifts, turning tides, and last trains at the screen edge.
  Change intent: `world-event-previews` (minor).
