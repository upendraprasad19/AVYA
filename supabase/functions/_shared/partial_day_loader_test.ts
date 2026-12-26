// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  defaultComputeUser,
  loadPartialDays,
  type LoaderDeps,
  realLoaderDeps,
} from "./partial_day_loader.ts";
import { workoutLogIdForDate } from "./uuid_v5.ts";

const TODAY = "2026-11-10";
const YESTERDAY = "2026-11-09";
const TOMORROW = "2026-11-11";
/** TODAY (a Tuesday) belongs to the IST week starting Monday 2026-11-09. */
const MONDAY = "2026-11-09";

interface Recorded {
  table: string;
  select: string;
  filters: Array<[string, string, unknown]>;
}

/**
 * Loader-local RECORDING fake: records, per query, the select string and every
 * filter argument, AND applies eq / in / is / gte / lte to its seeded rows (so
 * a removed filter changes the output as well as the recording). `throwOn`
 * makes a table's reads throw. Unless a test seeds `user_workout_plan` itself, each user with a seeded week row gets a
 * plan row whose `weeks` lists exactly the weeks seeded for that user (the state the push leaves), so a test about
 * something else is not also a test of the manifest.
 */
function recordingFake(
  tables: Record<string, any[]>,
  opts: { throwOn?: string } = {},
) {
  if (tables.user_workout_plan === undefined) {
    const weeksByUser = new Map<string, string[]>();
    for (const r of tables.user_schedule_weeks ?? []) {
      if (typeof r.user_id !== "string" || typeof r.week_start !== "string") continue;
      const w = weeksByUser.get(r.user_id) ?? [];
      if (!w.includes(r.week_start)) w.push(r.week_start);
      weeksByUser.set(r.user_id, w);
    }
    tables = {
      ...tables,
      user_workout_plan: [...weeksByUser].map(([user_id, weeks]) => ({ user_id, weeks: weeks.sort() })),
    };
  }
  const queries: Recorded[] = [];
  const client = {
    from(table: string) {
      const rec: Recorded = { table, select: "", filters: [] };
      queries.push(rec);
      let rangeFrom = 0;
      let rangeTo = Number.MAX_SAFE_INTEGER;
      const b: any = {};
      b.select = (c: string) => {
        rec.select = c;
        return b;
      };
      for (const op of ["eq", "in", "is", "gte", "lte"]) {
        b[op] = (col: string, val: unknown) => {
          rec.filters.push([op, col, val]);
          return b;
        };
      }
      b.order = () => b;
      b.range = (f: number, t: number) => {
        rangeFrom = f;
        rangeTo = t;
        return b;
      };
      b.then = (resolve: (r: unknown) => void, reject?: (e: unknown) => void) => {
        if (opts.throwOn === table) {
          return Promise.resolve({ data: null, error: { message: "boom" } }).then(resolve, reject);
        }
        const rows = (tables[table] ?? []).filter((r) =>
          rec.filters.every(([op, col, val]) => {
            const v = r[col];
            if (op === "eq") return v === val;
            if (op === "in") return (val as unknown[]).includes(v);
            if (op === "is") return val === null ? v === null || v === undefined : v === val;
            if (op === "gte") return String(v) >= String(val);
            return String(v) <= String(val);
          })
        );
        const page = rows.slice(rangeFrom, Math.min(rangeTo + 1, rangeFrom + 1000));
        return Promise.resolve({ data: page, error: null }).then(resolve, reject);
      };
      return b;
    },
  };
  return { sb: client, queries };
}

const plan = (over: Record<string, unknown> = {}) => ({
  workout_name: "Push Day",
  type: "strength",
  status: "planned",
  exercises: [
    { exercise_name: "Bench Press" },
    { exercise_name: "Overhead Press" },
    { exercise_name: "Triceps Pushdown" },
  ],
  ...over,
});

async function wle(userId: string, name: string, id: number, over: Record<string, unknown> = {}) {
  return {
    id,
    user_id: userId,
    workout_log_id: await workoutLogIdForDate(TODAY),
    exercise_id: name,
    exercise_name: name,
    deleted_at: null,
    ...over,
  };
}

/** Capture console.log / console.error for a block. */
async function captureConsole<T>(fn: () => Promise<T>): Promise<{ out: T; logs: string[]; errors: string[] }> {
  const logs: string[] = [];
  const errors: string[] = [];
  const log = console.log;
  const err = console.error;
  console.log = (...a: unknown[]) => void logs.push(a.join(" "));
  console.error = (...a: unknown[]) => void errors.push(a.join(" "));
  try {
    return { out: await fn(), logs, errors };
  } finally {
    console.log = log;
    console.error = err;
  }
}

