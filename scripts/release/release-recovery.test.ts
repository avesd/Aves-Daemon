import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import * as FileSystem from "node:fs";
import { tmpdir } from "node:os";
import * as Path from "node:path";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { parse } from "yaml";

const manifest = "apps/macos/version.json";
const history = "apps/macos/.changeset/history/2026-Q4";
const changelog = Path.join(history, "CHANGELOG.md");
const ledger = Path.join(history, "ledger.yaml");
const note = ".changeset/fixture.md";
const extraNote = ".changeset/next.md";
const noteSource = "---\napps/macos: patch\n---\n\nRelease fixture.\n";
const preload = [
    'import fs from "node:fs";',
    'import { syncBuiltinESMExports } from "node:module";',
    'const date = Date;',
    'const now = date.parse(process.env.RELEASE_TEST_DATE);',
    'globalThis.Date = class extends date {',
    '    constructor(...args) { super(...(args.length ? args : [now])); }',
    '    static now() { return now; }',
    '};',
    'function interrupt(file) {',
    '    const stop = process.env.RELEASE_TEST_STOP;',
    '    if (stop && file.endsWith("/" + stop)) process.kill(process.pid, "SIGKILL");',
    '}',
    'const rename = fs.renameSync;',
    'fs.renameSync = (source, file) => { rename(source, file); interrupt(file); };',
    'const unlink = fs.unlinkSync;',
    'fs.unlinkSync = (file) => { unlink(file); interrupt(file); };',
    'syncBuiltinESMExports();',
].join("\n");

test("an interrupted CLI apply finishes the recorded macOS release once", (t) => {
    const temp = FileSystem.mkdtempSync(Path.join(tmpdir(), "avesd-release-recovery-"));
    t.after(() => FileSystem.rmSync(temp, { recursive: true, force: true }));

    const fixture = (name: string): string => {
        const root = Path.join(temp, name);
        const releaseScripts = Path.join(root, "scripts/release");
        FileSystem.cpSync(import.meta.dirname, releaseScripts, { recursive: true });
        FileSystem.symlinkSync(Path.resolve(import.meta.dirname, "../../node_modules"), Path.join(root, "node_modules"), "dir");
        FileSystem.writeFileSync(Path.join(root, "package.json"), '{"type":"module"}\n');
        FileSystem.writeFileSync(Path.join(root, "interrupt.mjs"), preload);
        FileSystem.mkdirSync(Path.join(root, "apps/macos"), { recursive: true });
        FileSystem.mkdirSync(Path.join(root, ".changeset"));
        FileSystem.writeFileSync(Path.join(root, manifest), '{"version":"0.1.0","build":2}\n');
        FileSystem.writeFileSync(Path.join(root, note), noteSource);
        return root;
    };
    const run = (root: string, command: "apply" | "plan", date: string, stop = "") => {
        return spawnSync(process.execPath, [
            "--import",
            "./interrupt.mjs",
            "scripts/release/release-changesets.ts",
            command,
        ], {
            cwd: root,
            env: {
                ...process.env,
                AVESD_CHANGESET_TARGET: "apps/macos",
                RELEASE_TEST_DATE: date,
                RELEASE_TEST_STOP: stop,
            },
            encoding: "utf8",
            timeout: 5000,
        });
    };
    const start = "2026-12-31T23:59:59Z";
    const retry = "2027-01-01T00:00:01Z";
    const control = fixture("control");
    const preview = run(control, "plan", start);
    assert.equal(preview.status, 0, preview.stderr);
    assert.equal(FileSystem.existsSync(Path.join(control, ".changeset/.release-apply")), false);
    const normal = run(control, "apply", start);
    assert.equal(normal.status, 0, normal.stderr);
    assert.match(FileSystem.readFileSync(Path.join(control, changelog), "utf8"), /^# Changelog\n\n## 0\.1\.1\n/);
    const entries = parse(FileSystem.readFileSync(Path.join(control, ledger), "utf8"));
    assert.deepEqual(Object.keys(entries), ["0.1.1"]);
    assert.equal(entries["0.1.1"].previousVersion, "0.1.0");
    assert.deepEqual(entries["0.1.1"].intents, ["fixture"]);

    const files = [manifest, changelog, ledger, note];
    for (const [index, cutoff] of files.entries()) {
        const root = fixture("interrupt-" + index);
        const stopped = run(root, "apply", start, cutoff);
        assert.equal(stopped.signal, "SIGKILL", cutoff + ": " + stopped.stderr);
        assert.match(run(root, "plan", retry).stderr, /Run make version-packages to recover/);
        if (cutoff === manifest) {
            const lock = new DatabaseSync(Path.join(root, ".changeset/.release-apply/state.sqlite"));
            try {
                lock.exec("BEGIN EXCLUSIVE");
                assert.match(run(root, "apply", retry).stderr, /Another process is applying a release/);
            } finally {
                lock.close();
            }
            FileSystem.writeFileSync(Path.join(root, note), noteSource + "\nEdit after interruption.\n");
            assert.match(run(root, "apply", retry).stderr, /Release output changed/);
            assert.equal(FileSystem.existsSync(Path.join(root, changelog)), false);
            FileSystem.writeFileSync(Path.join(root, note), noteSource);
            FileSystem.writeFileSync(Path.join(root, extraNote), noteSource);
        }
        const recovered = run(root, "apply", retry);
        assert.equal(recovered.status, 0, recovered.stderr);
        assert.match(recovered.stdout, /Recovered the interrupted release application/);
        for (const file of [manifest, changelog, ledger]) {
            assert.equal(FileSystem.readFileSync(Path.join(root, file), "utf8"), FileSystem.readFileSync(Path.join(control, file), "utf8"));
        }
        assert.equal(FileSystem.existsSync(Path.join(root, note)), false);
        assert.equal(FileSystem.existsSync(Path.join(root, "apps/macos/.changeset/history/2027-Q1")), false);
        if (cutoff === manifest) {
            assert.equal(FileSystem.readFileSync(Path.join(root, extraNote), "utf8"), noteSource);
        } else {
            const noPending = run(root, "apply", retry);
            assert.equal(noPending.status, 0, noPending.stderr);
            assert.match(noPending.stdout, /No pending release changesets/);
        }
        assert.deepEqual(JSON.parse(FileSystem.readFileSync(Path.join(root, manifest), "utf8")), { version: "0.1.1", build: 3 });
    }
});
