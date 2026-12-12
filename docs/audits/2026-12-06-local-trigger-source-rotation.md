# Repository Audit - 2026-12-06

## Resolution

Resolved locally. Only a displayed local event advances the rotation.
[Polling tests](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift)
exercise both outcomes of the trigger. `make validate` passed on macOS.

## Original summary

One P3 defect affects the macOS client's source rotation. After an immediate local notification appears, the next poll can give the local queue a second consecutive turn.

## Scope and Method

Reviewed the local trigger, poll selection, pending playback, history and completion callbacks. Built a Swift fixture from the checkout's polling sources and playback callback implementation. It used an in-memory local queue fixture, a synthetic HTTP response and a presenter that confirmed display. No running desktop client or network feed was required. [Local trigger entry](../../apps/macos/Sources/AvesdOverlay/OverlayApp.swift#L29) · [Playback completion](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift#L142)

## Findings

### AUDIT-001 - A displayed local trigger leaves the source rotation at its old position

- **Class** `defect`
- **Severity and confidence** P3, high. Another eligible source can wait an extra polling interval.
- **Evidence** A displayed poll result records its source. A new immediate trigger starts playback with an empty completion handler. The shared playback path records the event ID but does not advance the source. The next poll uses the old source position. [Poll completion](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L79) · [Trigger completion](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L105) · [Source order and history](../../apps/macos/Sources/AvesdOverlay/Polling/EventPolling.swift#L174)
- **Decision boundary** Source order is user-configurable. When several sources have an event, polling resumes after the source whose event last appeared. [Local server contract](../../apps/macos/README.md#L73) · [Polling contract](../../apps/macos/README.md#L131)
- **Behavior and impact** Put the local source before a fixed feed. Display a new immediate local event. On the next round, both the local queue and the fixed feed have fresh, distinct events. With no previous polled display, the client starts at the beginning and plays the queued local event. The fixed feed was due next and its candidate can miss that round.
- **Remediation** Record the local source when a new trigger receives its shown callback. Preserve the existing handling of already-pending polls and ignore superseded or expired displays. Verify the mixed-source sequence with distinct event IDs, including a control in which the trigger never appears.

## Verification Record

The Swift fixture reported a started trigger, a successful next poll and the sequence `immediate local`, `local queue`. The expected second item was the fixed feed's event. Existing tests exercise rotation between polls and supersession of local triggers in separate cases. [Poll rotation tests](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L88) · [Trigger lifecycle tests](../../apps/macos/Tests/AvesdOverlayTests/PollingTests.swift#L146)

## Suggested Remediation Order

1. `AUDIT-001` - Advance rotation when the immediate local event becomes visible.

## Follow-up Checklist

- [x] `AUDIT-001` - After a shown local trigger, the next eligible source in the configured order gets the next poll.