async function withEnv<T>(name: string, value: string | undefined, fn: () => Promise<T>): Promise<T> {
  const prev = Deno.env.get(name);
  if (value === undefined) Deno.env.delete(name);
  else Deno.env.set(name, value);
  try {
    return await fn();
  } finally {
    if (prev === undefined) Deno.env.delete(name);
    else Deno.env.set(name, prev);
  }
}

Deno.test("loader: one week-row read and one wle read per chunk, both user-scoped; wle read has the tombstone filter and today's v5 id", async () => {
  const todayId = await workoutLogIdForDate(TODAY);
  const { sb, queries } = recordingFake({
    user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals(out.get("u1"), { planned: 3, logged: 1, left: 2, workoutName: "Push Day" });
  // fetchAllPages reads until an EMPTY page, so each logical read is 2 requests:
  // what matters is that every request is for the ONE chunk (no second chunk).
  assertEquals(
    new Set(queries.map((q) => q.table)),
    new Set(["user_schedule_weeks", "user_workout_plan", "workout_log_exercises"]),
  );
  assertEquals(
    new Set(queries.map((q) => JSON.stringify(q.filters.find((f) => f[0] === "in")![2]))).size,
    1,
  );
  const planQ = queries.find((q) => q.table === "user_schedule_weeks")!;
  const wleQ = queries.find((q) => q.table === "workout_log_exercises")!;
  assertEquals(planQ.filters.find((f) => f[0] === "in")?.slice(1), ["user_id", ["u1"]]);
  assertEquals(wleQ.filters.find((f) => f[0] === "in")?.slice(1), ["user_id", ["u1"]]);
  assertEquals(wleQ.filters.find((f) => f[0] === "is"), ["is", "deleted_at", null]);
  assertEquals(wleQ.filters.find((f) => f[0] === "eq"), ["eq", "workout_log_id", todayId]);
});

Deno.test("loader: >100 users are chunked; EVERY recorded query carries .in(user_id, exactly that chunk) (M17, M31)", async () => {
  const ids = Array.from({ length: 230 }, (_, i) => `u${i}`);
  const { sb, queries } = recordingFake({ user_schedule_weeks: [], workout_log_exercises: [] });
  await captureConsole(() => loadPartialDays(sb, ids, TODAY));
  const planQs = queries.filter((q) => q.table === "user_schedule_weeks");
  const wleQs = queries.filter((q) => q.table === "workout_log_exercises");
  assert(planQs.length >= 3 && wleQs.length >= 3, "230 users = 3 chunks of 100");
  const expectedChunks = [ids.slice(0, 100), ids.slice(100, 200), ids.slice(200)];
  for (const qs of [planQs, wleQs]) {
    for (const q of qs) {
      const inF = q.filters.find((f) => f[0] === "in" && f[1] === "user_id");
      assert(inF, `${q.table} query lacks .in("user_id", chunk)`);
      assert(
        expectedChunks.some((c) => JSON.stringify(c) === JSON.stringify(inF![2])),
        `${q.table} .in(user_id) is not exactly one of the chunks`,
      );
    }
  }
});

Deno.test("loader: a non-requested user and a user outside the chunk never appear (rows under the SAME workout_log_id)", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [
      { week_start: MONDAY, user_id: "u1", today_row: plan() },
      { week_start: MONDAY, user_id: "stranger", today_row: plan() },
    ],
    workout_log_exercises: [await wle("u1", "Bench Press", 10), await wle("stranger", "Bench Press", 11)],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals([...out.keys()], ["u1"]);
});

Deno.test("loader: a tombstoned wle row never counts (M16)", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("u1", "Overhead Press", 11, { deleted_at: "2026-11-10T12:00:00Z" }),
    ],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals(out.get("u1")?.logged, 1);
  assertEquals(out.get("u1")?.left, 2);
});

Deno.test("loader: another day's wle rows never count (workout_log_id of today, M30)", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("u1", "Overhead Press", 11, { workout_log_id: await workoutLogIdForDate(YESTERDAY) }),
    ],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals(out.get("u1")?.logged, 1);
});

Deno.test("loader: exercise_id is the name when exercise_name is empty", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
    workout_log_exercises: [await wle("u1", "x", 10, { exercise_name: "", exercise_id: "Bench Press" })],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals(out.get("u1")?.logged, 1);
});

