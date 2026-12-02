import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { NON_WORKOUT_STATUSES } from "./workout_statuses.ts";

async function read(rel: string): Promise<string> {
  return await Deno.readTextFile(new URL(rel, import.meta.url));
}

// Statuses the rank completion rate skips: `SKIPPED_STATUSES` in schedule_completion.ts (OI-538 Landing 4b-i moved
// the rank cron onto it; rank_engine.ts no longer reads a schedule).
function rankEngineSkipSet(src: string): Set<string> {
  const m = /SKIPPED_STATUSES[^=]*=\s*new Set\(\[([^\]]*)\]\)/.exec(src);
  assert(m, "schedule_completion SKIPPED_STATUSES not found");
  return new Set([...m![1].matchAll(/"([a-z_]+)"/g)].map((x) => x[1]));
}

// Client `invisibleScheduleStatuses` literal set.
function clientInvisibleSet(src: string): Set<string> {
  const m = /invisibleScheduleStatuses\s*=\s*\{([^}]*)\}/.exec(src);
  assert(m, "invisibleScheduleStatuses not found");
  return new Set([...m![1].matchAll(/'([a-z_]+)'/g)].map((x) => x[1]));
}

Deno.test("parity: tool set ⊇ rank_engine skip set ⊇ client invisibleScheduleStatuses", async () => {
  const rank = rankEngineSkipSet(await read("./schedule_completion.ts"));
  const client = clientInvisibleSet(await read("../../../lib/core/services/workout_schedule_read_service.dart"));
  assert(client.size >= 2, "client set parsed empty");
  for (const s of client) assert(rank.has(s), `rank_engine must skip client-invisible status '${s}'`);
  for (const s of rank) assert(NON_WORKOUT_STATUSES.has(s), `tool set must exclude rank_engine-skipped status '${s}'`);
});

Deno.test("deliberate tool-only additions: skipped (and null, handled by the caller)", async () => {
  const rank = rankEngineSkipSet(await read("./schedule_completion.ts"));
  const toolOnly = [...NON_WORKOUT_STATUSES].filter((s) => !rank.has(s));
  assertEquals(toolOnly, ["skipped"]);
});
