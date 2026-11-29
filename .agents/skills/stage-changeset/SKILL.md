---
name: stage-changeset
description: Record or update pending Aves Daemon macOS changesets and preview the next client version after validated changes to app behavior.
---

# Stage a macOS changeset

Describe what changed for the person using the app or its local server.
`apps/macos` owns the version for Release, Local and Test. Name the channel
when a feature is specific to one build. Internal tooling or documentation
alone needs a note only when it changes the distributed app or how people use it.

Use the completed work for this task and the pending notes in `.changeset/`.
Update a related pending note if it still describes the same change.
Leave notes already recorded in the [client ledger](../../../apps/macos/.changeset/history/) intact.
Write the summary in English and include any action needed to upgrade.
Use `patch` for fixes and `minor` for new features, respecting an explicitly chosen bump.

For a new note, run `make changeset TARGET=apps/macos BUMP=<bump> SUMMARY='<summary>'`
from the root using the [client release workflow](../../../README.md#macos-client-releases).
Run `make version-dry-run TARGET=apps/macos` and report the note and projected version.
Applying versions, Git staging, commits and publication require separate authorization.
