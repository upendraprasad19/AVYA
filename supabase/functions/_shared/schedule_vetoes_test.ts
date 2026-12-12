// OI-538 Landing 4a hermes folds H-1 / H-2: what the cloud week row may not know yet. The client fake applies the
// filters the reader sends (a dropped filter or a wrong column shows up as a wrong answer).
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  cloudIdFromKey,
  cloudRowsOf,
  completedInCloud,
  isGhostDay,
  loadDayVetoes,
  vetoedByCloudStatus,
  VETO_CHUNK_USERS,
} from "./schedule_vetoes.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";

const U = "0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b";

function fake(tables: Record<string, any[]>, fail: (table: string, ids: string[]) => boolean = () => false) {
  const reads: Array<{ table: string; select: string; filters: any[] }> = [];
  return {
    reads,
    sb: {
      from(table: string) {
        const q = { table, select: "", filters: [] as any[] };
        let from = 0;
        let to = 999;
        const b: any = {
          select: (c: string) => ((q.select = c), b),
          in: (c: string, v: unknown[]) => (q.filters.push(["in", c, v]), b),
          not: (c: string, op: string, v: unknown) => (q.filters.push(["not", c, [op, v]]), b),
          order: () => b,
          range: (f: number, t: number) => ((from = f), (to = t), b),
          then: (res: (r: unknown) => void) => {
            reads.push(q);
            const ids = (q.filters.find((f) => f[0] === "in" && f[1] === "user_id")?.[2] ?? []) as string[];
            if (fail(table, ids)) return Promise.resolve({ data: null, error: { message: "x" } }).then(res);
            const rows = (tables[table] ?? []).filter((r) =>
              q.filters.every(([op, c, v]) =>
                op === "in" ? (v as unknown[]).includes(r[c]) : op === "not" ? !(v[0] === "is" && v[1] === null && r[c] == null) : true
              )
            );
            return Promise.resolve({ data: rows.slice(from, to + 1), error: null }).then(res);
          },
        };
        return b;
      },
    },
  };
}

const row = (template_id: string | null): ScheduleDayRow => ({
  type: "custom_template",
  status: "planned",
  completed_at: null,
  reason: null,
  workout_name: "X",
  template_id,
});

Deno.test("cloudIdFromKey: the app's rule (tmpl_ + a uuid, case kept)", () => {
  assertEquals(cloudIdFromKey(`tmpl_${U}`), U);
  assertEquals(cloudIdFromKey(`tmpl_${U.toUpperCase()}`), U.toUpperCase());
  assertEquals(cloudIdFromKey("tmpl_1700000000000"), null);
  assertEquals(cloudIdFromKey(U), null);
  assertEquals(cloudIdFromKey(`tmpl_${U}x`), null);
  assertEquals(cloudIdFromKey(null), null);
  assertEquals(cloudIdFromKey(7), null);
});

Deno.test("statuses: only asked pairs are kept; veto = any non-planned, non-null; completed = all completed", async () => {
  const { sb, reads } = fake({
    scheduled_workouts: [
      { id: 1, user_id: "a", scheduled_date: "2026-12-01", status: "skipped" },
      { id: 2, user_id: "a", scheduled_date: "2026-11-30", status: "completed" },
      { id: 3, user_id: "b", scheduled_date: "2026-12-01", status: "planned" },
      { id: 4, user_id: "b", scheduled_date: "2026-11-30", status: "completed" }, // not asked for b
      { id: 5, user_id: "c", scheduled_date: "2026-12-01", status: null },
      { id: 6, user_id: "c", scheduled_date: "2026-11-29", status: "completed" },
      { id: 7, user_id: "c", scheduled_date: "2026-11-29", status: "planned" },
    ],
  });
  const v = await loadDayVetoes(sb, [
    { userId: "a", dates: ["2026-12-01", "2026-11-30"] },
    { userId: "b", dates: ["2026-12-01"] },
    { userId: "c", dates: ["2026-12-01", "2026-11-29"] },
  ], { label: "t", retryDelayMs: 0 });
  assertEquals(v.failedUsers.size, 0);
  assert(vetoedByCloudStatus(v, "a", "2026-12-01"));
  assertEquals(vetoedByCloudStatus(v, "b", "2026-12-01"), false);
  assertEquals(vetoedByCloudStatus(v, "c", "2026-12-01"), false, "null = planned");
  assertEquals(vetoedByCloudStatus(v, "d", "2026-12-01"), false, "no row never vetoes");
  assert(completedInCloud(v, "a", "2026-11-30"));
  assertEquals(completedInCloud(v, "b", "2026-11-30"), false, "an unasked pair is not kept");
  assertEquals(completedInCloud(v, "c", "2026-11-29"), false, "a second row that is not completed");
  assertEquals(new Set(reads.map((r) => r.table)), new Set(["scheduled_workouts"]), "no template read when no day names one");
  assertEquals(reads[0].select, "user_id, scheduled_date, status");
  assertEquals(v.completedAts, undefined, "without the option no completed_at is read or kept (4e-ii-b B-F3)");
});

