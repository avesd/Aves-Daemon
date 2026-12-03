# Aves Daemon pending overlay playback audit — December 2, 2026

## Summary

The P3 finding is resolved. Pausing polling during a replacement fade prevents the waiting poll result from appearing or entering playback history.

## Scope and method

Traced the macOS handoff from source settings to round cancellation, the native overlay's pending request, the Rust replacement fade, the presentation callback and playback history. Also checked that collapsing and reopening a detail link restores its native click target. Reviewed the previous scheduling and expiry findings. [Earlier polling audit](2026-12-02-polling-state.md#L13) · [Earlier expiry audit](2026-11-25-regional-and-local-polling.md#L31)

## Findings

### AUDIT-001 — Pausing polling can leave an unseen overlay queued for display

- **Class, severity and confidence** Defect, P3, high confidence.
- **Original behavior** The poll checked cancellation before submitting a prepared request. If it was already queued behind the outgoing panel, it could still appear after polling was paused and enter the three-hour playback history. [Source settings](../../apps/macos/README.md#L121) · [Playback history contract](../../apps/macos/README.md#L73)
- **Status** Resolved. When a polling task is cancelled, its request records the cancellation synchronously. At promotion the overlay resolves the waiting request as superseded. An explicit trigger for the same waiting event can claim it for display. [Cancellation handler](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift#L151) · [Promotion](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift#L243)

## Verification record

At audit time, compiled the worktree's Swift polling, overlay session, preferences, local queue and history sources against its built Rust playback library. A synthetic fixed feed returned a note while a previous note was still visible. After the new note entered the pending slot, the probe removed the only source, cancelled the round and advanced the real playback clock by 220 ms. The new note became the current overlay, the round returned true, and the ID was present in history. Network responses and preferences were in memory. The Settings click and live display timing were traced in source.

A separate off-screen AppKit check exercised the real detail-link presenter. Hiding the link detached its native child window, and reopening restored it. That path produced no finding. Signed updates, full-suite validation and live event providers were outside this review.

The Swift regression cancelled the poll after queue admission and advanced through the fade. The cancelled item stayed out of history and played when polling resumed. A second case confirmed that an explicit trigger for that item took ownership and played it once. Root `make validate` and `make build-macos` passed. [Pending poll regression](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L522)

## Suggested remediation order

All findings in this report are resolved.

## Follow-up checklist

- [x] `AUDIT-001` Pausing the last source prevents its queued overlay from appearing or entering history and leaves the same event playable after resuming.
