# Avesd-Core-Monorepo maintainability audit, round two

## Summary

The audit found one local event identity defect. It was resolved and verified on December 2, 2026.

## Scope and method

Reviewed the current local worktree and compared the cited behavior with its owner contracts and earlier reports.

## Findings

### AUDIT-001 — Equivalent Unicode spellings at one event address can create two stored candidates

- **Class and rating** — Defect, P3, high confidence.
- **Evidence and contract** — The [local API](../../apps/macos/README.md#L69) defines one PUT resource per path ID and a distinct result for updating it. At audit time the route used Swift string equality. The [storage key](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalEventStore.swift#L44), [existence check](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalEventStore.swift#L72) and [played-ID filter](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalEventStore.swift#L121) use SQLite's binary text comparison.
- **Behavior and impact** — For a single URL ending in the composed spelling of café, both composed and decomposed body IDs satisfied the path check. The actual store returned created for both writes, which the handler mapped to 201. Excluding the second ID then returned the stale first payload.
- **Status** — Resolved. The [PUT handler](../../apps/macos/Sources/AvesdOverlay/LocalServer/LocalMurmurServer.swift#L112) now compares the UTF-8 bytes of the decoded path ID and the event ID before writing. Existing SQLite keys retain their original spelling.

## Verification record

At audit time, compared the route guard and status mapping with the real Swift store using synthetic Unicode IDs in a temporary SQLite database. Independently compiled the store and read a synthetic candidate in a new process before its deadline, then confirmed expiry. No HTTP listener, installed app, Keychain or user preferences were accessed.

On December 2, 2026, `make validate` passed, including all 28 Swift tests. The [loopback regression](../../apps/macos/Tests/AvesdOverlayTests/LocalServerTests.swift#L70) created a candidate (201), updated its content at the same URL (200), and rejected a canonically equivalent body ID with different UTF-8 bytes (422). Polling returned the updated payload and excluding its ID returned 204.

## Suggested remediation order

All findings in this report are resolved.

## Follow-up checklist

- [x] `AUDIT-001` — Verified updates, mismatched IDs and played-ID exclusion through the local server.
