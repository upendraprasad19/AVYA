// OI-538 Landing 4c (C3): the morning push's facts about TODAY come from the app's rows and rules.
// The schedule and veto loaders are stubbed (each has its own suite); the progress, nutrition and target reads go
// through a table-backed fake.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { fakeSb } from "../_shared/tools/__tests__/fake_sb.ts";
import type { ScheduleDayRow, ScheduleRequest } from "../_shared/schedule_rows.ts";
import type { DayVetoAsk, DayVetoes } from "../_shared/schedule_vetoes.ts";
import { loadMorningFacts, type MorningFactsDeps } from "./today_facts.ts";

const TODAY = "2026-12-02";
const YDAY = "2026-12-01";

const row = (over: Partial<ScheduleDayRow>): ScheduleDayRow => ({
  type: "workout",
  status: "planned",
  completed_at: null,
  reason: null,
  workout_name: "Push Day",
  template_id: null,
  ...over,
});

interface StubOpts {
  days?: Record<string, Record<string, ScheduleDayRow>>;
  scheduleFailed?: boolean;
  statuses?: Record<string, Array<string | null>>; // "user|date" -> statuses
  deleted?: Record<string, string[]>;
  vetoFailed?: string[];
}

function stubDeps(o: StubOpts, seen: { requests?: ScheduleRequest[]; asks?: DayVetoAsk[] } = {}): MorningFactsDeps {
  return {
    // deno-lint-ignore require-await
    loadScheduleRequests: (async (_sb: unknown, requests: ScheduleRequest[]) => {
      seen.requests = requests;
      const days = new Map<string, Map<string, ScheduleDayRow>>();
      for (const [u, m] of Object.entries(o.days ?? {})) days.set(u, new Map(Object.entries(m)));
      return { days, failed: o.scheduleFailed ?? false };
    }) as unknown as MorningFactsDeps["loadScheduleRequests"],
    // deno-lint-ignore require-await
    loadDayVetoes: (async (_sb: unknown, asks: DayVetoAsk[]): Promise<DayVetoes> => {
      seen.asks = asks;
      return {
        statuses: new Map(Object.entries(o.statuses ?? {})),
        deletedTemplates: new Map(Object.entries(o.deleted ?? {}).map(([u, ids]) => [u, new Set(ids)])),
        failedUsers: new Set(o.vetoFailed ?? []),
      };
    }) as unknown as MorningFactsDeps["loadDayVetoes"],
  };
}

const T2000 = [{ from: "2025-01-01", calories: 2000, protein: 150, carbs: 200, fat: 60, strategy: "balanced", at_ms: 1 }];
const slot = (id: string, user_id: string, kcal: number, protein: number) => ({
  id, user_id, date: YDAY, rev: 1, meal_type: "lunch", entries: null,
  total_calories: kcal, total_protein: protein, total_carbs: 100, total_fat: 40, total_fiber: 5,
});

Deno.test("today: a strip-planned day is named from its row; a rest day says rest; none says nothing", async () => {
  const { sb } = fakeSb({});
  const r = await loadMorningFacts(sb, ["p", "r", "n", "m"], TODAY, YDAY, stubDeps({
    days: {
      p: { [TODAY]: row({ workout_name: "Push Day" }) },
      r: { [TODAY]: row({ type: "rest", status: "rest", workout_name: null }) },
      m: { [TODAY]: row({ status: "moved" }) }, // moved away: the strip draws nothing
    },
  }));
  assertEquals(r.facts.get("p")!.today, { kind: "workout", name: "Push Day" });
  assertEquals(r.facts.get("r")!.today, { kind: "rest" });
  assertEquals(r.facts.get("n")!.today, null);
  assertEquals(r.facts.get("m")!.today, null);
});

Deno.test("today: nothing is said about a sick day, rest or workout (first month 3b)", async () => {
  const { sb } = fakeSb({});
  const r = await loadMorningFacts(sb, ["s", "r"], TODAY, YDAY, stubDeps({
    days: {
      s: { [TODAY]: row({ reason: "sick" }) },
      r: { [TODAY]: row({ type: "rest", status: "rest", workout_name: null, reason: "sick" }) },
    },
  }));
  assertEquals(r.facts.get("s")!.today, null);
  assertEquals(r.facts.get("r")!.today, null);
});

