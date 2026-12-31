import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { basename } from "node:path";
import { fileURLToPath } from "node:url";

type Argument = { index: number; format: string };

function parseFormat(value: string, context: string) {
    const invalid = (reason: string) => new Error("Invalid format in " + context + ": " + reason);
    const argumentsUsed: Argument[] = [];
    let positional: boolean | undefined;
    let literalPercent = false;
    for (const match of value.matchAll(/%%|%(?:(\d+)\$)?(lld|@)|%/g)) {
        if (match[0] === "%%") continue;
        if (!match[2]) {
            const tail = value.slice(match.index + 1);
            if (/^[a-zA-Z\d$@*+#-]|^\.\d/.test(tail)) throw invalid("Unsupported placeholder near %" + tail);
            literalPercent = true;
            continue;
        }
        const explicit = match[1] !== undefined;
        if (positional !== undefined && positional !== explicit) throw invalid("Mixed positional and sequential placeholders");
        positional = explicit;
        const index = explicit ? Number(match[1]) : argumentsUsed.length + 1;
        if (!Number.isSafeInteger(index) || index < 1) throw invalid("Invalid placeholder position");
        argumentsUsed.push({ index, format: match[2] });
    }
    if (literalPercent && argumentsUsed.length) throw invalid("Use %% for a literal percent sign in formatted text");
    const sorted = argumentsUsed.sort((a, b) => a.index - b.index);
    const parameters: string[] = [];
    for (const { index, format } of sorted) {
        const type = format === "@" ? "String" : "Int";
        if (index > parameters.length + 1 || (parameters[index - 1] && parameters[index - 1] !== type)) {
            throw invalid("Missing or conflicting argument at position " + index);
        }
        parameters[index - 1] = type;
    }
    return { signature: sorted.map(({ index, format }) => index + "$" + format).join(", "), parameters };
}

function object(value: unknown, context: string): Record<string, unknown> {
    if (!value || typeof value !== "object" || Array.isArray(value)) {
        throw new Error("Expected an object in " + context);
    }
    return value as Record<string, unknown>;
}

function pluralForms(translation: unknown, context: string) {
    const { variations } = object(translation, context);
    if (variations === undefined) return;
    const { plural } = object(variations, context + " / variations");
    return object(plural, context + " / variations / plural");
}

function translatedText(unit: unknown, context: string): string {
    const { stringUnit } = object(unit, context);
    const { state, value } = object(stringUnit, context + " / stringUnit");
    if (state !== "translated" || typeof value !== "string" || !value.trim()) {
        throw new Error("Missing translation in " + context + " / stringUnit");
    }
    return value;
}

export function catalogSymbols(table: string, catalog: unknown, languages: string[], requiredKeys: string[] = []): string {
    const { sourceLanguage, strings } = object(catalog, table);
    if (typeof sourceLanguage !== "string" || !sourceLanguage.trim()) {
        throw new Error("Missing source language in " + table + " / sourceLanguage");
    }
    const entries = object(strings, table + " / strings");
    for (const key of requiredKeys) {
        if (!Object.hasOwn(entries, key)) throw new Error("Missing translation in " + table + " / " + key);
    }
    const members: string[] = [];
    for (const [key, entry] of Object.entries(entries)) {
        const context = table + " / " + key;
        const localizations = object(object(entry, context).localizations, context + " / localizations");
        const source = localizations[sourceLanguage];
        const origin = context + " / " + sourceLanguage;
        const plural = pluralForms(source, origin);
        const sourceContext = plural ? origin + " / other" : origin;
        const value = translatedText(plural ? plural.other : source, sourceContext);
        const reference = parseFormat(value, sourceContext);
        for (const language of languages) {
            const translation = localizations[language];
            const where = context + " / " + language;
            const forms = pluralForms(translation, where);
            if (Boolean(forms) !== Boolean(plural)) throw new Error("Inconsistent plural forms in " + where);
            const check = (unit: unknown, path: string) => {
                const { signature } = parseFormat(translatedText(unit, path), path);
                if (signature !== reference.signature) {
                    throw new Error("Invalid translation format in " + path + ": expected [" + reference.signature + "], found [" + signature + "]");
                }
            };
            if (forms) {
                const names = new Set(["other", new Intl.PluralRules(language).select(1), ...Object.keys(forms)]);
                for (const name of names) check(forms[name], where + " / " + name);
            } else {
                check(translation, where);
            }
        }
        if (table === "InfoPlist") continue;
        const symbol = key.replace(/\.([a-zA-Z])/g, (_, initial: string) => initial.toUpperCase());
        const parameters = reference.parameters.map((type, index) => "_ arg" + (index + 1) + ": " + type);
        const member = parameters.length ? "func " + symbol + "(" + parameters.join(", ") + ") ->" : "var " + symbol + ":";
        const argumentsValue = reference.parameters.map((type, index) => {
            const name = "arg" + (index + 1);
            return type === "Int" ? "\\(" + name + ', specifier: "%lld")' : "\\(" + name + ")";
        }).join("");
        const fallback = argumentsValue ? '"' + argumentsValue + '"' : JSON.stringify(value);
        members.push("    package static " + member + " CatalogText { CatalogText(" +
            JSON.stringify(table) + ", " + JSON.stringify(key) + ", " + fallback + ") }");
    }
    return table === "InfoPlist" ? "" : "package enum " + table + "Text {\n" + members.join("\n") + "\n}\n";
}

function compile(output: string, languages: string[], paths: string[]) {
    const symbols: string[] = [];
    const infoPath = fileURLToPath(new URL("Info.plist", import.meta.url));
    const info: unknown = JSON.parse(execFileSync("plutil", ["-convert", "json", "-o", "-", infoPath], { encoding: "utf8" }));
    const usageKeys = Object.keys(object(info, infoPath)).filter(key => key.endsWith("UsageDescription"));
    for (const path of paths) {
        const table = basename(path, ".xcstrings");
        let catalog: unknown;
        try {
            catalog = JSON.parse(readFileSync(path, "utf8"));
        } catch (error) {
            throw new Error("Cannot read catalog " + table + ": " + error, { cause: error });
        }
        symbols.push(catalogSymbols(table, catalog, languages, table === "InfoPlist" ? usageKeys : []));
    }
    mkdirSync(output, { recursive: true });
    for (const path of paths) {
        const format = basename(path) === "InfoPlist.xcstrings" ? "stringsAndStringsdict" : "stringsdictOnly";
        execFileSync("xcrun", ["xcstringstool", "compile", path, "-o", output, "--format", format,
            ...languages.flatMap(language => ["--language", language])], { stdio: "inherit" });
    }
    writeFileSync(output + "/CatalogSymbols.swift", symbols.join("\n"));
}

if (import.meta.main) {
    const [output, languages, ...catalogs] = process.argv.slice(2);
    if (!output || !languages || !catalogs.length) throw new Error("Expected output directory, languages, and catalogs");
    compile(output, languages.split(","), catalogs);
}
