// OI-650 (docs/plans/coach-one-rule-batch5.md, PR 2): runToolLoop forces the asked tool on round 0 only,
// and only when this request offers that tool.
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { httpError, installFakeFetch, okText, okToolCall } from "./gemini_fake_fetch.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { runToolLoop } = await import("./tool-loop.ts");
const { _resetForcedFunctionRefusedForTest } = await import("./gemini.ts");
import type { ToolContext } from "./tools/types.ts";

const ctx = (isPro: boolean): ToolContext => ({ userId: "u", isPro, sb: null as any, requestId: "r" });
const mode = (c: { body: any }) => c.body.toolConfig.functionCallingConfig;
const ANY = { mode: "ANY", allowedFunctionNames: ["suggestMeal"] };
const AUTO = { mode: "AUTO" };

async function run(isPro: boolean, forceFirstTool: string | null | undefined, script = [
  okToolCall("logSet", { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 }),
  okText("done"),
]) {
  _resetForcedFunctionRefusedForTest();
  const { calls, restore } = installFakeFetch(script);
  const logs: string[] = [];
  const realLog = console.log;
  console.log = (...a: unknown[]) => logs.push(a.join(" "));
  try {
    const result = await runToolLoop({
      systemPrompt: "you are The Captain",
      userMessage: "what should I eat for dinner?",
      ctx: ctx(isPro),
      model: "gemini-3.1-flash-lite",
      ...(forceFirstTool === undefined ? {} : { forceFirstTool }),
    });
    return { calls, result, forcedLogs: logs.filter((l) => l.includes("forced_first_tool=")) };
  } finally {
    console.log = realLog;
    restore();
    _resetForcedFunctionRefusedForTest();
  }
}

Deno.test("forced first tool: round 0 is mode ANY with the one name, every later round AUTO", async () => {
  const { calls, result, forcedLogs } = await run(true, "suggestMeal");
  assertEquals(calls.length, 2);
  assertEquals(calls.map(mode), [ANY, AUTO]);
  assertEquals(result.text, "done");
  assertEquals(forcedLogs, ["[tool-loop] forced_first_tool=applied request_id=r"]);
});

Deno.test("forced first tool: no option (or null) is AUTO on every round, and nothing is logged", async () => {
  for (const opt of [undefined, null]) {
    const { calls, forcedLogs } = await run(true, opt);
    assertEquals(calls.map(mode), [AUTO, AUTO]);
    assertEquals(forcedLogs, []);
  }
});

Deno.test("forced first tool: a tool this request does not offer is never named (a free caller, an unknown name)", async () => {
  const free = await run(false, "suggestMeal");
  assertEquals(free.calls.map(mode), [AUTO, AUTO]);
  assertEquals(free.forcedLogs, []);
  // sanity: the free list really lacks the tool, the PRO list has it
  const offered = (c: { body: any }) => c.body.tools[0].functionDeclarations.some((d: any) => d.name === "suggestMeal");
  assertEquals(offered(free.calls[0]), false);
  assertEquals(offered((await run(true, null)).calls[0]), true);
  const unknown = await run(true, "noSuchTool");
  assertEquals(unknown.calls.map(mode), [AUTO, AUTO]);
});

Deno.test("forced first tool: a refused forced call is answered unforced, the user still gets the answer, the log says not_applied", async () => {
  const { calls, result, forcedLogs } = await run(true, "suggestMeal", [httpError(400), okText("here are some ideas")]);
  assertEquals(calls.map(mode), [ANY, AUTO]);
  assertEquals(result.text, "here are some ideas");
  assertEquals(result.hadHardFailure, false);
  assertEquals(forcedLogs, ["[tool-loop] forced_first_tool=not_applied request_id=r"]);
});

// ---------- B-pass finding 4: the forced round really calls suggestMeal ----------

Deno.test("forced first tool: a forced suggestMeal call with invalid args is told to the model, and the user still gets an answer", async () => {
  const { calls, result } = await run(true, "suggestMeal", [
    okToolCall("suggestMeal", { remainingKcal: 5 }), // below the schema's 50
    okText("You have reached today's target."),
  ]);
  assertEquals(calls.map(mode), [ANY, AUTO]);
  assertEquals(result.text, "You have reached today's target.");
  assertEquals(result.hadHardFailure, false);
  assertEquals(result.toolCallsLog.map((c: any) => `${c.name}:${c.status}`), ["suggestMeal:invalid_args"]);
  // the model saw why: the function response of round 1 carries the refusal
  const last = calls[1].body.contents[calls[1].body.contents.length - 1];
  assertEquals(JSON.stringify(last).includes("invalid_args"), true);
});

Deno.test("forced first tool: a forced suggestMeal call whose handler throws still ends in an answer, not an apology", async () => {
  // ctx.sb is null in this file, so the handler throws on its first read.
  const { calls, result } = await run(true, "suggestMeal", [
    okToolCall("suggestMeal", { remainingKcal: 600 }),
    okText("I could not read the food list just now."),
  ]);
  assertEquals(calls.map(mode), [ANY, AUTO]);
  assertEquals(result.text, "I could not read the food list just now.");
  assertEquals(result.hadHardFailure, false);
  assertEquals(result.toolCallsLog.length, 1);
  assertEquals(result.toolCallsLog[0].name, "suggestMeal");
  assertEquals(result.toolCallsLog[0].status === "ok", false);
});
