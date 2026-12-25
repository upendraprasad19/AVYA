import { assert, assertEquals, assertMatch } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { CATALOGUE, CONTRACT_VERSION, type Finding, MAX_FINDINGS, parseRequest, SAFETY_FLAGS } from "./contract.ts";
import { SINCE, SINCE_MIN_DAYS } from "./since.ts";

const TODAY = "2026-12-24";
const FIXTURE = new URL("../_shared/testdata/progress_review_contract.json", import.meta.url);

export const VALID: Record<string, Record<string, unknown>> = {
  goal_reached: {},
  goal_held: {},
  goal_on_track: { date: "2027-03-01" },
  goal_behind: { date: "2027-06-01" },
  goal_not_moving: {},
  goal_drifted: { gap: 2.4 },
  lift_up: { lift: "Bench Press", from: { kg: 60, reps: 8 }, to: { kg: 65, reps: 8 } },
  lift_down: { lift: "Back Squat", from: { kg: 100, reps: 5 }, to: { kg: 90, reps: 5 } },
  lift_steady: { lift: "Cable Row", from: { kg: 40, reps: 10 }, to: { kg: 40, reps: 10 } },
  training_days: { days: [1, 3, 5] },
  logging_good: { good_days: 25, window_days: 28 },
  logging_thin: { good_days: 0, window_days: 28 },
  protein_even: {},
  protein_short: { slot: "breakfast" },
  weight_down: { per_week: 0.33 },
  weight_up: { per_week: 0.2 },
  weight_steady: {},
  usual_sleep: { minutes: 430, nights: 20 },
  usual_steps: { steps: 8200, days: 24 },
};

const request = (findings: unknown, extra: Record<string, unknown> = {}) => ({
  contract_version: 1,
  ask: "review",
  for_user: "u",
  findings,
  safety_flags: [],
  ...extra,
});
function parsed(findings: unknown[]) {
  const r = parseRequest(request(findings), TODAY);
  if (!r.ok) throw new Error(r.error);
  return r;
}
/** The stored values of one finding, or null when it was left out for a bad value. */
function one(code: string, values: unknown): Record<string, unknown> | null {
  const r = parsed([{ code, values }]);
  assertEquals(r.findings.length + r.dropped.bad_value, 1);
  return r.findings[0]?.values ?? null;
}
const refused = (body: unknown) => {
  const r = parseRequest(body, TODAY);
  return r.ok ? "accepted" : r.error;
};

Deno.test("every code of the catalogue is accepted with its values, and kept as sent", () => {
  assertEquals(Object.keys(VALID).sort(), Object.keys(CATALOGUE).sort());
  for (const [code, values] of Object.entries(VALID)) assertEquals(one(code, values), values, code);
});

Deno.test("a missing, extra or mistyped value leaves the finding out", () => {
  for (const [code, values] of Object.entries(VALID)) {
    assertEquals(one(code, { ...values, extra: 1 }), null, `${code} extra`);
    for (const wrong of [null, [], "x", 1]) assertEquals(one(code, wrong), null, `${code} ${wrong}`);
    for (const name of Object.keys(values)) {
      const { [name]: _, ...rest } = values;
      const optional = name === "date";
      assertEquals(one(code, rest) === null, !optional, `${code} without ${name}`);
      for (const wrong of [null, undefined, true, {}, [], "", "1", NaN, Infinity]) {
        if (name === "lift" && wrong === "1") continue; // a name like any other
        assertEquals(one(code, { ...values, [name]: wrong }), null, `${code}.${name} = ${wrong}`);
      }
    }
  }
  // Names every object has are not codes or values.
  assertEquals(refused(request([{ code: "toString", values: {} }])), "bad_finding");
  assertEquals(one("goal_held", { constructor: 1 }), null);
});