Deno.test("loader: per-user attribution (M48): distinct left/workoutName per user in ONE chunk; a user with no week row is absent", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [
      { week_start: MONDAY, user_id: "u1", today_row: plan({ workout_name: "Push Day" }) },
      {
        week_start: MONDAY,
        user_id: "u2",
        today_row: plan({
          workout_name: "Pull Day",
          exercises: [{ exercise_name: "Row" }, { exercise_name: "Curl" }],
        }),
      },
    ],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("u2", "Row", 11),
      await wle("u3", "Row", 12),
    ],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1", "u2", "u3"], TODAY));
  assertEquals(out.get("u1"), { planned: 3, logged: 1, left: 2, workoutName: "Push Day" });
  assertEquals(out.get("u2"), { planned: 2, logged: 1, left: 1, workoutName: "Pull Day" });
  assertEquals(out.has("u3"), false);
});

Deno.test("loader: the log line carries users / counted / null, right numbers", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [
      { week_start: MONDAY, user_id: "u1", today_row: plan() },
      { week_start: MONDAY, user_id: "u2", today_row: plan() },
    ],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  });
  const { logs } = await captureConsole(() => loadPartialDays(sb, ["u1", "u2", "u3"], TODAY));
  assert(logs.includes("[partial-day] users=3 counted=1 null=2"), logs.join("|"));
  assert(!logs.some((l) => l.includes("count-threw")));
});

Deno.test("loader: a malformed row for ONE user does not affect the others", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [
      { week_start: MONDAY, user_id: "u1", today_row: plan() },
      { week_start: MONDAY, user_id: "u2", today_row: plan({ exercises: "nope", status: 5 }) },
      { week_start: MONDAY, user_id: "u3", today_row: "{\"double\":\"encoded\"}" },
    ],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("u2", "Bench Press", 11),
      await wle("u3", "Bench Press", 12),
    ],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1", "u2", "u3"], TODAY));
  assertEquals([...out.keys()], ["u1"]);
});

Deno.test("loader: workout_name 42 and {} yield the 'your workout' fallback name (M42)", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [
      { week_start: MONDAY, user_id: "u1", today_row: plan({ workout_name: 42 }) },
      { week_start: MONDAY, user_id: "u2", today_row: plan({ workout_name: {} }) },
    ],
    workout_log_exercises: [await wle("u1", "Bench Press", 10), await wle("u2", "Bench Press", 11)],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1", "u2"], TODAY));
  assertEquals(out.get("u1")?.workoutName, "your workout");
  assertEquals(out.get("u2")?.workoutName, "your workout");
});

Deno.test("loader: an injected computeUser that throws for ONE user leaves the others intact and counts count-threw (M38)", async () => {
  const deps: LoaderDeps = {
    ...realLoaderDeps(),
    computeUser: (row, names) => {
      if ((row as any).__boom) throw new Error("x");
      return defaultComputeUser(row, names);
    },
  };
  const seeded = recordingFake({
    user_schedule_weeks: [
      { week_start: MONDAY, user_id: "u1", today_row: plan() },
      { week_start: MONDAY, user_id: "boom", today_row: { ...plan(), __boom: true } },
      { week_start: MONDAY, user_id: "u3", today_row: plan() },
    ],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("boom", "Bench Press", 11),
      await wle("u3", "Bench Press", 12),
    ],
  });
  const { out, logs } = await captureConsole(() => loadPartialDays(seeded.sb, ["u1", "boom", "u3"], TODAY, deps));
  assertEquals([...out.keys()].sort(), ["u1", "u3"]);
  assert(logs.includes("[partial-day] users=3 counted=2 null=1"), logs.join("|"));
  assert(logs.includes("[partial-day] count-threw=1"), logs.join("|"));
});

Deno.test("loader: a throwing read returns an empty map (no throw) and logs once without row data (M29)", async () => {
  for (const throwOn of ["user_schedule_weeks", "user_workout_plan", "workout_log_exercises"]) {
    const { sb } = recordingFake({
      user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
      workout_log_exercises: [await wle("u1", "Bench Press", 10)],
    }, { throwOn });
    const { out, errors } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
    assertEquals(out.size, 0, throwOn);
    assertEquals(errors.length, 1);
    assert(errors[0].startsWith("[partial-day] read failed:"));
    assert(!errors[0].includes("u1"));
  }
});

Deno.test("loader: a throw from workoutLogIdForDate and from the grouping step also yields an empty map, not a rejection (B4-F4)", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  });
  const idThrows: LoaderDeps = {
    ...realLoaderDeps(),
    workoutLogIdForDate: () => Promise.reject(new Error("no id")),
  };
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY, idThrows));
  assertEquals(out.size, 0);

  // Grouping step: a week row whose user_id getter throws.
  const poisoned = {
    week_start: MONDAY,
    get user_id(): string {
      throw new Error("poisoned row");
    },
    today_row: plan(),
  };
  // (user_workout_plan seeded empty so the fake's own plan-row synthesis never touches the poisoned getter)
  const { sb: sb2 } = recordingFake({ user_schedule_weeks: [poisoned], user_workout_plan: [], workout_log_exercises: [] });
  const { out: out2 } = await captureConsole(() => loadPartialDays(sb2, ["u1"], TODAY));
  assertEquals(out2.size, 0);
});