Deno.test("today: a phone-side status or a deleted template vetoes the planned day (4a's vetoes)", async () => {
  const { sb } = fakeSb({});
  const tmpl = "tmpl_0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b";
  const seen: { asks?: DayVetoAsk[] } = {};
  const r = await loadMorningFacts(sb, ["s", "g", "f"], TODAY, YDAY, stubDeps({
    days: {
      s: { [TODAY]: row({}) },
      g: { [TODAY]: row({ type: "custom_template", template_id: tmpl }) },
      f: { [TODAY]: row({}) },
    },
    statuses: { [`s|${TODAY}`]: ["skipped"] },
    deleted: { g: ["0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b"] },
    vetoFailed: ["f"],
  }, seen));
  // The real loader reads the deleted-template table only for the ids an ask names (B-pass seat C F2).
  assertEquals(seen.asks!.find((a) => a.userId === "g")!.templateIds, [tmpl]);
  assertEquals(seen.asks!.find((a) => a.userId === "s")!.templateIds, [null]);
  assertEquals(r.facts.get("s")!.today, null);
  assertEquals(r.facts.get("g")!.today, null);
  assertEquals(r.facts.get("f")!.today, null); // the veto read failed: say nothing
  assertEquals(r.vetoFailedUsers, 1);
});

Deno.test("today: a failed schedule read says nothing about the day or the streak", async () => {
  const { sb } = fakeSb({
    user_progress: [{ id: 1, user_id: "u", current_streak_days: 9, last_workout_date: YDAY }],
  });
  const r = await loadMorningFacts(sb, ["u"], TODAY, YDAY, stubDeps({ scheduleFailed: true, days: { u: { [TODAY]: row({}) } } }));
  assertEquals(r.scheduleFailed, true);
  assertEquals(r.facts.get("u")!.today, null);
  assertEquals(r.facts.get("u")!.streakDays, null);
});

Deno.test("streak: the stored value only when the walk agrees; a missed day in between drops it", async () => {
  const { sb } = fakeSb({
    user_progress: [
      { id: 1, user_id: "fresh", current_streak_days: 9, last_workout_date: YDAY },
      { id: 2, user_id: "stale", current_streak_days: 9, last_workout_date: "2026-11-29" },
      { id: 3, user_id: "zero", current_streak_days: 0, last_workout_date: YDAY },
    ],
  });
  const r = await loadMorningFacts(sb, ["fresh", "stale", "zero"], TODAY, YDAY, stubDeps({
    days: {
      fresh: { [YDAY]: row({ status: "completed" }), [TODAY]: row({}) },
      stale: { "2026-11-29": row({ status: "completed" }), "2026-11-30": row({ status: "planned" }), [TODAY]: row({}) },
      zero: { [YDAY]: row({ status: "completed" }) },
    },
  }));
  assertEquals(r.facts.get("fresh")!.streakDays, 9);
  assertEquals(r.facts.get("stale")!.streakDays, null);
  assertEquals(r.facts.get("zero")!.streakDays, null);
});

Deno.test("streak: a last day completed on the phone (cloud status) while the week row lags still counts (4a H-1)", async () => {
  const { sb } = fakeSb({
    user_progress: [{ id: 1, user_id: "u", current_streak_days: 4, last_workout_date: YDAY }],
  });
  const seen: { asks?: DayVetoAsk[] } = {};
  const r = await loadMorningFacts(sb, ["u"], TODAY, YDAY, stubDeps({
    days: { u: { [YDAY]: row({ status: "planned" }) } },
    statuses: { [`u|${YDAY}`]: ["completed"] },
  }, seen));
  assertEquals(r.facts.get("u")!.streakDays, 4);
  assertEquals(seen.asks?.[0].dates, [TODAY, YDAY]);
});

Deno.test("streak: a failed progress read gives no streak line", async () => {
  const { sb } = fakeSb({ user_progress: [] }, { failTables: ["user_progress"] });
  const r = await loadMorningFacts(sb, ["u"], TODAY, YDAY, stubDeps({ days: { u: { [YDAY]: row({ status: "completed" }) } } }));
  assertEquals(r.progressFailed, true);
  assertEquals(r.facts.get("u")!.streakDays, null);
});

Deno.test("schedule requests: each 100-user chunk reads from its own earliest last workout day through today", async () => {
  const progress = Array.from({ length: 150 }, (_, i) => ({
    id: i + 1,
    user_id: `u${String(i).padStart(3, "0")}`,
    current_streak_days: 1,
    last_workout_date: i < 100 ? "2026-11-20" : YDAY,
  }));
  const { sb } = fakeSb({ user_progress: progress });
  const seen: { requests?: ScheduleRequest[] } = {};
  await loadMorningFacts(sb, progress.map((p) => p.user_id), TODAY, YDAY, stubDeps({}, seen));
  assertEquals(seen.requests!.map((q) => [q.userIds.length, q.fromIST, q.toIST]), [
    [100, "2026-11-20", TODAY],
    [50, YDAY, TODAY],
  ]);
});

