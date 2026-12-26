// OI-538 Landing 4c: the silent-candidate cutoff is an IST date (pure; message.ts imports no handler, so this file
// binds no port).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { reengagementCutoffDate } from "./message.ts";

Deno.test("the cutoff is the IST date three days back, also between 18:30 and 24:00 UTC", () => {
  // 19:00 UTC on 1 Dec = 00:30 IST on 2 Dec; three days back = 00:30 IST on 29 Nov (the UTC date was 28 Nov).
  assertEquals(reengagementCutoffDate(Date.parse("2026-12-01T19:00:00Z"), 3), "2026-11-29");
  // The 06:30 UTC cron (12:00 IST): IST and UTC dates agree.
  assertEquals(reengagementCutoffDate(Date.parse("2026-12-01T06:30:00Z"), 3), "2026-11-28");
  // 18:29 UTC = 23:59 IST: still the same IST day.
  assertEquals(reengagementCutoffDate(Date.parse("2026-12-01T18:29:00Z"), 3), "2026-11-28");
  assertEquals(reengagementCutoffDate(Date.parse("2026-12-01T18:30:00Z"), 3), "2026-11-29");
});

Deno.test("the handler passes the IST cutoff, never a UTC slice (hermes 4c HC F1; presence, read as text)", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/\/\/[^\n]*/g, " ");
  assertEquals(code.includes("const cutoffDate = reengagementCutoffDate(nowMs, SILENCE_DAYS_FALLBACK);"), true);
  assertEquals(/cutoffIso\.(slice|substring|split)\(/.test(code), false, "no UTC date taken from the ISO cutoff");
  assertEquals(code.includes("p_cutoff_date: cutoffDate,"), true, "the rpc gets that date");
});
