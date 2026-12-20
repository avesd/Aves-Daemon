# Repository Audit - 2026-12-19

## Summary

Aves Daemon (`aves-dashboard`) has two confirmed P3 defects. A macOS feed change can retain supplier history across distinct URL paths. A Linux X11 client can count a fully masked frame as visible. One decision about macOS playback and three optional improvements concern state ownership, extending renderers and the division of responsibilities between polling and presentation.

## Scope and Method

The local worktree at `3db7fa9` contained 213 tracked and eligible untracked files before this report. The first pass read all 164 implementation, test, build, configuration and workflow files below (17,356 lines) for state, branching and dependency signals. The other 49 entries include fixtures, translations, documentation, fonts, pins, manifests and metadata. The second pass traced subsystem paths, guards, ownership changes and recovery. These counts describe inventory and static coverage. Runtime checks are listed separately.

| Area | Files | Paths traced |
| --- | ---: | --- |
| macOS | 63 | Launch and channels, preferences, location refresh, polling, local queue and server, MCP, triggers, playback, panel, details, logo cache, preview, GIF export, localization, telemetry consent and updates |
| Desktop, Linux and Windows | 15 | CLI, event decoding, state locking, timing, display retries, text and rasterization, X11 and Wayland presentation, Windows host and link input |
| Rust core, events and FFI | 59 | Region and event types, clock and detail targets, effect variants, presentation phases, geometry, text masks, drawing commands, C handoff and preview catalogue |
| Delivery and tooling | 27 | Make targets, manifests, toolchain, pin maintenance, generated brand, packaging, versions, ledger recovery, CI and publication |

