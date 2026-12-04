// deno-lint-ignore-file no-explicit-any
// getFormCues must never answer from a retired exercise_library row
// (is_active = false) — OI-438 / OI-469, diagnose 2026-11-13-getformcues-inactive-rows.
//
// Retired rows are hidden, never deleted (workout_logs / template_exercises hold
// FKs to them), so the READER has to skip them on BOTH stages (exact, alias; OI-538 Landing 4e-iii removed the
// partial stage the app never had: the app finds a row by its name or an alias only, getByExactName). Every fixture lists
// the RETIRED row FIRST: an unfiltered `limit(1)` returns it, so a missing filter
// shows up as the retired row's cues. The two rows' cues differ so the result names
// its source row.
import { assert, assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { EMPTY_CUES_HINT, getFormCuesTool, NOT_FOUND_HINT } from "../exercise/getFormCues.ts";
import { fakeSb, type FakeCall } from "./fake_sb.ts";
import type { ToolContext } from "../types.ts";

/**
 * fake_sb has no maybeSingle; this LOCAL wrapper adds it (pattern: getPromotionStatus_test.ts).
 * It also gives `.neq("name_aliases", "{}")` its PostgREST meaning (keep only rows with a
 * non-empty array): fake_sb's own `neq` is `v !== val` and would keep every row. The base
 * `.neq` is still called, so the recorded filter list shows the call (T8).
 */
function withMaybeSingle(base: { from(t: string): any }): any {
  return {
    from(t: string) {
      const b = base.from(t);
      let aliasedOnly = false;
      const origNeq = b.neq;
      b.neq = (col: string, val: unknown) => {
        if (col === "name_aliases" && val === "{}") aliasedOnly = true;
        return origNeq(col, val);
      };
      const origThen = b.then;
      b.then = (resolve: (r: any) => void, reject?: (e: unknown) => void) =>
        origThen((r: { data: any[] }) => {
          if (!aliasedOnly) return resolve(r);
          return resolve({
            ...r,
            data: r.data.filter((x: any) => Array.isArray(x.name_aliases) && x.name_aliases.length > 0),
          });
        }, reject);
      b.maybeSingle = () =>
        b.then((r: { data: any[] }) => ({ data: r.data?.[0] ?? null, error: null }));
      return b;
    },
  };
}

function row(name: string, is_active: boolean, cue: string, name_aliases?: string[] | null) {
  return {
    name,
    name_aliases: name_aliases ?? null,
    is_active,
    coaching_cues: [cue],
    common_mistakes: [],
    instructions: null,
    primary_muscles: [],
    secondary_muscles: [],
    difficulty_level: null,
    logging_type: null,
  };
}

function run(rows: any[], exercise_name: string) {
  const { sb, calls } = fakeSb({ exercise_library: rows });
  const ctx = { userId: "u1", isPro: false, sb: withMaybeSingle(sb as any), requestId: "t" } as ToolContext;
  return getFormCuesTool.handler!(ctx, { exercise_name }).then((result) => ({ result, calls }));
}

Deno.test("getFormCues — exact name with a retired twin returns the ACTIVE row", async () => {
  const { result } = await run(
    [row("Sissy Squat", false, "RETIRED"), row("Sissy Squat", true, "ACTIVE")],
    "Sissy Squat",
  );
  assertEquals(result.found, true);
  assertEquals(result.matched_via, "exact");
  assertEquals(result.coaching_cues, ["ACTIVE"]);
});

Deno.test("getFormCues — a retired-only name is not found on either stage", async () => {
  const { result } = await run([row("Pigeon Pose", false, "RETIRED")], "Pigeon Pose");
  assertEquals(result.found, false);
});

Deno.test("getFormCues — a retired exact name is not found, even when a live name contains it (4e-iii: no partial stage)", async () => {
  const { result } = await run(
    [row("Lat Stretch", false, "RETIRED"), row("Kneeling Lat Stretch", true, "ACTIVE")],
    "Lat Stretch",
  );
  assertEquals(result.found, false);
  assertEquals(result.hint, NOT_FOUND_HINT);
});

Deno.test("getFormCues — no match at all is not found", async () => {
  const { result } = await run([row("Sissy Squat", true, "ACTIVE")], "Zzz Nothing");
  assertEquals(result.found, false);
});

Deno.test("getFormCues — every exercise_library read carries the is_active filter (2 reads on a miss: exact + alias)", async () => {
  // No exact row and no alias, so both reads are recorded and nothing else is read (4e-iii: no partial stage).
  const { calls } = await run([row("Stretch Test Beta", true, "ACTIVE")], "Stretch Test");
  const reads = calls.filter((c: FakeCall) => c.table === "exercise_library");
  assertEquals(reads.length, 2);
  for (const c of reads) {
    assert(
      c.filters.some(([op, col, val]) => op === "eq" && col === "is_active" && val === true),
      `a getFormCues read lacks eq is_active true: ${JSON.stringify(c.filters)}`,
    );
  }
});

// ---- OI-507 follow-ups (diagnose 2026-11-23-getformcues-lookup-followups) ----

function ilikeValues(calls: FakeCall[]): string[] {
  return calls
    .filter((c) => c.table === "exercise_library")
    .flatMap((c) => c.filters.filter(([op, col]) => op === "ilike" && col === "name").map(([, , v]) => String(v)));
}

Deno.test("T1 getFormCues — an alias match (Quad Stretch); a name that merely contains the query is not a match", async () => {
  const { result } = await run(
    [
      row("Banded Quad Stretch", true, "BANDED"),
      row("Standing Quad Stretch", true, "STANDING", ["Quad Stretch"]),
    ],
    "Quad Stretch",
  );
  assertEquals(result.found, true);
  assertEquals(result.matched_via, "alias");
  assertEquals(result.exercise_name, "Standing Quad Stretch");
  assertEquals(result.coaching_cues, ["STANDING"]);
});

Deno.test("T2 getFormCues — a query only contained in names is not found (the app has no partial match; 4e-iii)", async () => {
  const { result } = await run(
    [row("Goblet Squat", true, "G"), row("Squat Jump", true, "J"), row("Front Squat", true, "F")],
    "squat",
  );
  assertEquals(result.found, false);
  assertEquals(result.hint, NOT_FOUND_HINT);
});

Deno.test("T3 getFormCues — wildcards are escaped on the exact stage, the one ilike read", async () => {
  const cases: Array<[string, string]> = [
    ["50%", "50\\%"],
    ["a_b", "a\\_b"],
    ["x\\y", "x\\\\y"],
    ["a*bc", "abc"],
  ];
  for (const [input, escaped] of cases) {
    const { calls } = await run([row("Zzz Unrelated", true, "U")], input);
    assertEquals(ilikeValues(calls), [escaped], `query ${input}`);
  }
});

Deno.test("T3 getFormCues — a 1-character % is not found; only-* is the required-name error", async () => {
  const rows = [row("Zzz Unrelated", true, "U")];
  const pct = await run(rows, "%");
  assertEquals(pct.result.found, false);
  assertEquals(ilikeValues(pct.calls), ["\\%"]);
  const star = await run(rows, "***");
  assertEquals(star.result.found, false);
  assertEquals(star.result.error, "exercise_name is required");
  // the * is stripped before the exact stage
  const short = await run(rows, "a*b");
  assertEquals(ilikeValues(short.calls), ["ab"]);
});

Deno.test("T4 getFormCues — alias lookup: case-insensitive, padded names, null and [] tolerated, retired skipped", async () => {
  const rows = [
    row("Retired Calf Raise", false, "RETIRED", ["Donkey Calf Raise"]),
    row("Plain Row", true, "P", null),
    row("Empty Alias Row", true, "E", []),
    row("Bodyweight Standing Calf Raise", true, "CALF", ["  Donkey Calf Raise "]),
  ];
  for (const q of ["donkey calf raise", "  Donkey Calf Raise "]) {
    const { result } = await run(rows, q);
    assertEquals(result.matched_via, "alias", q);
    assertEquals(result.exercise_name, "Bodyweight Standing Calf Raise");
  }
  const blank = await run(rows, "   ");
  assertEquals(blank.result.error, "exercise_name is required");
});

/** An sb whose alias read (the one with `.neq("name_aliases", ...)`) answers `{error}` or throws at `.neq`. */
function failingAliasSb(rows: any[], mode: "error" | "throw"): any {
  const { sb } = fakeSb({ exercise_library: rows });
  const wrapped = withMaybeSingle(sb as any);
  return {
    from(t: string) {
      const b = wrapped.from(t);
      const origNeq = b.neq;
      b.neq = (c: string, v: unknown) => {
        if (c === "name_aliases") {
          if (mode === "throw") throw new Error("socket closed");
          const e: any = { then: (res: any) => Promise.resolve({ data: null, error: { message: "boom" } }).then(res) };
          for (const k of ["eq", "neq", "order", "limit", "select"]) e[k] = () => e;
          return e;
        }
        return origNeq(c, v);
      };
      return b;
    },
  };
}

Deno.test("T4 getFormCues — a capped or failed alias read THROWS (4e-iii: never the no-saved-cues hint for a name a row may carry)", async () => {
  // 200 aliased rows: the alias read is capped. "Alias 5" IS one of the aliases, so answering "not found" would be
  // false; the tool throws and the tool loop answers execution_failed. The extra row sorts LAST ("Zz"): fake_sb
  // slices to the limit before the wrapper filters, so the first 200 by name are the aliased rows.
  const many = Array.from({ length: 200 }, (_, i) => row(`Aliased ${String(i).padStart(3, "0")}`, true, "A", [`Alias ${i}`]));
  await assertRejects(() => run([...many, row("Zz Alias 5 Target", true, "T")], "Alias 5"), Error, "200-row cap");

  const ctx = { userId: "u1", isPro: false, sb: failingAliasSb([row("Some Row", true, "T")], "error"), requestId: "t" } as ToolContext;
  await assertRejects(() => getFormCuesTool.handler!(ctx, { exercise_name: "Some Miss" }), Error, "boom");
});

Deno.test("T5 getFormCues — an exact hit never reads the alias stage, so a broken alias read cannot fail it", async () => {
  const ctx = { userId: "u1", isPro: false, sb: failingAliasSb([row("Rdl Test", true, "R")], "error"), requestId: "t" } as ToolContext;
  const result = await getFormCuesTool.handler!(ctx, { exercise_name: "rdl test" });
  assertEquals(result.matched_via, "exact");
  assertEquals(result.coaching_cues, ["R"]);
});

Deno.test("T6 getFormCues — not found carries the general-cues hint; found carries none", async () => {
  const miss = await run([row("Sissy Squat", true, "S")], "Zzz Nothing");
  assertEquals(miss.result.found, false);
  assert(miss.result.hint?.includes("general"), "hint names general knowledge");
  assert(miss.result.hint?.includes("same short style"), "hint names the library style");
  const hit = await run([row("Sissy Squat", true, "S")], "Sissy Squat");
  assertEquals(hit.result.hint, undefined);
});

Deno.test("T7 getFormCues — ordering per stage (pins fake_sb's code-unit order, not Postgres collation)", async () => {
  // exact: two case variants listed in the wrong order
  const exact = await run([row("Row", true, "MIXED"), row("ROW", true, "UPPER")], "row");
  assertEquals(exact.result.exercise_name, "ROW"); // "R","O","W" < "R","o","w" in code units
  // alias: two rows sharing one alias, listed in the wrong order
  const alias = await run(
    [row("Zeta Press", true, "Z", ["Shared Name"]), row("Alpha Press", true, "A", ["Shared Name"])],
    "Shared Name",
  );
  assertEquals(alias.result.exercise_name, "Alpha Press");
});

Deno.test("T8 getFormCues — the alias read carries neq name_aliases {} and eq is_active true", async () => {
  const { calls } = await run([row("Zzz Unrelated", true, "U")], "Nothing Here");
  const aliasRead = calls.find((c) => c.filters.some(([op, col]) => op === "neq" && col === "name_aliases"));
  assert(aliasRead, "no alias read recorded");
  assert(aliasRead!.filters.some(([op, col, v]) => op === "neq" && col === "name_aliases" && v === "{}"));
  assert(aliasRead!.filters.some(([op, col, v]) => op === "eq" && col === "is_active" && v === true));
});

Deno.test("T9 getFormCues — the tool description: name the matched exercise on an alias match; a null breathing / warm-up is none", () => {
  const d = getFormCuesTool.description;
  assert(d.includes("When matched_via is 'alias', tell the user which exercise's cues you are giving (exercise_name)."));
  assert(d.includes("When breathing_cue or warmup_protocol is null, none is saved: do not invent one."));
  assert(!d.includes("partial"), "the description still names the removed partial stage");
});

// ---- B-pass triage (2026-11-24): a tie on name, an alias read that THROWS, an oversized name ----

Deno.test("T10 getFormCues — two active rows with the same name: the lower id wins on both stages", async () => {
  // Both rows listed higher-id first, so an unordered read returns the wrong one.
  const hi = (name: string, cue: string, aliases?: string[]) => ({ ...row(name, true, cue, aliases), id: "b-high" });
  const lo = (name: string, cue: string, aliases?: string[]) => ({ ...row(name, true, cue, aliases), id: "a-low" });
  const exact = await run([hi("Twin Row", "HIGH"), lo("Twin Row", "LOW")], "twin row");
  assertEquals(exact.result.coaching_cues, ["LOW"]);
  const alias = await run([hi("Twin Press", "HIGH", ["Shared Twin"]), lo("Twin Press", "LOW", ["Shared Twin"])], "Shared Twin");
  assertEquals(alias.result.matched_via, "alias");
  assertEquals(alias.result.coaching_cues, ["LOW"]);
});

Deno.test("T11 getFormCues — an alias read that THROWS makes the tool throw (4e-iii: no fail-open catch)", async () => {
  const ctx = { userId: "u1", isPro: false, sb: failingAliasSb([row("Some Row", true, "T")], "throw"), requestId: "t" } as ToolContext;
  await assertRejects(() => getFormCuesTool.handler!(ctx, { exercise_name: "Some Miss" }), Error, "socket closed");
});

Deno.test("T12 getFormCues — exercise_name over 200 characters is refused by the schema; 200 is accepted", () => {
  assertEquals(getFormCuesTool.schema.safeParse({ exercise_name: "x".repeat(201) }).success, false);
  assertEquals(getFormCuesTool.schema.safeParse({ exercise_name: "x".repeat(200) }).success, true);
});

// ---- OI-538 Landing 4e-iii: the four coaching fields through the app's parser (`_shared/exercise_cues.ts`) ----

function fullRow(name: string, fields: Record<string, unknown>, name_aliases?: string[]) {
  return { ...row(name, true, "x", name_aliases), coaching_cues: [], ...fields };
}

Deno.test("T13 getFormCues — cues split on ';' and trimmed, mistakes trimmed and never split, blanks dropped", async () => {
  const { result } = await run(
    [fullRow("Goblet Squat", {
      coaching_cues: ["Brace core; Chest up", "  Sit between the heels ", ""],
      common_mistakes: ["Heels lifting; knees caving", "  "],
    })],
    "Goblet Squat",
  );
  assertEquals(result.coaching_cues, ["Brace core", "Chest up", "Sit between the heels"]);
  assertEquals(result.common_mistakes, ["Heels lifting; knees caving"]);
});

Deno.test("T14 getFormCues — breathing cue and warm-up are returned as the app shows them", async () => {
  const kept = await run(
    [fullRow("Goblet Squat", { coaching_cues: ["Brace"], breathing_cue: " Inhale down; exhale up ", warmup_protocol: " 2 light sets " })],
    "Goblet Squat",
  );
  assertEquals(kept.result.breathing_cue, "Inhale down; exhale up");
  assertEquals(kept.result.warmup_protocol, "2 light sets");
  const dropped = await run(
    [fullRow("Goblet Squat", { coaching_cues: ["Brace"], breathing_cue: "5", warmup_protocol: "" })],
    "Goblet Squat",
  );
  assertEquals(dropped.result.breathing_cue, null); // a bare number is a column shift: the app shows none
  assertEquals(dropped.result.warmup_protocol, null);
  const absent = await run([row("Goblet Squat", true, "Brace")], "Goblet Squat"); // keys missing = null
  assertEquals(absent.result.breathing_cue, null);
  assertEquals(absent.result.warmup_protocol, null);
});

Deno.test("T15 getFormCues — an alias match parses its row the same way", async () => {
  const { result } = await run(
    [fullRow("Bodyweight Standing Calf Raise", { coaching_cues: ["Pause; squeeze"], breathing_cue: "12" }, ["Donkey Calf Raise"])],
    "donkey calf raise",
  );
  assertEquals(result.matched_via, "alias");
  assertEquals(result.coaching_cues, ["Pause", "squeeze"]);
  assertEquals(result.breathing_cue, null);
});

Deno.test("T16 getFormCues — a row with nothing the app would show is found, with the general-cues hint", async () => {
  const { result } = await run(
    [fullRow("Bare Row", { coaching_cues: [" ; "], common_mistakes: [""], breathing_cue: "3", warmup_protocol: " " })],
    "Bare Row",
  );
  assertEquals(result.found, true);
  assertEquals(result.coaching_cues, []);
  assertEquals(result.hint, EMPTY_CUES_HINT);
  assert(EMPTY_CUES_HINT.includes("general knowledge"));
});

Deno.test("T18 getFormCues — the query and the aliases are trimmed with Dart's trim (U+0085 too), as getByExactName (R2A-F1)", async () => {
  const nel = String.fromCharCode(0x85);
  const exact = await run([row("Goblet Squat", true, "G")], `${nel}Goblet Squat${nel}`);
  assertEquals(exact.result.matched_via, "exact");
  const alias = await run([row("Bodyweight Standing Calf Raise", true, "C", [`${nel}Donkey Calf Raise${nel}`])], "donkey calf raise");
  assertEquals(alias.result.matched_via, "alias");
});

Deno.test("T17 getFormCues — both reads select breathing_cue and warmup_protocol", async () => {
  const { sb } = fakeSb({ exercise_library: [row("Some Row", true, "S")] });
  const wrapped = withMaybeSingle(sb as any);
  const selected: string[] = [];
  const recording = {
    from(t: string) {
      const b = wrapped.from(t);
      const origSelect = b.select;
      b.select = (cols: string, ...rest: unknown[]) => {
        selected.push(cols);
        return origSelect(cols, ...rest);
      };
      return b;
    },
  };
  const ctx = { userId: "u1", isPro: false, sb: recording, requestId: "t" } as ToolContext;
  await getFormCuesTool.handler!(ctx, { exercise_name: "A Miss" }); // a miss reaches both reads
  assertEquals(selected.length, 2);
  for (const cols of selected) {
    const names = cols.split(",").map((c) => c.trim());
    assert(names.includes("breathing_cue") && names.includes("warmup_protocol"), `columns not selected: ${cols}`);
  }
});