Deno.test("withCompletedAt (4e-ii-b): completed_at selected and kept per pair, in row order", async () => {
  const { sb, reads } = fake({
    scheduled_workouts: [
      { id: 1, user_id: "a", scheduled_date: "2026-12-01", status: "completed", completed_at: "2026-11-29T05:00:00+00:00" },
      { id: 2, user_id: "a", scheduled_date: "2026-11-30", status: "planned", completed_at: null },
    ],
  });
  const v = await loadDayVetoes(sb, [{ userId: "a", dates: ["2026-12-01", "2026-11-30"] }], {
    label: "t",
    retryDelayMs: 0,
    withCompletedAt: true,
  });
  assertEquals(reads[0].select, "user_id, scheduled_date, status, completed_at");
  assertEquals(cloudRowsOf(v, "a", "2026-12-01"), { statuses: ["completed"], completedAts: ["2026-11-29T05:00:00+00:00"] });
  assertEquals(cloudRowsOf(v, "a", "2026-11-30"), { statuses: ["planned"], completedAts: [null] });
  assertEquals(cloudRowsOf(v, "a", "2026-11-29"), undefined);
});

Deno.test("deleted templates: read with deleted_at not null, per user; a day naming one is a ghost", async () => {
  const { sb, reads } = fake({
    workout_templates: [
      { id: U, user_id: "a", deleted_at: "2026-11-29T00:00:00Z" },
      { id: "11111111-2222-3333-4444-555555555555", user_id: "a", deleted_at: null },
      { id: "99999999-2222-3333-4444-555555555555", user_id: "a", deleted_at: "2026-11-01T00:00:00Z" },
    ],
  });
  const asked = [`tmpl_${U}`, "tmpl_11111111-2222-3333-4444-555555555555", "tmpl_1700000000000", null];
  const v = await loadDayVetoes(sb, [{ userId: "a", dates: [], templateIds: asked }, { userId: "b", dates: [], templateIds: [`tmpl_${U}`] }], {
    label: "t",
    retryDelayMs: 0,
  });
  assert(isGhostDay(v, "a", row(`tmpl_${U}`)));
  assertEquals(isGhostDay(v, "a", row("tmpl_11111111-2222-3333-4444-555555555555")), false);
  assertEquals(isGhostDay(v, "b", row(`tmpl_${U}`)), false, "another user's deleted template");
  assertEquals(isGhostDay(v, "a", row(null)), false);
  assertEquals(isGhostDay(v, "a", undefined), false);
  const t = reads.find((r) => r.table === "workout_templates")!;
  assertEquals(t.filters.find((f) => f[0] === "not"), ["not", "deleted_at", ["is", null]]);
  // Seat C F4: only the ids the asked days name (a legacy key and null are not ids).
  assertEquals(t.filters.find((f) => f[0] === "in" && f[1] === "id"), [
    "in", "id", ["11111111-2222-3333-4444-555555555555", U].sort(),
  ]);
  assertEquals(v.deletedTemplates.get("a")?.has("99999999-2222-3333-4444-555555555555") ?? false, false, "an unnamed tombstone is not read");
  assertEquals(reads.some((r) => r.table === "scheduled_workouts"), false, "no dates asked = no status read");
});

Deno.test("a failed read fails only its 100-user chunk", async () => {
  const ids = Array.from({ length: 150 }, (_, i) => `u${i}`);
  const { sb } = fake(
    { scheduled_workouts: ids.map((u, i) => ({ id: i, user_id: u, scheduled_date: "2026-12-01", status: "skipped" })) },
    (table, chunk) => table === "workout_templates" && chunk.includes("u120"),
  );
  const v = await loadDayVetoes(sb, ids.map((userId) => ({ userId, dates: ["2026-12-01"], templateIds: [`tmpl_${U}`] })), {
    label: "t",
    retryDelayMs: 0,
  });
  assertEquals(VETO_CHUNK_USERS, 100);
  assertEquals(v.failedUsers.size, 50);
  assert(v.failedUsers.has("u120") && !v.failedUsers.has("u0"));
  assert(vetoedByCloudStatus(v, "u0", "2026-12-01"));
  assertEquals(vetoedByCloudStatus(v, "u120", "2026-12-01"), false, "a failed chunk keeps nothing");
});

Deno.test("seat C F1: a chunk that fails once is retried once and then read; twice = failed", async () => {
  let n = 0;
  const flaky = fake(
    { scheduled_workouts: [{ id: 1, user_id: "a", scheduled_date: "2026-12-01", status: "skipped" }] },
    (table) => table === "scheduled_workouts" && n++ === 0,
  );
  const v = await loadDayVetoes(flaky.sb, [{ userId: "a", dates: ["2026-12-01"] }], { label: "t", retryDelayMs: 0 });
  assertEquals(v.failedUsers.size, 0);
  assert(vetoedByCloudStatus(v, "a", "2026-12-01"));

  const down = fake({ scheduled_workouts: [] }, (table) => table === "scheduled_workouts");
  const w = await loadDayVetoes(down.sb, [{ userId: "a", dates: ["2026-12-01"] }], { label: "t", retryDelayMs: 0 });
  assertEquals([...w.failedUsers], ["a"]);
  assertEquals(down.reads.length, 2, "one retry, no third read");
});
