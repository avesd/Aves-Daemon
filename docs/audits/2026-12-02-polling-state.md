# Aves Daemon macOS polling audit — December 2, 2026

## Summary

Both findings are resolved. Device-location feeds keep their polling cadence as the selected place changes, and playback history distinguishes the original UTF-8 bytes of each event ID.

## Scope and method

Reviewed the current worktree's polling scheduler, device-location transitions, source cooldowns, local queue, playback history and presentation callbacks. Compared them with the local API, Rhythm settings and existing polling tests. The earlier regional audit covered adding a successfully refreshed cell to a round already in progress. The local identity audit covered matching a PUT body to its path. [Regional polling audit](2026-11-25-regional-and-local-polling.md#L13) · [Local identity audit](2026-11-25-local-event-identity.md#L13)

## Findings

### AUDIT-001 — A fixed feed can postpone an unrelated device-location retry

- **Class, severity and confidence** Defect, P2, high confidence.
- **Original behavior** After a location failure, the scheduler considered only sources with usable destinations. A fixed source's six-hour cooldown could delay a regional source's next scheduled five-minute location refresh. Regional events could expire during that wait. [Polling contract](../../apps/macos/README.md#L131)
- **Status** Resolved. A follow-up found that a valid device fix could expire, or the device could move after waking, during another destination's cooldown. With a valid regional source and device location enabled, the scheduler now rechecks the selected cell at the configured polling interval. Network requests still observe their individual destination cooldowns. A manually fixed region can retain its longer wait. [Wait calculation](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L120)

### AUDIT-002 — Distinct stored event IDs can share one playback history entry

- **Class, severity and confidence** Defect, P3, high confidence.
- **Original behavior** The local server compared the UTF-8 bytes of addressed IDs. Swift's string equality merged canonically equivalent IDs in the built-in queue, the supplier map and playback history. A second note could expire while the client treated it as played. [Local API](../../apps/macos/README.md#L69)
- **Status** Resolved. These paths use byte keys. Requests sent to event feeds carry their original spellings. The client reads the old preference dictionaries and writes byte-keyed histories when they change. [Local filter](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalEventStore.swift#L104) · [History](../../apps/macos/Sources/AvesdOverlay/Polling/PlaybackHistory.swift#L18)

## Verification record

- The two-round regression used a temporary location failure and a fixed feed with a two-hour cooldown. After the five-minute interval, a simulated successful fix made the regional source playable. The fixed feed received one request across both rounds and retained its longer wait when configured alone. The test used a simulated location and clock. [Polling regression](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L421)
- Repository-root `make validate` and `make build-macos` passed with Node 26.12.1, Rust 1.100.1 and Apple Swift 6.3.3.
- The device regression started with a valid fix due to expire within the interval and two destinations in cooldown. Only the new region received a request after the cell changed. The old region and fixed feed stayed in cooldown. The input location and clock were simulated. [Regional regression](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L451)
- A Swift regression stored both Unicode spellings in SQLite. Each played once in a new history. With a legacy history, only the unseen spelling played. Both exact originals remained in the source history and were recognized by the trigger after reopening. [Identity regression](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L484)

## Suggested remediation order

All findings in this report are resolved.

## Follow-up checklist

- [x] `AUDIT-001` Retry location at the base interval while the fixed source remains in cooldown.
- [x] `AUDIT-002` Play and remember both byte-distinct keys independently through poll, trigger and history reload.
