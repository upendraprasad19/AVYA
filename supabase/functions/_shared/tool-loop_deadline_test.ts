// Deno tests: a coach turn with a deadline, end to end through runToolLoop
// (scale 2c, docs/plans/scale2c-coach-deadline.md 2.1). Fake clock, fake model.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/tool-loop_deadline_test.ts

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { FakeTime } from "https://deno.land/std@0.224.0/testing/time.ts";
import { type Behaviour, callReply, drive, fakeModel, textReply } from "./deadline_test_kit.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { HARD_FAILURE_APOLOGY_GEMINI_CALL_FAILED, runToolLoop } = await import("./tool-loop.ts");
const { byName } = await import("./tools/registry.ts");

const T0 = 1_800_000_000_000;
const never = () => new Promise<never>(() => {});

/** Records the alert rows; every query answers "nothing found". */
function fakeSb() {
  // deno-lint-ignore no-explicit-any
  const alerts: any[] = [];
  // deno-lint-ignore no-explicit-any
  const q: any = {
    // deno-lint-ignore no-explicit-any
    insert: (row: any) => {
      alerts.push(row);
      return Promise.resolve({ error: null });
    },
    limit: () => Promise.resolve({ data: [], error: null }),
  };
  for (const m of ["select", "eq", "is", "gte"]) q[m] = () => q;
  return { alerts, sb: { from: () => q } };
}

interface Patch {
  tool: string;
  // deno-lint-ignore no-explicit-any
  with: Record<string, any>;
}

async function turn(
  plan: Behaviour[],
  o: { leftMs?: number; patches?: Patch[]; maxRounds?: number; capabilities?: Set<string>; after?: (t: FakeTime) => Promise<void> } = {},
) {
  using time = new FakeTime(T0);
  const model = fakeModel(plan);
  const { alerts, sb } = fakeSb();
  // deno-lint-ignore no-explicit-any
  const undo = (o.patches ?? []).map((p): [any, any] => {
    // deno-lint-ignore no-explicit-any
    const t = byName(p.tool) as any;
    assert(t, `no tool ${p.tool}`);
    const before = Object.fromEntries(Object.keys(p.with).map((k) => [k, t[k]]));
    Object.assign(t, p.with);
    return [t, before];
  });
  try {
    const r = await drive(
      time,
      runToolLoop({
        systemPrompt: "you are The Captain",
        userMessage: "hi",
        // deno-lint-ignore no-explicit-any
        ctx: { userId: "u", isPro: false, sb: sb as any, requestId: "r" },
        model: "gemini-3.1-flash-lite",
        maxRounds: o.maxRounds,
        capabilities: o.capabilities,
        deadlineAtMs: o.leftMs === undefined ? undefined : T0 + o.leftMs,
      }),
    );
    const endMs = Date.now() - T0;
    await o.after?.(time);
    return { r, endMs, calls: model.calls, alerts };
  } finally {
    model.restore();
    for (const [t, before] of undo) Object.assign(t, before);
  }
}

const CUES = callReply("getFormCues", { exercise_name: "Bench Press" });
const SET = callReply("logSet", { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 });
const TILE = callReply("requestCompletionTile", { trigger: "user_says_done" });

Deno.test("a slow model over several rounds ends at the deadline: apology, refundable", async () => {
  const t = await turn([{ after: 20_000, body: CUES }, "hang"], { leftMs: 45_000 });
  assertEquals(t.endMs, 45_000);
  assertEquals(t.calls.map((c) => c.cutAfterMs), [null, 25_000]);
  assertEquals(t.r.text, HARD_FAILURE_APOLOGY_GEMINI_CALL_FAILED);
  assertEquals([t.r.hadHardFailure, t.r.failureKind], [true, "transport"]);
  assertEquals(t.alerts.map((a) => a.source), ["ai_proxy_gemini_exhausted"], "the model did fail to answer");
});

Deno.test("without a deadline the same turn runs on, as before", async () => {
  const t = await turn([{ after: 20_000, body: CUES }, "hang"]);
  assertEquals(t.endMs, 70_000);
  assertEquals(t.calls.map((c) => c.cutAfterMs), [null, 25_000, 25_000]);
});

Deno.test("a turn that answers in time is untouched", async () => {
  const t = await turn([{ after: 2_000, body: CUES }, { after: 2_000, body: textReply("Elbows in.") }], { leftMs: 45_000 });
  assertEquals([t.r.text, t.r.hadHardFailure, t.r.failureKind], ["Elbows in.", false, "none"]);
  assertEquals(t.alerts, []);
});

