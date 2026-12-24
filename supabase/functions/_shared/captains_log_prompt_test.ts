// AS6a (plan docs/plans/athlete-state-as6a-coach-reads-log.md, D3): the text that
// tells the coach how to use snapshot.captains_log. The Dart half,
// test/contracts/coach_captains_log_behavioral_test.dart, reads the same fixture.
// Run: deno test --no-check --allow-all --node-modules-dir=none \
//   supabase/functions/_shared/captains_log_prompt_test.ts

import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import {
  CAPTAINS_LOG_ADDENDUM,
  captainsLogAddendumFor,
  hasCaptainsLog,
} from "./captains_log_prompt.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/coach_captains_log.json", import.meta.url)),
);
const off = () => undefined;

Deno.test("the app's block gets the text, once, with its own separator", () => {
  assertEquals(captainsLogAddendumFor({ captains_log: fixture.captains_log }, off), "\n\n" + CAPTAINS_LOG_ADDENDUM);
});

Deno.test("no key, or nothing in it: no text", () => {
  for (
    const snapshot of [
      undefined,
      null,
      "captains_log",
      [],
      {},
      { captains_log: null },
      { captains_log: "TRAINING DAYS" },
      { captains_log: ["TRAINING DAYS"] },
      { captains_log: [["Mon"]] },
      { captains_log: {} },
      { captains_log: { "TRAINING DAYS": [] } },
      { captains_log: { "TRAINING DAYS": "Mon" } },
    ]
  ) {
    assertEquals(hasCaptainsLog(snapshot), false, JSON.stringify(snapshot));
    assertEquals(captainsLogAddendumFor(snapshot, off), "");
  }
});

Deno.test("the switch: exactly \"true\" silences it", () => {
  const snapshot = { captains_log: fixture.captains_log };
  const get = (v: string | undefined) => (n: string) => n === "DISABLE_COACH_CAPTAINS_LOG_RULE" ? v : undefined;
  assertEquals(captainsLogAddendumFor(snapshot, get("true")), "");
  for (const v of [undefined, "", "TRUE", "1", "false"]) {
    assert(captainsLogAddendumFor(snapshot, get(v)) !== "", `value ${v}`);
  }
});

Deno.test("the text names entries the app really sends", () => {
  for (const title of ["TRAINING DAYS", "LIFT PROGRESS", "DAILY BURN"]) {
    assertStringIncludes(CAPTAINS_LOG_ADDENDUM, "- " + title + " ");
    assert(title in fixture.captains_log, title);
  }
});

// Source only: the call and its place in ai-proxy, and nowhere else.
Deno.test("ai-proxy appends it once, last, before the size log; no other function does", async () => {
  const read = (f: string) => Deno.readTextFile(new URL(`../${f}/index.ts`, import.meta.url));
  const src = await read("ai-proxy");
  const call = "systemPrompt += captainsLogAddendumFor(snapshot_json);";
  assertEquals(src.split("captainsLogAddendumFor(").length - 1, 1);
  const at = src.indexOf(call);
  assert(at > src.indexOf("systemPrompt += recentActions.text;"));
  assert(src.indexOf("[ai-proxy] system_prompt_size=") > at);
  for (const f of ["ai-media-proxy", "weekly-report"]) {
    assertEquals((await read(f)).includes("captains_log_prompt"), false, f);
  }
});
