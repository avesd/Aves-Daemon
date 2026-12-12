# Repository Audit - 2026-12-11

## Summary

All four findings are resolved in the worktree. Live playback now survives temporary display timeouts, records visible events once, protects shared history and reports sunrise differences at the precision provided. Published-release retries also check asset availability.

## Scope and Method

Reviewed the current desktop worktree from archive publication through live polling, platform presentation and local history. Traced interruption, concurrent writers and the return paths of Win32, X11 and Wayland. Compared the new sunrise text with the existing macOS correction. This review used source and existing tests as evidence. Native sessions and hosted release jobs remain unverified.

## Findings

### AUDIT-001 - A temporary display timeout terminates live polling

- **Class** `defect`
- **Severity and confidence** P2, high for the error path. Frequency on native desktops is unknown.
- **Evidence** [Live contract](../../README.md#L81-L82), [Wayland timeout](../../apps/linux/src/wayland.rs#L131-L150), [buffer wait](../../apps/linux/src/wayland.rs#L214-L231), [poll loop](../../apps/desktop/src/feed.rs#L84-L117), [caller](../../apps/desktop/src/lib.rs#L174-L188).
- **Decision boundary** Live mode polls periodically. Invalid startup configuration and one-shot preview errors should still be reported to the caller.
- **Original behavior** Wayland buffer and handshake timeouts ended the process, requiring a manual restart even if the compositor recovered.
- **Status** Resolved. [Live presentation](../../apps/desktop/src/feed.rs#L64-L80) handles explicit transient display errors and keeps the polling cooldown. Other failures still propagate. [Regression cases](../../apps/desktop/src/feed.rs#L202-L228) cover a failure before and after recording, deduplication and an unsupported compositor.

### AUDIT-002 - Playback history follows window closure instead of visible output

- **Class** `defect`
- **Severity and confidence** P2, high for the state transitions.
- **Evidence** [History contract and stop command](../../README.md#L81-L96), [history insertion](../../apps/desktop/src/feed.rs#L59-L62), [file write](../../apps/desktop/src/feed.rs#L52-L57), [Win32](../../apps/windows/src/win32/mod.rs#L218-L233), [X11](../../apps/linux/src/x11.rs#L278-L302), [Wayland](../../apps/linux/src/wayland.rs#L214-L236), [transparent opening frame](../../apps/desktop/src/lib.rs#L195-L218).
- **Decision boundary** Remember played events for three hours. An event that never reaches a visible frame should remain eligible.
- **Original behavior** Stopping during playback lost an already visible event. A Wayland close after a transparent frame could instead suppress an unseen event.
- **Status** Resolved. The three hosts acknowledge successful submissions. [The session](../../apps/desktop/src/lib.rs#L111-L120) ignores transparent frames and consumes the pending ID exactly once. [The regression](../../apps/desktop/src/lib.rs#L195-L218) reads the saved history before the session ends.

### AUDIT-003 - Concurrent live processes overwrite each other's history

- **Class** `defect`
- **Severity and confidence** P2, high.
- **Evidence** [Shared history location](../../README.md#L89-L96), [exclusive lock and read](../../apps/desktop/src/feed.rs#L25-L50), [replacement](../../apps/desktop/src/feed.rs#L52-L57), [per-user path](../../apps/desktop/src/feed.rs#L119-L133).
- **Decision boundary** The per-user history spans regions. A single live process owns each state directory.
- **Original behavior** Two processes could start from an empty file and replace each other’s records because each held its own snapshot.
- **Status** Resolved. The live client holds an exclusive lock on a separate file beside the replaceable history. [A second launch](../../apps/desktop/src/feed.rs#L231-L246) cannot overwrite the first. Offline modes bypass the lock.

### AUDIT-004 - A sub-minute sunrise change is reported as an exact match

- **Class** `defect`
- **Severity and confidence** P3, high.
- **Evidence** [Provider precision and earlier macOS fix](2026-11-24-murmur-playback.md#L30-L36), [shared change model](../../crates/avesd-core/src/overlay/content.rs#L210-L216), [new desktop detail](../../apps/desktop/src/content.rs#L195-L203), [current macOS text](../../apps/macos/Localization/Overlay.xcstrings#L1059).
- **Decision boundary** The event carries whole minutes. Zero can cover a change of up to 59 seconds.
- **Original behavior** Hover details could claim equality when the difference between local sunrise times was less than a minute.
- **Status** Resolved. Zero whole minutes now yields “Within a minute of yesterday”. The earlier and later branches retain their previous wording.

## Hardening Opportunities

### HARDENING-001 - Check required filenames on a published-release retry

Implemented. [Asset checks](../../scripts/release/publish-macos.sh#L12-L25) still compare draft byte counts. A [published retry](../../scripts/release/publish-macos.sh#L33-L38) requires all four files to be uploaded and nonempty. It leaves the public files unchanged, even if the local rebuild has different bytes.

## Verification Record

- Desktop `make validate` passed, including six shared desktop tests and 32 Swift tests. Rust formatting passed for all three desktop packages.
- A local Rust harness checked sunrise deltas of −1, 0 and +1, refused a second live client before networking and played both offline modes while holding the live lock.
- Cross-built Windows and Linux x64 archives and verified the executable formats, contents and Linux permissions. Native desktop interaction and hosted Actions were not run.
- Fourteen isolated publication cases passed with stubbed Git and GitHub commands. Missing, empty and pending public assets failed without an upload or edit. No release was published or modified.

## Completed Remediation Order

1. `AUDIT-002` - Define what counts as played before retrying.
2. `AUDIT-001` - Resume polling after a recoverable failure.
3. `AUDIT-003` - Protect shared state across launches.
4. `AUDIT-004` - Match the precision of the event.

## Follow-up Checklist

- [x] `AUDIT-002` - Visible and unseen events have the correct history after interruption.
- [x] `AUDIT-001` - A temporary timeout allows another live poll.
- [x] `AUDIT-003` - Concurrent launches cannot discard played IDs.
- [x] `AUDIT-004` - The zero-minute detail allows a sub-minute change.
