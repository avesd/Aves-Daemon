# Repository Audit - 2026-12-19

## Summary

One decision about macOS playback and three optional improvements remain for playback ownership and renderer coverage.

## Scope and Method

The local worktree at `3db7fa9` contained 213 tracked and eligible untracked files before this report. The first pass read all 164 implementation, test, build, configuration and workflow files below (17,356 lines) for state, branching and dependency signals. The other 49 entries include fixtures, translations, documentation, fonts, pins, manifests and metadata. The second pass traced subsystem paths, guards, ownership changes and recovery. These counts describe inventory and static coverage. Runtime checks are listed separately.

| Area | Files | Paths traced |
| --- | ---: | --- |
| macOS | 63 | Launch and channels, preferences, location refresh, polling, local queue and server, MCP, triggers, playback, panel, details, logo cache, preview, GIF export, localization, telemetry consent and updates |
| Desktop, Linux and Windows | 15 | CLI, event decoding, state locking, timing, display retries, text and rasterization, X11 and Wayland presentation, Windows host and link input |
| Rust core, events and FFI | 59 | Region and event types, clock and detail targets, effect variants, presentation phases, geometry, text masks, drawing commands, C handoff and preview catalogue |
| Delivery and tooling | 27 | Make targets, manifests, toolchain, pin maintenance, generated brand, packaging, versions, ledger recovery, CI and publication |

Applied the [desktop contract](../../README.md#L79-L96), [macOS source rules](../../apps/macos/README.md#L131), [illustration guidance](../design.md#L39) and [release rules](../macos-release.md#L3-L8). Compared the earlier local playback audit covering history ownership, partial rain and sunrise. Those cases have separate guards in the current code. Installed dependencies, generated build output and ignored backup files are outside the inventory. No changes were made to clients, releases or Git state.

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

- Compared renderer cases with the header, checked 17 preview names against fixtures and localization keys, and checked the nine public event examples against the service. Native Linux, Windows and interactive macOS presentation, external links, signing and publication were outside runtime verification.
- `make validate` passed on macOS. The X11 mask test ran separately against
  the local Rust dependencies without a live X server.
