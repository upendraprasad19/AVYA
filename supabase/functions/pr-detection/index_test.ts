import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { composeMessage } from "./message.ts";
import { excludeDeletedPrs } from "./live_pr_filter.ts";

// OI-538 Landing 4e-i-a: a PR is stated by its own text (the app's `formattedValue`, from pr_values.ts), never a
// weight guessed from the row.
Deno.test("composeMessage: single PR uses the approved copy with the PR's own text", () => {
  const msg = composeMessage("Rahul", [{ exercise_id: "Bench Press", text: "82.5 kg" }]);
  assertEquals(msg, "Rahul — new Bench Press 82.5 kg PR. Keep going 💪.");
});

Deno.test("composeMessage: a bodyweight PR says its reps, a timed PR its time", () => {
  assertStringIncludes(composeMessage("Rahul", [{ exercise_id: "Pull-up", text: "15 reps" }]), "Pull-up 15 reps PR");
  assertStringIncludes(composeMessage("Rahul", [{ exercise_id: "Plank", text: "1m 30s" }]), "Plank 1m 30s PR");
});

Deno.test("composeMessage: two PRs uses the approved two-PR copy", () => {
  const msg = composeMessage("Rahul", [
    { exercise_id: "Bench Press", text: "82.5 kg" },
    { exercise_id: "Squat", text: "110 kg" },
  ]);
  assertEquals(msg, "Rahul — new PRs: Bench Press 82.5 kg, Squat 110 kg. Strong session.");
});

Deno.test("composeMessage: three or more PRs shows the +N more tail", () => {
  const msg = composeMessage("Rahul", [
    { exercise_id: "Bench Press", text: "82.5 kg" },
    { exercise_id: "Squat", text: "110 kg" },
    { exercise_id: "Treadmill", text: "5.0 km" },
  ]);
  assertEquals(msg, "Rahul — new PRs: Bench Press 82.5 kg, Squat 110 kg +1 more. Strong session.");
});

Deno.test("composeMessage: empty PR list returns empty string", () => {
  assertEquals(composeMessage("Rahul", []), "");
});

Deno.test("pr-detection no longer calls Gemini — the geminiChat import and call are gone", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (src.includes("geminiChat(")) {
    throw new Error("expected geminiChat( to be gone from pr-detection/index.ts");
  }
  if (src.includes("import { geminiChat")) {
    throw new Error("expected the geminiChat import to be removed from pr-detection/index.ts");
  }
});

// OI-246 follow-up (B-pass review A, round 3, 2026-09-29). Mirrors
// weekly-recalc/index_test.ts's excludeDeletedLogs test group exactly.

Deno.test("excludeDeletedPrs: drops a row with a non-null deleted_at", () => {
  const rows = [
    { id: "live-1", deleted_at: null },
    { id: "dead-1", deleted_at: "2026-09-29T00:00:00Z" },
  ];
  const kept = excludeDeletedPrs(rows);
  assertEquals(kept.map((r) => r.id), ["live-1"]);
});

Deno.test("excludeDeletedPrs: keeps every row when none are deleted", () => {
  const rows = [
    { id: "a", deleted_at: null },
    { id: "b", deleted_at: null },
  ];
  assertEquals(excludeDeletedPrs(rows).length, 2);
});

Deno.test("excludeDeletedPrs: drops every row when all are deleted", () => {
  const rows = [
    { id: "a", deleted_at: "2026-09-29T00:00:00Z" },
    { id: "b", deleted_at: "2026-09-28T00:00:00Z" },
  ];
  assertEquals(excludeDeletedPrs(rows), []);
});

Deno.test("excludeDeletedPrs: empty input yields empty output", () => {
  assertEquals(excludeDeletedPrs([]), []);
});

// Wiring — the fetch must select deleted_at, and the fetched rows must be
// routed through excludeDeletedPrs before grouping/composing. Source-grep
// because the main handler makes a live Supabase call and is not otherwise
// unit-tested at the Deno level (same scope note as weekly-recalc's own
// wiring test).
Deno.test("pr-detection: selects deleted_at and filters through excludeDeletedPrs before grouping", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (!src.includes("deleted_at: string | null")) {
    throw new Error("expected the workout_log_exercises fetch to select+type deleted_at");
  }
  if (!src.includes("completed_at, deleted_at\"")) {
    throw new Error("expected the workout_log_exercises select column list to include deleted_at");
  }
  if (!src.includes("excludeDeletedPrs(rawRows)")) {
    throw new Error("expected rawRows to be routed through excludeDeletedPrs(rawRows) before grouping");
  }
  const filterIdx = src.indexOf("celebratablePrsInWindow(");
  const groupIdx = src.indexOf("planUserPushes(valued)");
  if (filterIdx === -1 || groupIdx === -1 || filterIdx > groupIdx) {
    throw new Error("expected excludeDeletedPrs to run BEFORE grouping by user, not after");
  }
});