Deno.test("a read tool is cut at the time left; the next round has none: refundable, with its own alert", async () => {
  const t = await turn([{ after: 20_000, body: CUES }], {
    leftMs: 45_000,
    patches: [{ tool: "getFormCues", with: { handler: never, maxLatencyMs: 60_000 } }],
  });
  assertEquals(t.endMs, 45_000);
  assertEquals(t.calls.length, 1);
  assertEquals(t.r.toolCallsLog.map((c) => [c.name, c.status, c.latency_ms]), [["getFormCues", "timeout", 25_000]]);
  assertEquals([t.r.hadHardFailure, t.r.failureKind], [true, "transport"]);
  assertEquals(t.alerts.length, 1);
  assertEquals(t.alerts[0].source, "ai_proxy_turn_deadline");
  assertEquals(
    t.alerts[0].summary,
    "chat: the turn ran out of time — turn time limit reached before a model call",
  );
  assert(t.alerts[0].suggested_action.startsWith("Not a Gemini outage."), t.alerts[0].suggested_action);
});

Deno.test("a read tool keeps its own shorter limit", async () => {
  const t = await turn([{ after: 1_000, body: CUES }, { after: 1_000, body: textReply("ok") }], {
    leftMs: 45_000,
    patches: [{ tool: "getFormCues", with: { handler: never, maxLatencyMs: 2_000 } }],
  });
  assertEquals(t.endMs, 4_000);
  assertEquals(t.r.text, "ok");
});

Deno.test("cut on the LAST round: rounds_exhausted, not refunded, as before", async () => {
  const t = await turn([{ after: 20_000, body: CUES }], {
    leftMs: 45_000,
    maxRounds: 1,
    patches: [{ tool: "getFormCues", with: { handler: never, maxLatencyMs: 60_000 } }],
  });
  assertEquals([t.r.hadHardFailure, t.r.failureKind], [true, "rounds_exhausted"]);
});

Deno.test("a write tool that asks the model itself is cut at the time left, and its late result is never queued", async () => {
  const late = () => new Promise((r) => setTimeout(() => r({ type: "log_set", payload: {} }), 100_000));
  const t = await turn([{ after: 5_000, body: SET }], {
    leftMs: 45_000,
    patches: [{ tool: "logSet", with: { intentBuilder: late } }],
    after: async (time) => await time.tickAsync(200_000),
  });
  assertEquals(t.endMs, 45_000);
  assertEquals(t.r.toolCallsLog.map((c) => c.status), ["failed"]);
  assertEquals([t.r.hadHardFailure, t.r.failureKind], [true, "transport"]);
  assertEquals(t.r.intents, [], "read after the late result arrived");
});

Deno.test("without a deadline a write tool has no limit, as before", async () => {
  const slow = () =>
    new Promise((r) => setTimeout(() => r({ type: "log_set", payload: {} }), 100_000));
  const t = await turn([{ after: 1_000, body: SET }, { after: 1_000, body: textReply("Queued.") }], {
    patches: [{ tool: "logSet", with: { intentBuilder: slow } }],
  });
  assertEquals(t.r.intents.length, 1);
  assertEquals(t.r.text, "Queued.");
});

Deno.test("a queued write survives running out of time: its own text, no apology, no refund", async () => {
  const t = await turn([{ after: 24_000, body: CUES }, { after: 19_000, body: SET }], { leftMs: 45_000 });
  assertEquals([t.calls.length, t.endMs], [2, 43_000], "2 s left: no third call");
  assertEquals(t.r.intents.map((i) => i.type), ["log_set"]);
  assert(t.r.text.includes("queued that below"), t.r.text);
  assertEquals([t.r.hadHardFailure, t.r.failureKind], [false, "none"]);
  assertEquals(t.alerts[0].source, "ai_proxy_turn_deadline");
  assertEquals(t.alerts[0].context_json.hadQueuedIntent, true);
});

Deno.test("a requested completion tile survives running out of time: no apology, no refund", async () => {
  const t = await turn([{ after: 24_000, body: CUES }, { after: 19_000, body: TILE }], {
    leftMs: 45_000,
    capabilities: new Set(["request_completion_tile"]),
  });
  assertEquals(t.calls.length, 2);
  assertEquals(t.r.intents.length, 1);
  assertEquals([t.r.hadHardFailure, t.r.failureKind], [false, "none"]);
});
