/**
 * @author WMXPY
 * @package Scripts
 * @namespace Scripts_Release
 * @description Release Apply
 */

import { consumedIntents, historySources, releaseQuarter } from "./release-ledger.ts";
import { digest } from "./release-notes.ts";
import { applyReleaseTransaction } from "./release-transaction.ts";
import type { ReleaseWrite } from "./release-transaction.ts";
import type { LedgerEntry, ReleasePlan } from "./release-types.ts";
import { bumpVersionManifest } from "./version.ts";
import * as FileSystem from "node:fs";
import * as Path from "node:path";
import { stringify } from "yaml";

export const applyReleases = (root: string, planRelease: () => ReleasePlan) => {
    return applyReleaseTransaction(root, () => {
        const plan = planRelease();
        return plan.changes.length ? prepareWrites(plan) : [];
    });
};

const prepareWrites = (plan: ReleasePlan): readonly ReleaseWrite[] => {
    for (const ledger of plan.ledgers) {
        const sources = historySources(plan.root, ledger.path);
        if (Object.keys(sources).length !== Object.keys(ledger.quarters).length
            || Object.entries(sources).some(([
                quarter,
                contents,
            ]): boolean => {
                const recorded = ledger.quarters[quarter];
                return !recorded || contents.source !== recorded.source
                    || contents.changelog !== recorded.changelog;
            })) {
            throw new Error(`The release ledger changed after planning: ${ledger.path}`);
        }
    }
    const notes = new Map<string, string>();
    for (const note of plan.notes) {
        const source = FileSystem.readFileSync(Path.join(plan.root, ".changeset", note.id + ".md"), "utf8");
        if (digest(source) !== note.digest) {
            throw new Error("Changeset " + note.id + " changed after planning");
        }
        notes.set(note.id, source);
    }
    const writes: ReleaseWrite[] = [];
    for (const change of plan.changes) {
        const filename = change.kind === "deployment" ? "version.json" : "package.json";
        const path = Path.join(change.path, filename);
        const before = FileSystem.readFileSync(Path.join(plan.root, path), "utf8");
        const result = bumpVersionManifest(before, change.kind, change.bump);
        if (result.currentVersion !== change.currentVersion || result.nextVersion !== change.nextVersion) {
            throw new Error("Version changed after planning: " + change.path);
        }
        writes.push({ path, before, after: result.contents });
    }
    const quarter = releaseQuarter(new Date().toISOString());
    const ledgers = new Map(plan.ledgers.map((ledger) => {
        const entries: Record<string, LedgerEntry> = { ...ledger.quarters[quarter]?.entries };
        return [
            ledger.path,
            entries,
        ] as const;
    }));
    const consumed = new Map(consumedIntents(plan.ledgers).byTarget);
    for (const change of plan.changes) {
        const history = plan.ledgers.find((ledger): boolean => {
            return ledger.path === change.path;
        })!;
        const folder = Path.join(change.path, ".changeset/history", quarter);
        const currentHistory = history.quarters[quarter];
        const previous = (currentHistory?.changelog ?? "").replace(/^# Changelog\r?\n(?:\r?\n)?/, "");
        const entries = change.notes.map((note): string => {
            return `- ${note.summary.replace(/\n(?!\n|$)/g, "\n  ")}\n  Change intent: \`${note.id}\` (${note.releases[change.path]}).`;
        }).join("\n\n");
        writes.push({
            path: Path.join(folder, "CHANGELOG.md"),
            before: currentHistory?.changelog ?? null,
            after: `# Changelog\n\n## ${change.nextVersion}\n\n${entries}\n\n${previous}`.trimEnd() + "\n",
        });
        ledgers.get(change.path)![change.nextVersion] = {
            kind: change.kind,
            previousVersion: change.currentVersion,
            bump: change.bump,
            intents: change.notes.map((note): string => {
                return note.id;
            }),
            digests: Object.fromEntries(change.notes.map((note): [string, string] => {
                return [
                    note.id,
                    note.digest,
                ];
            })),
        };
        for (const note of change.notes) {
            consumed.set(`${change.path}:${note.id}`, note.digest);
        }
        writes.push({
            path: Path.join(folder, "ledger.yaml"),
            before: currentHistory?.source ?? null,
            after: stringify(ledgers.get(change.path)!),
        });
    }
    const appliedNotes = new Set(plan.changes.flatMap((change) => change.notes.map((note) => note.id)));
    for (const note of plan.notes) {
        const consumedByAll = Object.keys(note.releases).every((targetPath): boolean => {
            return consumed.has(`${targetPath}:${note.id}`);
        });
        if (consumedByAll || appliedNotes.has(note.id)) {
            const source = notes.get(note.id)!;
            writes.push({
                path: Path.join(".changeset", note.id + ".md"),
                before: source,
                after: consumedByAll ? null : source,
            });
        }
    }
    return writes;
};