Deno.test("loader: the kill switch returns an empty map without any read (M27); TRUE and 1 do not switch it off", async () => {
  const seed = async () => ({
    user_schedule_weeks: [{ week_start: MONDAY, user_id: "u1", today_row: plan() }],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  });
  const on = recordingFake(await seed());
  const r1 = await withEnv("DISABLE_PARTIAL_DAY_REMINDER", "true", () => loadPartialDays(on.sb, ["u1"], TODAY));
  assertEquals(r1.size, 0);
  assertEquals(on.queries.length, 0);
  for (const v of ["TRUE", "1", "false", ""]) {
    const f = recordingFake(await seed());
    const r = await withEnv(
      "DISABLE_PARTIAL_DAY_REMINDER",
      v,
      () => captureConsole(() => loadPartialDays(f.sb, ["u1"], TODAY)),
    );
    assertEquals(r.out.size, 1, `value ${JSON.stringify(v)} must leave the loader ON`);
  }
});

Deno.test("loader: empty userIds returns an empty map with no read", async () => {
  const { sb, queries } = recordingFake({});
  const out = await loadPartialDays(sb, [], TODAY);
  assertEquals(out.size, 0);
  assertEquals(queries.length, 0);
});

// ── date key (A4-F1, M47) and the week row (OI-530; the only source since Landing C) ──

Deno.test("loader: the week-row select string contains schedule_<todayIST> exactly (M47)", async () => {
  const { sb, queries } = recordingFake({ user_schedule_weeks: [], workout_log_exercises: [] });
  await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  const sel = queries.find((q) => q.table === "user_schedule_weeks")!.select;
  assertEquals(sel, `user_id, week_start, today_row:days->schedule_${TODAY}`);
  assert(!sel.includes(`schedule_${YESTERDAY}`) && !sel.includes(`schedule_${TOMORROW}`), sel);
});

Deno.test("loader: the default deps are the default compute fn and the real v5 id", () => {
  const d = realLoaderDeps();
  assert(d.computeUser === defaultComputeUser);
  assert(d.workoutLogIdForDate === workoutLogIdForDate);
});

Deno.test("week rows: this week's row counts; no row for today, another week's row, or no row = not counted", async () => {
  const { sb, queries } = recordingFake({
    user_schedule_weeks: [
      { user_id: "u1", week_start: MONDAY, today_row: plan({ workout_name: "From week" }) },
      { user_id: "u2", week_start: MONDAY, today_row: null },
      { user_id: "u3", week_start: "2026-11-02", today_row: plan({ workout_name: "Old week" }) },
    ],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("u2", "Bench Press", 11),
      await wle("u3", "Bench Press", 12),
      await wle("u4", "Bench Press", 13),
    ],
  });
  const { out, logs } = await captureConsole(() => loadPartialDays(sb, ["u1", "u2", "u3", "u4"], TODAY));
  assertEquals([...out.keys()], ["u1"]);
  assertEquals(out.get("u1")?.workoutName, "From week");
  const weekQ = queries.find((q) => q.table === "user_schedule_weeks")!;
  assertEquals(weekQ.filters.find((f) => f[0] === "eq"), ["eq", "week_start", MONDAY]);
  assertEquals(weekQ.filters.find((f) => f[0] === "in")?.slice(1), ["user_id", ["u1", "u2", "u3", "u4"]]);
  assertEquals(logs[0], "[partial-day] week-rows users=1 unlisted=0");
  assert(logs.includes("[partial-day] users=4 counted=1 null=3"), logs.join("|"));
});

Deno.test("week rows: the loader never reads user_progress (the plan_json read is gone, Landing C)", async () => {
  const { sb, queries } = recordingFake({
    user_progress: [{ id: 1, user_id: "u1", today_row: plan({ workout_name: "Bundle" }) }],
    user_schedule_weeks: [],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  });
  const { out } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals(out.size, 0, "no week row = not counted, whatever the bundle holds");
  assert(!queries.some((q) => q.table === "user_progress"));
});