Deno.test("yesterday: on target by the app's rule (+-10 %, protein 90 %), against the target in force", async () => {
  const { sb } = fakeSb({
    user_profile: [
      { user_id: "on", target_history: T2000 },
      { user_id: "low", target_history: T2000 },
      { user_id: "over", target_history: T2000 },
      { user_id: "none", target_history: null },
    ],
    nutrition_logs: [
      slot("1", "on", 2000, 150),
      slot("2", "low", 2000, 100), // low protein
      slot("3", "over", 2400, 150),
      slot("4", "none", 2000, 150), // no target: "logged", never "on target"
    ],
  });
  const r = await loadMorningFacts(sb, ["on", "low", "over", "none", "nolog"], TODAY, YDAY, stubDeps({}));
  assertEquals(
    ["on", "low", "over", "none", "nolog"].map((u) => r.facts.get(u)!.yesterdayOnTarget),
    [true, false, false, false, false],
  );
});

Deno.test("yesterday: a failed nutrition or target read is never 'on target'", async () => {
  for (const t of ["nutrition_logs", "user_profile"]) {
    const { sb } = fakeSb({
      user_profile: [{ user_id: "on", target_history: T2000 }],
      nutrition_logs: [slot("1", "on", 2000, 150)],
    }, { failTables: [t] });
    const r = await loadMorningFacts(sb, ["on"], TODAY, YDAY, stubDeps({}));
    assertEquals(r.nutritionFailed, true, t);
    assertEquals(r.facts.get("on")!.yesterdayOnTarget, false, t);
  }
});

// ── B-pass seat C folds ─────────────────────────────────────────────────────────────────────────────────────────

Deno.test("schedule requests: a chunk of MIXED dates reads from its earliest user's day, never a later one", async () => {
  // Sorted by start: 99 users on 2026-11-30, then u099 on 2026-11-25 sorts FIRST; the chunk's from must be the minimum.
  const progress = Array.from({ length: 101 }, (_, i) => ({
    id: i + 1,
    user_id: `u${String(i).padStart(3, "0")}`,
    current_streak_days: 1,
    last_workout_date: i === 99 ? "2026-11-25" : i === 100 ? YDAY : "2026-11-30",
  }));
  const { sb } = fakeSb({ user_progress: progress });
  const seen: { requests?: ScheduleRequest[] } = {};
  await loadMorningFacts(sb, progress.map((p) => p.user_id), TODAY, YDAY, stubDeps({}, seen));
  assertEquals(seen.requests!.map((q) => [q.userIds.length, q.fromIST]), [[100, "2026-11-25"], [1, YDAY]]);
  assertEquals(seen.requests![0].userIds.includes("u099"), true);
  // Every request ends today and starts within the 56-day streak span (inside the reader's 70-day cap).
  for (const q of seen.requests!) {
    assertEquals(q.toIST, TODAY);
    assertEquals(q.fromIST >= "2026-10-07", true, q.fromIST);
  }
});

Deno.test("schedule requests: a last workout day older than 56 days is not read back to (the user reads today only)", async () => {
  const { sb } = fakeSb({
    user_progress: [{ id: 1, user_id: "old", current_streak_days: 40, last_workout_date: "2026-10-03" }], // 60 days back
  });
  const seen: { requests?: ScheduleRequest[]; asks?: DayVetoAsk[] } = {};
  const r = await loadMorningFacts(sb, ["old"], TODAY, YDAY, stubDeps({ days: { old: { [TODAY]: row({}) } } }, seen));
  assertEquals(seen.requests!.map((q) => [q.fromIST, q.toIST]), [[TODAY, TODAY]]);
  assertEquals(seen.asks![0].dates, [TODAY]);
  assertEquals(r.facts.get("old")!.streakDays, null);
});

Deno.test("vetoes: a veto loader that THROWS says nothing about today or the streak for anyone (never a 500)", async () => {
  const { sb } = fakeSb({ user_progress: [{ id: 1, user_id: "u", current_streak_days: 4, last_workout_date: YDAY }] });
  const deps = stubDeps({ days: { u: { [YDAY]: row({ status: "completed" }), [TODAY]: row({}) } } });
  // deno-lint-ignore require-await
  deps.loadDayVetoes = (async () => {
    throw new Error("boom");
  }) as unknown as MorningFactsDeps["loadDayVetoes"];
  const r = await loadMorningFacts(sb, ["u", "v"], TODAY, YDAY, deps);
  assertEquals(r.vetoFailedUsers, 2);
  assertEquals(r.facts.get("u")!.today, null);
  assertEquals(r.facts.get("u")!.streakDays, null);
});

Deno.test("the nutrition read keeps only the four slots the restore admits (hermes 4c HA F3; presence)", async () => {
  const src = await Deno.readTextFile(new URL("./today_facts.ts", import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/\/\/[^\n]*/g, " ");
  if (!code.includes('.eq("date", yesterdayIST).in("meal_type", [...NSLOT_MEAL_TYPES])')) throw new Error("meal_type filter missing");
});
