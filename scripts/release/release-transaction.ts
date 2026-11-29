/**
 * @author WMXPY
 * @package Scripts
 * @namespace Scripts_Release
 * @description Release Transaction
 */

import { isRecord } from "./release-validation.ts";
import * as FileSystem from "node:fs";
import * as Path from "node:path";
import { DatabaseSync } from "node:sqlite";

export type ReleaseWrite = {
    readonly path: string;
    readonly before: string | null;
    readonly after: string | null;
};

const stateDirectory = ".changeset/.release-apply";

const checkLegacyLock = (root: string): void => {
    if (FileSystem.existsSync(Path.join(root, ".changeset/.applying"))) {
        throw new Error("Found the old release lock. Reconcile the release files before removing .changeset/.applying.");
    }
};

const readPending = (database: DatabaseSync): readonly ReleaseWrite[] | undefined => {
    const row = database.prepare("SELECT writes FROM pending WHERE id = 1").get();
    if (!row) {
        return undefined;
    }
    const writes: unknown = JSON.parse(String(row.writes));
    if (!Array.isArray(writes) || writes.length === 0 || !writes.every((write): write is ReleaseWrite => {
        return isRecord(write) && typeof write.path === "string"
            && (write.before === null || typeof write.before === "string")
            && (write.after === null || typeof write.after === "string");
    })) {
        throw new Error("Invalid pending release record");
    }
    return writes;
};

const withDatabase = <T>(filename: string, readOnly: boolean, use: (database: DatabaseSync) => T): T => {
    const database = new DatabaseSync(filename, { readOnly });
    try {
        return use(database);
    } catch (error) {
        if (isRecord(error) && error.code === "ERR_SQLITE_ERROR" && error.errcode === 5) {
            throw new Error("Another process is applying a release", { cause: error });
        }
        throw error;
    } finally {
        database.close();
    }
};

export const previewRelease = <T>(root: string, preview: () => T): T => {
    checkLegacyLock(root);
    const file = Path.join(root, stateDirectory, "state.sqlite");
    if (!FileSystem.existsSync(file)) {
        try {
            const result = preview();
            if (!FileSystem.existsSync(file)) {
                return result;
            }
        } catch (error) {
            if (!FileSystem.existsSync(file)) {
                throw error;
            }
        }
    }
    return withDatabase(file, true, (database): T => {
        database.exec("BEGIN");
        const hasTable = database.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'pending'").get();
        if (hasTable && readPending(database)) {
            throw new Error("A release application was interrupted. Run make version-packages to recover it before previewing.");
        }
        return preview();
    });
};

const outputPath = (root: string, name: string): string => {
    const file = Path.resolve(root, name);
    if (Path.isAbsolute(name) || file === root || !file.startsWith(root + Path.sep)) {
        throw new Error("Invalid release output path: " + name);
    }
    return file;
};

const checkOutput = (file: string, write: ReleaseWrite): { current: string | null; mode: number } => {
    let current: string | null = null;
    let mode = 0o666 & ~process.umask();
    try {
        const stat = FileSystem.lstatSync(file);
        if (!stat.isFile()) {
            throw new Error("Expected a regular release output file: " + write.path);
        }
        current = FileSystem.readFileSync(file, "utf8");
        mode = stat.mode & 0o777;
    } catch (error) {
        if (!isRecord(error) || error.code !== "ENOENT") {
            throw error;
        }
    }
    if (current !== write.before && current !== write.after) {
        throw new Error("Release output changed outside the pending operation: " + write.path);
    }
    return { current, mode };
};

const finishWrites = (root: string, stage: string, writes: readonly ReleaseWrite[]): void => {
    const outputs = writes.map((write) => {
        const file = outputPath(root, write.path);
        checkOutput(file, write);
        return { file, write };
    });
    FileSystem.rmSync(stage, { force: true });
    for (const { file, write } of outputs) {
        const { after } = write;
        const { current, mode } = checkOutput(file, write);
        if (current === after) {
            continue;
        }
        if (after === null) {
            FileSystem.unlinkSync(file);
            continue;
        }
        FileSystem.mkdirSync(Path.dirname(file), { recursive: true });
        FileSystem.writeFileSync(stage, after, { flag: "wx", mode: 0o600, flush: true });
        FileSystem.chmodSync(stage, mode);
        FileSystem.renameSync(stage, file);
    }
};

export const applyReleaseTransaction = (
    root: string,
    prepare: () => readonly ReleaseWrite[],
): "applied" | "recovered" | "empty" => {
    checkLegacyLock(root);
    const directory = Path.join(root, stateDirectory);
    FileSystem.mkdirSync(directory, { recursive: true, mode: 0o700 });
    return withDatabase(Path.join(directory, "state.sqlite"), false, (database) => {
        database.exec("PRAGMA synchronous = FULL; PRAGMA locking_mode = EXCLUSIVE; BEGIN EXCLUSIVE");
        database.exec("CREATE TABLE IF NOT EXISTS pending (id INTEGER PRIMARY KEY CHECK (id = 1), writes TEXT NOT NULL) STRICT");
        database.exec("COMMIT");

        const pending = readPending(database);
        const writes = pending ?? prepare();
        if (!writes.length) {
            return "empty";
        }
        if (!pending) {
            database.prepare("INSERT INTO pending (id, writes) VALUES (1, ?)").run(JSON.stringify(writes));
        }
        finishWrites(Path.resolve(root), Path.join(directory, "output.tmp"), writes);
        database.exec("DELETE FROM pending WHERE id = 1");
        return pending ? "recovered" : "applied";
    });
};
