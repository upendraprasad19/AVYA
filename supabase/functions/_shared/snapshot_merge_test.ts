// supabase/functions/_shared/snapshot_merge_test.ts
//
// Pure-function regression test for diagnose d8a2f6 (recurrence of
// e4a1b7/OI-98 on `morning_alert`). Mutation-proven: swapping the
// implementation back to `return incoming;` (the pre-fix behaviour daily-
// snapshot/index.ts had) reddens every test below except the two that only
// assert client-owned-key behaviour, which is exactly the class this test
// suite exists to catch.

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { mergePush, mergeSnapshotJson, withoutNightKeys } from "./snapshot_merge.ts";

Deno.test("mergeSnapshotJson preserves a server-cron-owned key the incoming payload never mentions", () => {
  const existing = {
    morning_alert: "Recruit, stand by.",
    morning_alert_type: "pro_light",
    today_workout: { status: "planned" },
  };
  const incoming = {
    // A fresh client rebuild never includes morning_alert — it isn't
    // Hive-derived data.
    today_workout: { status: "completed" },
  };

  const result = mergeSnapshotJson(existing, incoming);

  assertEquals(result.morning_alert, "Recruit, stand by.");
  assertEquals(result.morning_alert_type, "pro_light");
});

Deno.test("mergeSnapshotJson lets the incoming payload win on a key both sides carry", () => {
  const existing = { today_workout: { status: "planned" } };
  const incoming = { today_workout: { status: "completed" } };

  const result = mergeSnapshotJson(existing, incoming);

  assertEquals(result.today_workout, { status: "completed" });
});

Deno.test("mergeSnapshotJson handles a first-ever snapshot (no existing row)", () => {
  const incoming = { today_workout: { status: "planned" } };

  assertEquals(mergeSnapshotJson(null, incoming), incoming);
  assertEquals(mergeSnapshotJson(undefined, incoming), incoming);
});

Deno.test("mergeSnapshotJson round-trips the exact reported symptom: morning_alert survives a same-day client push", () => {
  // Mirrors the live sequence observed 2026-09-21: 02:00 IST generate writes
  // morning_alert; later that day the user opens the app and daily-snapshot
  // fires with a fresh Hive rebuild that has never heard of morning_alert.
  const afterGenerate = {
    morning_alert: "Free tier brief.",
    morning_alert_type: "free",
    morning_alert_generated_at: "2026-09-21T02:00:00.000Z",
  };
  const clientRebuildOnAppOpen = {
    today_workout: { status: "completed" },
    current_streak_days: 7,
  };

  const afterClientPush = mergeSnapshotJson(afterGenerate, clientRebuildOnAppOpen);

  assertEquals(afterClientPush.morning_alert, "Free tier brief.");
  assertEquals(afterClientPush.today_workout, { status: "completed" });
});

// OI-538 Landing 3b: the client sends `daily_targets` / `daily_calorie_target`
// as an explicit null (and `targets_are_default: true`) when the app shows
// only placeholder targets. The merge must let that null REPLACE an earlier
// push's real targets, and a later real push replace the null: both shapes
// below are the literal shapes the client pushes.
Deno.test("mergeSnapshotJson: a placeholder-target push replaces earlier real targets, and the reverse", () => {
  const real = {
    daily_targets: { calories: 2413, protein: 150, carbs: 271, fat: 80 },
    daily_calorie_target: 2413,
    targets_are_default: false,
  };
  const placeholder = {
    daily_targets: null,
    daily_calorie_target: null,
    targets_are_default: true,
  };
  const afterPlaceholder = mergeSnapshotJson(real, placeholder);
  assertEquals(afterPlaceholder.daily_targets, null);
  assertEquals(afterPlaceholder.daily_calorie_target, null);
  assertEquals(afterPlaceholder.targets_are_default, true);
  // A server reader treats null as no target (protein-gap-alert checks
  // `typeof === "number"`, morning-alert a falsy value).
  assertEquals(typeof afterPlaceholder.daily_calorie_target === "number", false);

  const afterReal = mergeSnapshotJson(placeholder, real);
  assertEquals(afterReal.daily_targets, real.daily_targets);
  assertEquals(afterReal.daily_calorie_target, 2413);
  assertEquals(afterReal.targets_are_default, false);
});

Deno.test("OI-748: an old build's copy of the night's summary does not replace the night's; all else of the push does", () => {
  const night = { fitness_summary: "Knee pain (Dec 2026)", fitness_summary_updated_at: "t", messages_summarized: 40, messages_kept: 10, health_facts: [{ what: "knee pain", when: "Dec 2026" }], fitness_prose: "" };
  const push = { fitness_summary: "old", fitness_summary_updated_at: "", messages_summarized: 0, messages_kept: 0, health_facts: [], fitness_prose: "old", streak: 5, coach_memory: { a: 1 } };
  assertEquals(mergePush({ ...night, streak: 4 }, push), { ...night, streak: 5, coach_memory: { a: 1 } });
  // The first push of a day has no row before it: the old copy does not start one either.
  for (const none of [null, undefined, {}]) assertEquals(mergePush(none, push), { streak: 5, coach_memory: { a: 1 } });
  assertEquals(withoutNightKeys({}), {});
});
