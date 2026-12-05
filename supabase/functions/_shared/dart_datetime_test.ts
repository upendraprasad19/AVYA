// OI-538 Landing 4d-ii (diagnose 7b3e9d): `dart_datetime.ts`, the hand port of Dart `DateTime.tryParse` at microsecond
// precision. Its pattern must stay byte-equal to the one `strip_day.ts` carries (4a), so neither copy drifts alone.

import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { DART_PARSE_FORMAT_SOURCE, dartInstantMicros, dartTryParseMicros } from "./dart_datetime.ts";

Deno.test("the pattern equals strip_day.ts's DART_PARSE_FORMAT", async () => {
  const src = await Deno.readTextFile(new URL("./strip_day.ts", import.meta.url));
  const start = src.indexOf("const DART_PARSE_FORMAT = new RegExp(");
  assert(start >= 0, "strip_day.ts no longer declares DART_PARSE_FORMAT");
  const end = src.indexOf(");", start);
  const pieces = src.slice(start, end).match(/"(?:[^"\\]|\\.)*"/g) ?? [];
  assert(pieces.length > 0, "no string pieces found");
  const pattern = pieces.map((p) => JSON.parse(p) as string).join("");
  assertEquals(pattern, DART_PARSE_FORMAT_SOURCE);
});

Deno.test("microseconds: the first six fraction digits, the rest dropped", () => {
  const base = Date.parse("2026-11-12T04:30:00Z") * 1000;
  assertEquals(dartTryParseMicros("2026-11-12T10:00:00.000001+05:30"), base + 1);
  assertEquals(dartTryParseMicros("2026-11-12T10:00:00.0000019+05:30"), base + 1);
  assertEquals(dartTryParseMicros("2026-11-12T10:00:00.5+05:30"), base + 500000);
  assertEquals(dartTryParseMicros("2026-11-12T04:30:00Z"), base);
  assertEquals(dartTryParseMicros("2026-11-12 04:30:00+00:00"), base);
  assertEquals(dartTryParseMicros("20261112T043000Z"), base);
});

Deno.test("a value with no zone is IST wall time (the app's market; Dart reads the device's local time)", () => {
  assertEquals(dartTryParseMicros("2026-11-12T10:00:00"), Date.parse("2026-11-12T04:30:00Z") * 1000);
  assertEquals(dartTryParseMicros("2026-11-12"), Date.parse("2026-11-11T18:30:00Z") * 1000);
});

Deno.test("unparseable is null (tryParse), and -1 for the restore's _instant", () => {
  for (const bad of ["", "yesterday", "2026-11-12T10:00:00+5:30", "2026/11/12", "2026-11-12T1"]) {
    assertEquals(dartTryParseMicros(bad), null, bad);
  }
  assertEquals(dartInstantMicros(null), -1);
  assertEquals(dartInstantMicros(42), -1);
  assertEquals(dartInstantMicros("nope"), -1);
});

Deno.test("out-of-range fields roll over as Dart's do", () => {
  assertEquals(dartTryParseMicros("2026-02-30T00:00:00Z"), Date.parse("2026-03-02T00:00:00Z") * 1000);
});