Deno.test("week rows on a Sunday and a Monday: the week_start filter is that day's own IST Monday", async () => {
  for (const [day, monday] of [["2026-11-15", "2026-11-09"], ["2026-11-16", "2026-11-16"]]) {
    const { sb, queries } = recordingFake({ user_schedule_weeks: [], workout_log_exercises: [] });
    await captureConsole(() => loadPartialDays(sb, ["u1"], day));
    const weekQ = queries.find((q) => q.table === "user_schedule_weeks")!;
    assertEquals(weekQ.filters.find((f) => f[0] === "eq"), ["eq", "week_start", monday], day);
  }
});

Deno.test("week rows: a stored PARTIAL_DAY_WEEK_ROWS value is inert (the env switch is gone)", async () => {
  for (const raw of ["false", "true", undefined]) {
    const { sb, queries } = recordingFake({
      user_schedule_weeks: [{ user_id: "u1", week_start: MONDAY, today_row: plan() }],
      workout_log_exercises: [await wle("u1", "Bench Press", 10)],
    });
    const { out } = await withEnv("PARTIAL_DAY_WEEK_ROWS", raw, () =>
      captureConsole(() => loadPartialDays(sb, ["u1"], TODAY)));
    assertEquals(out.size, 1, String(raw));
    assert(!queries.some((q) => q.table === "user_progress"), String(raw));
  }
});

Deno.test("week rows: a failed week read degrades to the empty map for everyone, one error line, no user id", async () => {
  const { sb } = recordingFake({
    user_schedule_weeks: [{ user_id: "u1", week_start: MONDAY, today_row: plan() }],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  }, { throwOn: "user_schedule_weeks" });
  const { out, errors } = await captureConsole(() => loadPartialDays(sb, ["u1"], TODAY));
  assertEquals(out.size, 0);
  assertEquals(errors.length, 1);
  assert(errors[0].startsWith("[partial-day] read failed:"), errors[0]);
  assert(!errors[0].includes("u1"));
});

Deno.test("manifest (B-pass seat B finding 1): a week row counts only when the user's plan row lists its Monday", async () => {
  const { sb, queries } = recordingFake({
    user_schedule_weeks: [
      { user_id: "u1", week_start: MONDAY, today_row: plan({ workout_name: "Listed" }) },
      { user_id: "u2", week_start: MONDAY, today_row: plan({ workout_name: "Left the manifest" }) },
      { user_id: "u3", week_start: MONDAY, today_row: plan({ workout_name: "No plan row" }) },
      { user_id: "u4", week_start: MONDAY, today_row: plan({ workout_name: "Malformed weeks" }) },
    ],
    user_workout_plan: [
      { user_id: "u1", weeks: ["2026-11-02", MONDAY] },
      { user_id: "u2", weeks: ["2026-11-02"] },
      { user_id: "u4", weeks: MONDAY },
    ],
    workout_log_exercises: [
      await wle("u1", "Bench Press", 10),
      await wle("u2", "Bench Press", 11),
      await wle("u3", "Bench Press", 12),
      await wle("u4", "Bench Press", 13),
    ],
  });
  const { out, logs } = await captureConsole(() => loadPartialDays(sb, ["u1", "u2", "u3", "u4"], TODAY));
  assertEquals([...out.keys()], ["u1"]);
  assertEquals(out.get("u1")?.workoutName, "Listed");
  assertEquals(logs[0], "[partial-day] week-rows users=1 unlisted=3");
  const planQ = queries.find((q) => q.table === "user_workout_plan")!;
  assertEquals(planQ.select, "user_id, weeks");
  assertEquals(planQ.filters.find((f) => f[0] === "in")?.slice(1), ["user_id", ["u1", "u2", "u3", "u4"]]);
});

Deno.test("manifest: the plan-row read asks only for users whose week row has a today row, and is skipped when none has", async () => {
  const one = recordingFake({
    user_schedule_weeks: [
      { user_id: "u1", week_start: MONDAY, today_row: plan() },
      { user_id: "u2", week_start: MONDAY, today_row: null },
    ],
    workout_log_exercises: [await wle("u1", "Bench Press", 10)],
  });
  const { out } = await captureConsole(() => loadPartialDays(one.sb, ["u1", "u2", "u3"], TODAY));
  assertEquals([...out.keys()], ["u1"]);
  const planQs = one.queries.filter((q) => q.table === "user_workout_plan");
  assert(planQs.length >= 1);
  for (const q of planQs) assertEquals(q.filters.find((f) => f[0] === "in")?.slice(1), ["user_id", ["u1"]]);

  const none = recordingFake({ user_schedule_weeks: [], workout_log_exercises: [] });
  await captureConsole(() => loadPartialDays(none.sb, ["u1"], TODAY));
  assert(!none.queries.some((q) => q.table === "user_workout_plan"));
});