// PRESENCE-ONLY pin (OI-538 4e-i-a; the plan itself is behavioural in pr_values_test.ts): the push is planned from
// the VALUED rows before the preference and dedup gates, the dry run returns before both, and the loop reads the plan.
Deno.test("pr-detection: valued rows are planned BEFORE the preference and dedup gates; the dry run returns first", async () => {
  const src = (await Deno.readTextFile(new URL("./index.ts", import.meta.url)))
    .replace(/\/\*[\s\S]*?\*\//g, "").split("\n").map((l) => l.replace(/\/\/.*$/, "")).join("\n");
  const at = (needle: string) => {
    const i = src.indexOf(needle);
    if (i === -1) throw new Error(`expected ${needle} in pr-detection/index.ts`);
    return i;
  };
  const value = at("valueCelebratable(");
  const plan = at("planUserPushes(valued)");
  const dry = at("if (dryRun)");
  const prefs = at("isNotificationEnabled(notifPrefs");
  const dedup = at("shouldSendProactive(supabase");
  const send = at("sendPushNotification(");
  if (!(value < plan && plan < dry && dry < prefs && prefs < dedup && dedup < send)) {
    throw new Error("expected valueCelebratable -> planUserPushes -> dry-run return -> prefs -> dedup -> send");
  }
  at("for (const [userId, push] of plan.entries())");
  at("title: push.title");
  at("composeMessage(firstName, push.prs)");
  if (src.includes("prs.length === 1 ?")) throw new Error("the title comes from the plan, never from an unfiltered list");
});

// PRESENCE-ONLY pin (the handler builds its own client, so no test reaches it; the window arithmetic itself is
// behaviourally tested in window_test.ts): the read is bounded by the tick-aligned half-open
// window — `>= since` and `< until`, never `<= until`, which would let two ticks read one row.
Deno.test("pr-detection: the read is bounded by [since, until) from prWindow(now)", async () => {
  const src = (await Deno.readTextFile(new URL("./index.ts", import.meta.url)))
    .replace(/\/\*[\s\S]*?\*\//g, "").split("\n").map((l) => l.replace(/\/\/.*$/, "")).join("\n");
  if (!src.includes("prWindow(now)")) throw new Error("expected the window to come from prWindow(now)");
  if (!src.includes('.gte("completed_at", since)')) throw new Error("expected .gte(completed_at, since)");
  if (!src.includes('.lt("completed_at", until)')) throw new Error("expected the half-open .lt(completed_at, until)");
  if (src.includes('.lte("completed_at"')) throw new Error("until must be exclusive");
  if (src.includes('.eq("is_pr", true)')) throw new Error("is_pr must not be filtered server-side (dedupe first)");
});

// PRESENCE-ONLY pin (B-pass seat B findings 1 and 5; the rules are behavioural in run_mode_test.ts and
// pr_values_test.ts): the handler takes every run decision from runModeOf, refuses with a 400 and a failed row, reads
// the run's own window and recency days, and ends a run whose PRs could not be valued `failed`.
Deno.test("pr-detection: the run mode and the failed-valuing row are wired from their pure rules", async () => {
  const src = (await Deno.readTextFile(new URL("./index.ts", import.meta.url)))
    .replace(/\/\*[\s\S]*?\*\//g, "").split("\n").map((l) => l.replace(/\/\/.*$/, "")).join("\n");
  for (const needle of [
    "const run = runModeOf(await readCronRunBody(req, { modes: RUN_MODES }));",
    "if (run.refused !== null) {",
    "const { dryRun, week, recentDays, windowHours } = run;",
    "const since = windowHours !== null ? new Date(Date.parse(until) - windowHours * 3_600_000).toISOString() : tick.since;",
    "      recentDays,\n    );",
    "const status = cronStatusOf({ valued, unvalued });\n    await logCronEnd(logId, status, {",
  ]) {
    if (!src.includes(needle)) throw new Error(`expected ${JSON.stringify(needle)} in pr-detection/index.ts`);
  }
  if (/\bWEEK_(HOURS|RECENT_DAYS)\b/.test(src)) throw new Error("the week constants live in run_mode.ts only");
  const refused = src.slice(src.indexOf("if (run.refused !== null) {"), src.indexOf("const { dryRun, week"));
  if (!refused.includes('logCronEnd(logId, "failed"') || !refused.includes("status: 400")) {
    throw new Error("a refused body ends the row failed and answers 400");
  }
});
