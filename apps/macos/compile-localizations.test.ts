import assert from "node:assert/strict";
import test from "node:test";
import { catalogSymbols } from "./compile-localizations.ts";

test("translations can reorder arguments but must preserve each position and type", () => {
    const entry = (value: string) => ({ stringUnit: { state: "translated", value } });
    const check = (value: string) => catalogSymbols("Overlay", {
        sourceLanguage: "en",
        strings: { route: { localizations: { en: entry("%1$@ in %2$lld minutes (100%%)"), "zh-Hans": entry(value) } } }
    }, ["en", "zh-Hans"]);

    assert.doesNotThrow(() => check("%2$lld 分钟后抵达%1$@（100%%）"));
    for (const value of ["即将抵达", "%1$@", "%2$@ %1$lld", "%1$@ %1$@ %2$lld", "%3$lld %1$@", "%@ %2$lld", "%1$@ %2$lld (100%)", "%1$@ %2$lld %3$"]) {
        assert.throws(() => check(value), /Overlay \/ route \/ zh-Hans/);
    }
});

test("static labels may contain a literal percentage", () => {
    const text = { stringUnit: { state: "translated", value: "100%" } };
    assert.doesNotThrow(() => catalogSymbols("Settings", {
        sourceLanguage: "en", strings: { full: { localizations: { en: text } } }
    }, ["en"]));
});

test("malformed catalogs identify the failing table, entry or language", () => {
    const check = (input: unknown) => catalogSymbols("Overlay", input, ["en", "ja"]);
    const catalog = (route: unknown) => ({ sourceLanguage: "en", strings: { route } });
    const en = { stringUnit: { state: "translated", value: "Route" } };
    assert.throws(() => check(null), /Overlay/);
    assert.throws(() => check({ strings: {} }), /Overlay \/ sourceLanguage/);
    assert.throws(() => check({ sourceLanguage: "en", strings: [] }), /Overlay \/ strings/);
    assert.throws(() => check(catalog(null)), /Overlay \/ route/);
    assert.throws(() => check(catalog({})), /Overlay \/ route \/ localizations/);
    for (const value of [null, 42, " "]) {
        const ja = { stringUnit: { state: "translated", value } };
        assert.throws(() => check(catalog({ localizations: { en, ja } })), /Overlay \/ route \/ ja \/ stringUnit/);
    }
});

test("plural categories are required and checked against the source format", () => {
    const other = { stringUnit: { state: "translated", value: "%lld minutes" } };
    const check = (one: unknown) => catalogSymbols("Overlay", {
        sourceLanguage: "en",
        strings: { duration: { localizations: { en: { variations: { plural: { one, other } } } } } }
    }, ["en"]);
    assert.throws(() => check(undefined), /Overlay \/ duration \/ en \/ one/);
    assert.throws(() => check({ stringUnit: { state: "translated", value: "one minute" } }), /format in Overlay \/ duration \/ en \/ one/);
    assert.match(check(other), /func duration/);
});
