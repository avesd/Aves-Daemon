# Repository Audit - 2026-12-11

## Resolution

Resolved locally. Replacing a network endpoint or mode starts a separate
playback history. Cancelled rounds retain completed retry deadlines for
unchanged destinations. The [polling suite](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift)
covers both cases. `make validate` passed with 35 Swift tests and the pinned
Rust toolchain. No hosted signing or native Windows execution was involved.

## Original summary

Two new P3 defects affect macOS polling. Replacing a fixed feed can send the previous feed's playback IDs to its replacement. Cancelling a round can discard a confirmed retry delay for a source that stays enabled.

## Scope and Method

Reviewed current macOS settings and polling, local candidates, triggers, history, overlay replacement, cache and preview handling. Sampled shared Rust content, detail targets and frame submission, Win32, X11 and Wayland hosts, archive publication and update configuration. Compared the [earlier local rotation finding](2026-12-06-local-trigger-source-rotation.md#L13) and [desktop client audit](2026-12-11-desktop-clients.md#L5). Their findings are excluded from this count.

Used temporary Swift fixtures built from the polling sources. Replaced localization, network responses and the display callback with controlled equivalents. Invoked rounds directly to reproduce the schedule restart. No app installation, Keychain access, real location, hosted feed, live desktop session or release was needed.

## Findings

### AUDIT-001 - A replacement fixed feed inherits playback IDs from the previous path

- **Class** `defect`
- **Severity and confidence** P3, high. Affects edits that replace a feed with an independent one on the same origin, such as two separate project feeds. The verified effect is an outgoing list of IDs, with no event payload.
- **Evidence** The [address editor](../../apps/macos/Sources/AvesdOverlay/SourceSettings.swift#L104-L111) keeps the row identifier when [saving](../../apps/macos/Sources/AvesdOverlay/SourceSettings.swift#L150-L153). [Source changes](../../apps/macos/Sources/AvesdOverlay/OverlayApp.swift#L98-L106) clear [status and cooldown](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L114-L118). The [destination key](../../apps/macos/Sources/AvesdOverlay/Polling/MurmurSource.swift#L36-L54) omits path, query and mode. [History lookup](../../apps/macos/Sources/AvesdOverlay/Polling/PlaybackHistory.swift#L35-L39) and [network dispatch](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L168-L171) use that key.
- **Decision boundary** A [fixed source](../../apps/macos/README.md#L121) is configured with its complete event URL. The [polling contract](../../apps/macos/README.md#L131) limits outbound playback IDs to those supplied by the receiving source. Global local duplicate suppression still applies across sources.
- **Behavior and impact** After the first feed supplied a displayed event, changing the row to an independent feed at another path on the same host caused the first request to the replacement to include that ID. Reopening the saved history reproduced it. A fresh row at the replacement URL sent no prior ID. The effect is bounded by the three-hour retention window and the [query size limit](../../apps/macos/Sources/AvesdOverlay/Polling/PlayedQuery.swift#L3-L6).
- **Remediation** Reset the supplier association when changing the configured endpoint or mode, for example by assigning a fresh source identity to a replacement feed. Preserve global deduplication, ordinary renames, reordering and regional cell changes. Check the first request after a path or query edit, then reopen preferences and repeat.

### AUDIT-002 - Removing a slow source loses another source's retry delay

- **Class** `defect`
- **Severity and confidence** P3, high for the reproduced overlap. The impact is a premature request to an unchanged source.
- **Evidence** [HTTP retry parsing](../../apps/macos/Sources/AvesdOverlay/Polling/MurmurHTTPClient.swift#L23-L28) returns a deadline. The [task group](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L132-L152) waits for all outcomes. The [cancelled-round return](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L45-L61) precedes the cooldown write. [Preference changes](../../apps/macos/Sources/AvesdOverlay/OverlayApp.swift#L93-L114) cancel and restart polling.
- **Decision boundary** [Changing the source list restarts the wait](../../apps/macos/README.md#L122). An [individual retry delay](../../apps/macos/README.md#L131) still belongs to the unchanged destination. Existing [cooldown checks](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L120-L140) honor a stored deadline.
- **Behavior and impact** One feed returned 503 with a two-hour retry delay while another request was still waiting. Removing the slow feed cancelled that round after the first response. The replacement round at 301 seconds contacted the unchanged feed again. Its second 503 was recorded and the next attempt was correctly suppressed. The original deadline never reached the cooldown map, so the new schedule alone cannot recover it.
- **Remediation** Keep completed retry deadlines for destinations that still match the active configuration, even when the rest of the round is cancelled. Preserve a later deadline if present. Continue discarding cancelled playback. Verify the slow-source removal sequence, a changed destination and eligibility after expiry.

## Verification Record

- Compiled the current Swift request, history and poll selection logic with temporary preferences, a synthetic transport and a synchronous shown callback. Verified the replacement URL received an old ID in memory and after history reload. Changing the row identifier removed it.
- Returned a 7,200-second delay and kept the second task pending. A test-only observation confirmed the task group had collected the retry result before cancellation. Cancelled that round and advanced the poll time by 301 seconds. Observed two requests to the delayed source across three attempts. The third was suppressed.
- Service and bundled public samples matched byte for byte. Thirteen offline Rust tests passed across core, desktop, event and FFI targets with the service fixtures configured. The pinned Rust 1.100.1 toolchain could not initialize in the local rustup directory. The checks used installed Rust 1.93.0. Native Windows, Linux, full Swift application behavior and hosted signing remain unverified.

## Suggested Remediation Order

1. `AUDIT-001` affects the first request after a feed replacement and survives restart.
2. `AUDIT-002` requires a cancelled round with a completed retry response and another source still waiting.

## Follow-up Checklist

- [x] `AUDIT-001` Isolate replacement feeds while retaining local duplicate suppression.
- [x] `AUDIT-002` Retain completed cooldowns for unchanged destinations when a round is cancelled.
