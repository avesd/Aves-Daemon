# Repository Audit - 2026-12-19

## Summary

Aves Daemon (`aves-dashboard`) has one additional confirmed P3 defect. The macOS local server accepts impossible expiry dates and can keep or display a candidate after the intended date. The [earlier playback audit](2026-12-19-playback-maintainability.md) records two independent client issues.

## Scope and Method

The native follow-up at `3db7fa9` examined state transitions, choices, coupling and effect ownership across 127 native files and 1,437 source units. The inventory includes Swift closures, getters and observers, Rust closures and macro definitions, trait signatures and C declarations. Generated files tracked in the repository were included. Ignored build outputs, dependencies and backup files were excluded from the source count.

The finding follows the [local write contract](../../apps/macos/README.md#L69-L75) through request parsing, expiry, storage and pending playback. A standalone Swift probe used the current source definition of `ScriptEvent`, the unchanged `PlayedQuery` type, the project’s Rust FFI build and a copy of the [note fixture](../../crates/avesd-events/fixtures/note.json#L1-L9). No product code, queued events or Git state were changed.

## Findings

### AUDIT-001 - A calendar rollover turns invalid expiry input into a valid future deadline

- **Class** `defect`
- **Severity and confidence** P3, high confidence on the tested macOS runtime.
- **Evidence** The [contract](../../apps/macos/README.md#L75-L75) requires an RFC 3339 expiry and [rejects invalid events](../../apps/macos/README.md#L91-L91). [ScriptEvent.init](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalMurmurServer.swift#L201-L220) checks whether Foundation returns a date and whether it is in the future. A successful conversion can normalize invalid components. In the probe, `2027-02-29T10:45:12Z` produced March 1, `2027-04-31T10:45:12Z` produced May 1, and hour 25 on March 1 produced 01:55:12 the next day. A valid timestamp followed by trailing text also passed.
- **Decision boundary** [Script write handling](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalMurmurServer.swift#L101-L117) already translates validation errors to HTTP 422. The deadline determines both [queue eligibility](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalEventStore.swift#L70-L99) and [whether a pending display may start](../../apps/macos/Sources/AvesdOverlay/Overlay/OverlaySession.swift#L239-L256). Both paths trust the first conversion. Preserve omitted deadlines and retry behavior.
- **Behavior and impact** A calendar calculation in a calling script can emit a nonexistent leap day or month-end. The server can accept the candidate and move its deadline into the next month. A valid PUT for the same ID with an explicit corrected deadline can repair a saved candidate. Omitting that field on retry preserves the displaced deadline. The affected surface is local scripted events on macOS.
- **Remediation** Make the local expiry parser consume the entire field and validate calendar and clock components in the supplied offset before accepting the instant. Keep fractional seconds, correct zone conversion and the existing check against the current clock. Extend the [loopback write and trigger tests](../../apps/macos/Tests/AvesdOverlayTests/LocalServerTests.swift#L41-L67) with future valid and invalid leap days, April 31, an overflowing hour and trailing text. Require 422 for invalid inputs, unchanged queue contents and zero playback calls. Verify an offset crossing a day boundary and a fractional second preserve their instant. Retain a separate expired-but-valid date case.

## Verification Record

The probe executed the complete `ScriptEvent` initializer with the native playability check. Four malformed future values were accepted. A valid ordinary date, leap day, fractional timestamp and explicit offset also parsed. A past valid date threw `expired` and a non-date threw `expiry`. Response codes and storage effects were traced in the handlers. No live request was submitted in this probe.

The unchanged source tree passed `make validate` during the earlier audit, including 35 Swift tests. The existing [expiry exercise](../../apps/macos/Tests/AvesdOverlayTests/LocalServerTests.swift#L120-L130) uses a formatted valid timestamp. The malformed calendar cases above require separate coverage. Linux and Windows GUI execution and a fresh packaged app launch were outside this follow-up.

## Suggested Remediation Order

1. `AUDIT-001` - Reject invalid calendar input once before the storage and immediate-display branches diverge.

## Follow-up Checklist

- [ ] `AUDIT-001` - Verify invalid inputs yield 422 without changing the queue or starting playback. Confirm valid offsets, fractions and existing expiry semantics survive.
