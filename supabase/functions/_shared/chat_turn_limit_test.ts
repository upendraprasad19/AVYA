// Deno tests for _shared/chat_turn_limit.ts (scale 2c, docs/plans/scale2c-coach-deadline.md).
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/chat_turn_limit_test.ts

import { assert, assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { FakeTime } from "https://deno.land/std@0.224.0/testing/time.ts";
import {
  chatDeadlineAt,
  isChatTurnLimitDisabled,
  timeLeftMs,
  withinTime,
} from "./chat_turn_limit.ts";

const S = 1_000;
const T0 = 1_800_000_000_000;

Deno.test("deadline: 45 s from the request; at least 20 s for the loop; never past 60 s", () => {
  const at = (beforeLoopS: number) => (chatDeadlineAt(T0, T0 + beforeLoopS * S) - T0) / S;
  assertEquals(at(0), 45);
  assertEquals(at(3), 45);
  assertEquals(at(25), 45, "the two rules meet here");
  assertEquals(at(30), 50, "a slow database: the model still gets 20 s");
  assertEquals(at(40), 60);
  assertEquals(at(55), 60, "the cap: the phone waits 75 s");
  assertEquals(at(70), 60, "already over: no time left at all");
});

Deno.test("the longest turn ends well before the phone gives up (CoachCallBudget.chatTimeout)", async () => {
  const dart = await Deno.readTextFile(
    new URL("../../../lib/core/services/coach_call_budget.dart", import.meta.url),
  );
  const m = dart.match(/Duration chatTimeout = Duration\(seconds: (\d+)\)/);
  assert(m, "chatTimeout not found");
  assert(chatDeadlineAt(0, 1e9) + 10 * S <= Number(m[1]) * S, "10 s for the refund and the reply");
});

Deno.test("kill switch: exactly \"true\"", () => {
  const NAME = "DISABLE_CHAT_TURN_LIMIT";
  try {
    for (const [v, off] of [[null, false], ["1", false], ["TRUE", false], ["true", true]] as const) {
      if (v === null) Deno.env.delete(NAME);
      else Deno.env.set(NAME, v);
      assertEquals(isChatTurnLimitDisabled(), off, String(v));
    }
  } finally {
    Deno.env.delete(NAME);
  }
});

Deno.test("timeLeftMs: no deadline is no limit", () => {
  using _time = new FakeTime(T0);
  assertEquals(timeLeftMs(undefined), Infinity);
  assertEquals(timeLeftMs(T0 + 5), 5);
  assertEquals(timeLeftMs(T0 - 5), -5);
});

Deno.test("withinTime: in time, too late, no time (not started), no limit (no timer), a throwing work", async () => {
  using time = new FakeTime(T0);
  const after = (ms: number, v: string) => () => new Promise<string>((r) => setTimeout(() => r(v), ms));

  const ok = withinTime(100, after(50, "a"));
  await time.tickAsync(60);
  assertEquals(await ok, "a");

  const late = assertRejects(() => withinTime(100, after(500, "b")), Error, "tool_timeout");
  await time.tickAsync(100);
  await late;

  let started = false;
  await assertRejects(
    () => withinTime(0, () => { started = true; }),
    Error,
    "tool_timeout",
  );
  assertEquals(started, false);

  const free = withinTime(Infinity, after(200_000, "c"));
  await time.tickAsync(200_000);
  assertEquals(await free, "c");

  await assertRejects(() => withinTime(100, () => { throw new Error("boom"); }), Error, "boom");
  assertEquals(withinTime(100, () => 7) instanceof Promise, true);
});

Deno.test("withinTime: no limit starts no timer (setTimeout(Infinity) fires after 1 ms)", async () => {
  const original = globalThis.setTimeout;
  const delays: unknown[] = [];
  // deno-lint-ignore no-explicit-any
  (globalThis as any).setTimeout = (_cb: unknown, ms: unknown) => {
    delays.push(ms);
    return 0;
  };
  try {
    assertEquals(await withinTime(Infinity, () => "d"), "d");
    assertEquals(delays, []);
    assertEquals(await withinTime(9, () => "e"), "e");
    assertEquals(delays, [9], "the spy does see a limit");
  } finally {
    globalThis.setTimeout = original;
  }
});