Deno.test("the limits of every value", () => {
  const ok = (code: string, v: Record<string, unknown>) => one(code, { ...VALID[code], ...v }) !== null;
  const cases: [string, Record<string, unknown>, boolean][] = [
    ["goal_drifted", { gap: 0.01 }, true],
    ["goal_drifted", { gap: 0.004 }, false],
    ["goal_drifted", { gap: 0 }, false],
    ["goal_drifted", { gap: -1 }, false],
    ["goal_drifted", { gap: 500 }, true],
    ["goal_drifted", { gap: 500.01 }, false],
    ["logging_good", { good_days: 28 }, true],
    ["logging_good", { good_days: 29 }, false],
    ["logging_good", { good_days: 1.5 }, false],
    ["logging_good", { good_days: -1 }, false],
    ["logging_good", { good_days: 0, window_days: 0 }, false],
    ["logging_good", { window_days: 366 }, true],
    ["logging_good", { window_days: 367 }, false],
    ["usual_sleep", { minutes: 1440 }, true],
    ["usual_sleep", { minutes: 1441 }, false],
    ["usual_sleep", { minutes: 0 }, false],
    ["usual_sleep", { nights: 367 }, false],
    ["usual_steps", { steps: 100000 }, true],
    ["usual_steps", { steps: 100001 }, false],
    ["usual_steps", { days: 367 }, false],
    ["protein_short", { slot: "snacks" }, false],
    ["training_days", { days: [1, 2, 3, 4, 5, 6, 7] }, true],
    ["training_days", { days: [0] }, false],
    ["training_days", { days: [8] }, false],
    ["training_days", { days: [1, 1] }, false],
    ["training_days", { days: [1, "2"] }, false],
    ["goal_on_track", { date: "2026-12-22" }, true],
    ["goal_on_track", { date: "2026-12-21" }, false],
    ["goal_on_track", { date: "2028-01-28" }, true],
    ["goal_on_track", { date: "2028-01-29" }, false],
    ["goal_on_track", { date: "2027-02-30" }, false],
    ["goal_on_track", { date: "2027-13-01" }, false],
    ["goal_on_track", { date: "2027-3-1" }, false],
    ["lift_steady", { to: { kg: 40, reps: 0 } }, true],
    ["lift_steady", { to: { kg: 40, reps: 1000 } }, true],
    ["lift_steady", { to: { kg: 40, reps: 1001 } }, false],
    ["lift_steady", { to: { kg: 0, reps: 5 } }, false],
    ["lift_steady", { to: { kg: 40 } }, false],
    ["lift_steady", { to: { kg: 40, reps: 5, x: 1 } }, false],
    // The opposite of the code: less in both.
    ["lift_up", { to: { kg: 59, reps: 7 } }, false],
    ["lift_up", { to: { kg: 59, reps: 12 } }, true],
    ["lift_up", { to: { kg: 60, reps: 7 } }, true],
    ["lift_down", { to: { kg: 101, reps: 6 } }, false],
    ["lift_down", { to: { kg: 101, reps: 5 } }, true],
  ];
  for (const [code, v, want] of cases) assertEquals(ok(code, v), want, `${code} ${JSON.stringify(v)}`);
});

Deno.test("values are stored in one form: two decimals, days in order, a name without line breaks or braces", () => {
  assertEquals(one("weight_down", { per_week: 0.3251 }), { per_week: 0.33 });
  assertEquals(one("training_days", { days: [5, 1, 3] }), { days: [1, 3, 5] });
  const lift = (name: string) => one("lift_steady", { ...VALID.lift_steady, lift: name })?.lift ?? null;
  assertEquals(lift("Bench\n{{to}}  Press "), "Bench to Press");
  assertEquals(lift("x".repeat(80)), "x".repeat(60));
  assertEquals(lift(" {} "), null);
});

Deno.test("one finding of a group, three lifts, no lift twice: the first ones stay", () => {
  const lift = (name: string, code = "lift_steady") => ({ code, values: { ...VALID[code], lift: name } });
  let r = parsed([
    { code: "goal_on_track", values: VALID.goal_on_track },
    { code: "goal_behind", values: VALID.goal_behind },
    { code: "protein_even", values: {} },
  ]);
  assertEquals(r.findings.map((f: Finding) => f.code), ["goal_on_track", "protein_even"]);
  assertEquals(r.dropped, { bad_value: 0, same_group: 1, too_many_lifts: 0 });
  r = parsed([lift("A"), lift("a", "lift_up"), lift("B"), lift("C"), lift("D"), lift("B")]);
  assertEquals(r.findings.map((f: Finding) => f.values.lift), ["A", "B", "C"]);
  assertEquals(r.dropped, { bad_value: 0, same_group: 2, too_many_lifts: 1 });
  // A finding left out for its value does not take the place of its group.
  r = parsed([{ code: "goal_behind", values: { date: "x" } }, { code: "goal_on_track", values: {} }]);
  assertEquals(r.findings.map((f: Finding) => f.code), ["goal_on_track"]);
});

Deno.test("a wrong structure is refused", () => {
  const f = { code: "goal_held", values: {} };
  assertEquals(refused(request([f])), "accepted");
  for (const body of [null, [], "x", {}, { contract_version: 1, findings: [f] }, request([f], { more: 1 })]) {
    assertEquals(refused(body), "bad_request");
  }
  for (const v of [0, 2, "1", null]) assertEquals(refused(request([f], { contract_version: v })), "unsupported_version");
  for (const findings of [null, {}, "x"]) assertEquals(refused(request(findings)), "bad_request");
  assertEquals(refused(request([])), "no_findings");
  for (const bad of [null, "x", { code: "goal_held" }, { ...f, kind: "win" }, { code: "nope", values: {} }, { code: 1, values: {} }]) {
    assertEquals(refused(request([f, bad])), "bad_finding");
  }
  assertEquals(refused(request(Array(MAX_FINDINGS).fill(f))), "accepted");
  assertEquals(refused(request(Array(MAX_FINDINGS + 1).fill(f))), "bad_request");
});

