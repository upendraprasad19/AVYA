// OI-751 (rule 25): text the database takes is one rule. Fixture shared with test/core/pg_text_test.dart, which runs the
// same cases through the app's lib/core/utils/pg_text.dart.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { cutText, pgSafeJson, pgSafeText } from "./pg_text.ts";

const fixture = JSON.parse(await Deno.readTextFile(new URL("./testdata/pg_text_fixture.json", import.meta.url))) as {
  clean: Array<{ id: string; raw: string; safe: string }>;
  cut: Array<{ id: string; raw: string; max: number; cut: string }>;
};

Deno.test("every fixture case: what is taken out, and where a cut ends", () => {
  assert(fixture.clean.length >= 14 && fixture.cut.length >= 8);
  for (const c of fixture.clean) {
    assertEquals(pgSafeText(c.raw), c.safe, c.id);
    assertEquals(pgSafeJson({ text: [c.raw] }), { text: [c.safe] }, c.id);
    assert(c.safe.isWellFormed() && !c.safe.includes(String.fromCharCode(0)), c.id);
  }
  for (const c of fixture.cut) assertEquals(cutText(c.raw, c.max), c.cut, c.id);
});

Deno.test("a request body: every text and key in it, the rest as it was", () => {
  const nul = String.fromCharCode(0), half = String.fromCharCode(0xd83e);
  const body = { message: `Dal${half}`, [`ke${nul}y`]: [`x${nul}`, 1.5, true, null, { deep: `${nul}y` }], text: undefined };
  assertEquals(pgSafeJson(body), { message: "Dal", key: ["x", 1.5, true, null, { deep: "y" }], text: undefined });
  for (const other of [null, 7, true]) assertEquals(pgSafeJson(other), other);
  // A name the caller chose stays a plain name.
  const odd = pgSafeJson(JSON.parse('{"__proto__": {"isPro": true}, "a": 1}'));
  assertEquals(Object.keys(odd), ["__proto__", "a"]);
  assertEquals((odd as { isPro?: boolean }).isPro, undefined);
});

Deno.test("both coach functions clean the whole request before they read it (source)", async () => {
  for (const [file, line, names] of [
    ["../ai-proxy/index.ts", "const body = pgSafeJson(await req.json());", "cutText, pgSafeJson"],
    ["../ai-media-proxy/index.ts", "body = pgSafeJson(await req.json());", "pgSafeJson"],
  ]) {
    const src = (await Deno.readTextFile(new URL(file, import.meta.url))).replace(/^\s*\/\/.*$/gm, "");
    assertEquals(src.split("req.json()").length, 2, `${file}: one door`);
    assert(src.includes(line), file);
    // The names are the shared rule, not ones of the file's own.
    assert(src.includes(`import { ${names} } from "../_shared/pg_text.ts";`), `${file}: import`);
  }
  const proxy = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assert(proxy.includes("const truncatedText = cutText(text, 500);"));
});