Applied the [desktop contract](../../README.md#L79-L96), [macOS source rules](../../apps/macos/README.md#L131), [illustration guidance](../design.md#L39) and [release rules](../macos-release.md#L3-L8). Compared the earlier local playback audit covering history ownership, partial rain and sunrise. Those cases have separate guards in the current code. Installed dependencies, generated build output and ignored backup files are outside the inventory. No changes were made to clients, releases or Git state.

## Findings

### AUDIT-001 - Distinct feed paths can keep the previous supplier's history

- **Class** `defect`
- **Severity and confidence** P3, high. Requires a same-origin address edit where Unicode encodings differ but Swift strings compare equal.
- **Evidence** [History isolation contract](../../apps/macos/README.md#L131), [source editing](../../apps/macos/Sources/AvesdOverlay/SourceSettings.swift#L104-L108), [save action](../../apps/macos/Sources/AvesdOverlay/SourceSettings.swift#L150-L155), [UUID rotation](../../apps/macos/Sources/AvesdOverlay/DaemonPreferences.swift#L76-L86), [URL and history keys](../../apps/macos/Sources/AvesdOverlay/Polling/MurmurSource.swift#L28-L53), [supplier lookup](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L173-L176), [request construction](../../apps/macos/Sources/AvesdOverlay/Polling/MurmurHTTPClient.swift#L8-L10).
- **Decision boundary** Editing an address or mode must start a fresh supplier history. A name or position change should preserve it. The path and query are absent from the history key, so a change of UUID is the only separator between two feeds on the same origin.
- **Behavior and impact** Save a fixed feed ending in a composed accented letter, play an event, then replace that path with its decomposed spelling. Swift compares the saved addresses as equal, while Foundation creates two distinct percent-encoded paths. The old UUID survives persistence. The [source observer](../../apps/macos/Sources/AvesdOverlay/OverlayApp.swift#L93-L106) can also suppress the edit. On the next poll the new endpoint can receive the previous supplier's IDs until the three-hour entries expire. A restart preserves the mismatch. This matters for servers that distinguish the encoded paths.
- **Remediation** Compare the trimmed address by UTF-8 bytes when deciding whether to replace the UUID. Keep the existing mode check. Extend the [endpoint replacement test](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L60-L76) with a composed and decomposed path, a query edit and a restart. Require an empty supplier list at the new destination and retain the global replay guard and rename behavior.

### AUDIT-002 - The X11 binary mask can hide the frame that commits playback

- **Class** `defect`
- **Severity and confidence** P3, high for the mismatch. The lost replay requires interruption during a short opening interval on an X11 server without a compositor.
- **Evidence** [First visible frame rule](../../README.md#L89-L96), [Linux fallback](../../apps/linux/README.md#L16-L21), [mask selection](../../apps/linux/src/x11.rs#L110-L116), [mask threshold](../../apps/linux/src/x11.rs#L128-L142), [redraw and submission](../../apps/linux/src/x11.rs#L278-L302), [pending history](../../apps/desktop/src/lib.rs#L111-L119), [pixel predicate](../../apps/desktop/src/card.rs#L63-L65), [persistence and repeat suppression](../../apps/desktop/src/feed.rs#L52-L80).
- **Decision boundary** A successful live submission should count only when some pixels can be displayed. The X11 fallback applies an additional visibility decision after rasterization.
- **Behavior and impact** The cutout discards every pixel below alpha 64. After flushing a frame, the shared session removes its pending record if any source pixel has nonzero alpha. A normal fade can satisfy the latter condition while the entire window is clipped. Stopping the client at that point leaves a persistent played ID even though no visible frame was submitted. Reopening the live client suppresses the event for up to three hours. Composited X11, XWayland and offline previews do not use this combination of mask and live history.
- **Remediation** Track whether any bit survived while constructing the mask. Preserve that result with the current back buffer across exposure redraws and withhold the submission callback until the mask admits pixels. Keep the shared check for hosts without a mask. Test alpha values 0, 1, 63 and 64, a repeated redraw and interruption before visibility. Expect exactly one history write after the first qualifying submission.

## Decision Notes

### DECISION-001 - Define what “appears” means for two rapid macOS triggers

The [trigger contract](../../apps/macos/README.md#L71-L73) ties history to the panel appearing. [OverlaySession](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift#L228-L257) resolves `.shown` when it installs the initial frame. [OverlayPresenter](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlayPresenter.swift#L31-L37) orders the panel and resolves the request before starting frame updates. [EventPolling](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L184-L192) commits history at that point. A second request while progress is zero can immediately replace that frame. The [note effect](../../crates/avesd-core/src/overlay/effects/mod.rs#L126-L133) and [replacement test](../../apps/macos/Tests/AvesdOverlayTests/OverlaySessionTests.swift#L179-L187) explicitly permit a shown note whose headline is still transparent.

Decide whether panel admission is sufficient on macOS or the first visible content must determine history and [usage reporting](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlayPresenter.swift#L59-L68). The desktop rule on first visible submission explicitly covers Linux and Windows. The existing macOS test supports admission. Pin the chosen contract with two note requests before the first advance and check the first ID on replay.

## Hardening Opportunities

### HARDENING-001 - Give poll selection and playback ownership distinct tests

[EventPolling.poll](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L43-L96) reconciles changing destinations, accepts retry deadlines, records source status, collects suppliers, orders candidates and waits for presentation. A trigger can [claim a pending ID](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L99-L116). Pending ownership spans the poll generation, request identity, [supplier set](../../apps/macos/Sources/AvesdOverlay/Polling/PlaybackHistory.swift#L41-L63) and [request lock](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift#L116-L129). A cancellation followed by an explicit claim is intentional and [covered](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L592-L639).

When changing source priority or introducing another admission path, isolate the ordered candidate and supplier collection within the current actor. Keep cancellation, final expiry checks, history completion and rotation with the request owner. This small extraction would let tests vary duplicate suppliers and ordering independently of UI timing. Verify cancellation with and without a claim, then a replacement and expiry. Require one resolution, attribution to every supplying source and rotation only after a shown result.

### HARDENING-002 - Check renderer support when adding drawing codes

The [ABI test](../../crates/avesd-ffi/tests/drawing_abi.rs#L23-L34) forces parity between Rust and the [C codes](../../crates/avesd-ffi/include/avesd.h#L20-L60). The [Swift command switch](../../apps/macos/Sources/AvesdOverlay/Overlay/ArtworkCanvas.swift#L45-L93) silently skips unknown operations. Both [Swift](../../apps/macos/Sources/AvesdOverlay/Overlay/ArtworkCanvas.swift#L17-L29) and [desktop](../../apps/desktop/src/artwork.rs#L246-L266) default unrecognized inks to white. The current code covers all 28 operations and 11 inks, including white by default.

At the next ABI addition, extend the existing compatibility check with renderer coverage for the new code, retaining the production fallbacks. A test-only assertion on an unexpected default with explicit white handling would surface a missing case during fixture playback. Exercise the new primitive and color on each renderer and require the intended shape and color. This adds one small rendering example per extension and avoids a second registry.

### HARDENING-003 - Verify icon fallback when a new illustration joins the catalogue

[Variant selection](../../crates/avesd-core/src/overlay/effects/variants.rs#L25-L55) is shared. The [rain catalogue](../../crates/avesd-core/src/overlay/effects/rain.rs#L10-L23) can choose a still, a shower or an illustration. Some variants [leave icon commands empty](../../crates/avesd-core/src/overlay/effects/mod.rs#L89-L112). Desktop maps [rain changes](../../apps/desktop/src/content.rs#L147-L150) to a [drop fallback](../../apps/desktop/src/card.rs#L282-L294). macOS derives an [icon string during formatting](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlayObservation.swift#L52-L60) and [interprets it in the view](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlayView.swift#L98-L110).

When adding a variant that deliberately leaves its icon empty, add a fixture expectation for the final icon alongside the existing [preview cases](../../crates/avesd-ffi/src/overlay/local_previews.rs#L27-L45). Exercise the same seed at rest and under reduced motion on both renderers. Require a single fallback for empty rain commands and no extra drop when artwork supplies the icon. This catches independent formatting and rendering changes without expanding the wire format.

## Verification Record

- `make validate` passed with offline Cargo, cached pinned Swift dependencies, automatic resolution and updates disabled, and service fixtures supplied. Five Node checks, 13 Rust tests and 35 Swift tests passed, including local loopback and interrupted release recovery. Swift warned about the deprecated skip-update flag and two ignored backup files.
- A separate Swift probe used the source preference, destination, history and query code with in-memory defaults, omitting display-only localization. After a save and reload it produced `/caf%C3%A9` followed by `/cafe%CC%81?played=sample` with the same UUID. A different ASCII path rotated the UUID and produced empty feedback. No network request was sent.
- A temporary copy of the Rust desktop tests added one probe using the actual rasterizer and history file. At scale 1, seed 42 and normal motion, the last-train fixture had maximum alpha 0 at startup and 6, 18 and 38 at approximately 16, 32 and 48 ms. History existed from the 16 ms sample. The first sampled frame to pass the X11 threshold had alpha 116 at 96 ms. The bridge fixture also wrote history below threshold. The mask predicate was evaluated against frame bytes. No X server was used.
- Compared renderer cases with the header, checked 17 preview names against fixtures and localization keys, and checked the nine public event examples against the service. Native Linux, Windows and interactive macOS presentation, external links, signing and publication were outside runtime verification.

## Suggested Remediation Order

1. `AUDIT-001` - Restore supplier isolation where address changes are saved.
2. `AUDIT-002` - Commit playback only after a qualifying X11 submission.

## Follow-up Checklist

- [ ] `AUDIT-001` - Distinct encoded feed paths have separate supplier histories after reload. Renames preserve the original history.
- [ ] `AUDIT-002` - An empty X11 mask leaves the ID pending across redraws. The first visible submission commits it once.