Deno.test("safety flags: a closed list, each once", () => {
  const f = [{ code: "goal_held", values: {} }];
  for (const flag of SAFETY_FLAGS) {
    const r = parseRequest(request(f, { safety_flags: [flag] }), TODAY);
    assert(r.ok);
    assertEquals(r.flags, [flag]);
  }
  for (const flags of [null, {}, "minor", ["nope"], ["minor", "minor"], [1]]) {
    assertEquals(refused(request(f, { safety_flags: flags })), "bad_request");
  }
});

const NUMBERS =
    /\d|\b(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|twenty|thirty|hundred|once|twice|double|half|percent|dozen|couple|none|zero|third|quarter)\b/i;
const SENSITIVE = /\b(weight|weigh|heavier|kilos?|kg|fat|slim|lose|goals?|target|calories?|kcal|diet|deficit|eat|eating)\b/i;
const places = (text: string) => [...text.matchAll(/\{\{(\w+)\}\}/g)].map((m) => m[1]);

/** What every sentence of ours is held to. */
function plain(text: string, code: string, mayBeSensitive: boolean) {
  const bare = text.replace(/\{\{\w+\}\}/g, "X");
  assertMatch(bare, /^[A-Za-z][A-Za-z ,.:]*\.$/, code);
  assert(!NUMBERS.test(bare), `${code}: a number in "${text}"`);
  if (!mayBeSensitive) assert(!SENSITIVE.test(bare), `${code}: "${text}"`);
}

Deno.test("our sentences: placeholders are values of their code, no number, and no weight or goal talk elsewhere", () => {
  for (const [code, spec] of Object.entries(CATALOGUE)) {
    const names = Object.keys(spec.values);
    const optional = names.filter((n) => "optional" in spec.values[n]);
    for (const words of [spec, spec.other]) {
      assertEquals(words.text_without !== undefined, optional.length > 0, code);
      assertEquals(words.next !== undefined, spec.next !== undefined, `${code}: a next step in both or in none`);
      for (const text of [words.text, words.text_without, words.next]) {
        if (text === undefined) continue;
        for (const name of places(text)) assert(names.includes(name), `${code}: ${name}`);
        plain(text, code, spec.group === "goal" || spec.group === "weight");
      }
      assertEquals(places(words.text).sort(), [...names].sort(), `${code} says all`);
      for (const text of [words.text_without, words.next]) {
        for (const name of optional) assert(!text?.includes(`{{${name}}}`), `${code}: optional ${name}`);
      }
    }
  }
  for (const [code, text] of Object.entries(SINCE)) plain(text, code, false);
  assertEquals(Object.fromEntries(Object.entries(SINCE).map(([code, text]) => [code, places(text)])), {
    since_lift: ["lift", "before", "now"],
    since_protein_enough: [],
    since_protein_short: [],
    since_logging: ["before_days", "window_days", "good_days"],
  });
});

Deno.test("no two codes share a sentence, and none says the same in its other words", () => {
  const texts = [...Object.values(CATALOGUE).flatMap((s) => [s.text, s.text_without, s.other.text, s.other.text_without]).filter(Boolean), ...Object.values(SINCE)];
  assertEquals(new Set(texts).size, texts.length);
  for (const [code, { next, other }] of Object.entries(CATALOGUE)) assert(next === undefined || next !== other.next, code);
});

Deno.test("a line about an earlier review is nothing the app may send", () => {
  for (const code of Object.keys(SINCE)) assertEquals(refused(request([{ code, values: {} }])), "bad_finding");
});

Deno.test("the shared fixture is this catalogue (RECORD_PROGRESS_REVIEW_CONTRACT=1 writes it)", async () => {
  const text = JSON.stringify({ contract_version: CONTRACT_VERSION, safety_flags: SAFETY_FLAGS, codes: CATALOGUE, since: SINCE, since_min_days: SINCE_MIN_DAYS }, null, 2) + "\n";
  if (Deno.env.get("RECORD_PROGRESS_REVIEW_CONTRACT") === "1") await Deno.writeTextFile(FIXTURE, text);
  assertEquals(JSON.parse(await Deno.readTextFile(FIXTURE)), JSON.parse(text));
});

Deno.test("what is asked for: one of four, and one that only looks carries no finding", () => {
  const f = { code: "protein_even", values: {} };
  for (const ask of ["review", "free_review"]) {
    assertEquals(refused(request([f], { ask })), "accepted");
    assertEquals(refused(request([], { ask })), "no_findings");
  }
  for (const ask of ["status", "list"]) {
    assertEquals(refused(request([], { ask })), "accepted");
    assertEquals(refused(request([f], { ask })), "bad_request");
  }
  for (const ask of [undefined, null, "Status", "all", ""]) assertEquals(refused(request([f], { ask })), "bad_request");
  for (const for_user of [undefined, null, 7]) assertEquals(refused(request([f], { for_user })), "bad_request");
  const r = parseRequest(request([], { ask: "status", for_user: "me" }), TODAY);
  assertEquals(r.ok && [r.ask, r.forUser], ["status", "me"]);
});
