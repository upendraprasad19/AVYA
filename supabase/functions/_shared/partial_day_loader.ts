// supabase/functions/_shared/partial_day_loader.ts
//
// IO half of the partial-day reminder count (coach workout parity 2, OI-492).
// One `user_schedule_weeks` read (this IST week's row, today's key only), one
// `user_workout_plan` read (the manifest, only for users whose week row has a
// today row) and one `workout_log_exercises` read per user chunk, all bounded
// through fetchAllByIds and scoped with `.in("user_id", chunk)`; the pure rule
// lives in partial_day_count.ts. OI-530 Landing C: the week rows are the
// schedule's only cloud copy (the `user_progress.plan_json` read and its env
// switch are gone), and a week row counts only when the plan row's `weeks`
// manifest lists its Monday, as in every client reader (B-pass seat B finding 1:
// a week that lost all its local keys is not pushed again, it only leaves the
// manifest, so its old row stays in the table).
//
// This is ENRICHMENT of a push message, not an exclusion set: any failure is
// caught INSIDE the loader and degrades to an empty map (every caller then
// sends today's line), unlike the callers' own exclusion reads, which throw.

import { fetchAllByIds } from "./paged_fetch.ts";
import { workoutLogIdForDate } from "./uuid_v5.ts";
import { istMondayDateStr } from "./ist_date.ts";
import {
  countPartialDay,
  type PartialDayInfo,
  partialDayKillSwitchOn,
  partialDayWorkoutName,
} from "./partial_day_count.ts";

export type { PartialDayInfo } from "./partial_day_count.ts";

export interface LoaderDeps {
  /** Per-user rule; default = countPartialDay + partialDayWorkoutName. */
  computeUser: (
    todayRow: unknown,
    names: ReadonlySet<string>,
  ) => PartialDayInfo | null;
  workoutLogIdForDate: (istDate: string) => Promise<string>;
}

/** The default per-user rule. */
export function defaultComputeUser(
  todayRow: unknown,
  names: ReadonlySet<string>,
): PartialDayInfo | null {
  const pd = countPartialDay(todayRow, names);
  if (!pd) return null;
  return { ...pd, workoutName: partialDayWorkoutName(todayRow) };
}

export function realLoaderDeps(): LoaderDeps {
  return {
    computeUser: defaultComputeUser,
    workoutLogIdForDate,
  };
}

function errName(e: unknown): string {
  return e instanceof Error ? e.name : "unknown";
}

/**
 * Users with a partial coach day today, keyed by user id. An absent key means
 * "cannot count" (no plan row, nothing logged, all logged, stale plan, read
 * failure, kill switch): the caller keeps today's line.
 */
export async function loadPartialDays(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
  deps: LoaderDeps = realLoaderDeps(),
): Promise<Map<string, PartialDayInfo>> {
  const out = new Map<string, PartialDayInfo>();
  if (userIds.length === 0) return out;

  try {
    if (partialDayKillSwitchOn(Deno.env.get("DISABLE_PARTIAL_DAY_REMINDER"))) {
      return out;
    }

    const ids = [...new Set(userIds)];
    const workoutLogId = await deps.workoutLogIdForDate(todayIST); // once, BEFORE the chunk callback

    // Today's row from this IST week's week row. The Monday comes from `todayIST` itself (noon IST of that day), so it
    // can never name a different week than the caller's today. A failed read reaches the outer catch: no counts for
    // anyone (the week rows are the only copy since OI-530 Landing C; the plan_json fallback is gone).
    const monday = istMondayDateStr(new Date(`${todayIST}T12:00:00+05:30`));
    const weekRows = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase.from("user_schedule_weeks").select(
          `user_id, week_start, today_row:days->schedule_${todayIST}`,
        ).in("user_id", chunk).eq("week_start", monday),
      ids,
      { orderBy: "user_id", label: "partial-day week" },
    );
    const todayRowByUser = new Map<string, unknown>();
    for (const r of weekRows) {
      const uid = r.user_id;
      if (typeof uid !== "string" || todayRowByUser.has(uid)) continue;
      if (r.today_row !== undefined && r.today_row !== null) todayRowByUser.set(uid, r.today_row);
    }

    // The manifest: a week row the user's plan row does not list is not live (the push removes a week from readers by
    // leaving it out of `weeks`, never by deleting the row). No plan row = nothing listed.
    const withToday = [...todayRowByUser.keys()];
    const listed = new Set<string>();
    if (withToday.length > 0) {
      const planRows = await fetchAllByIds<Record<string, unknown>>(
        (chunk) => supabase.from("user_workout_plan").select("user_id, weeks").in("user_id", chunk),
        withToday,
        { orderBy: "user_id", label: "partial-day plan row" },
      );
      for (const r of planRows) {
        if (typeof r.user_id === "string" && Array.isArray(r.weeks) && r.weeks.includes(monday)) listed.add(r.user_id);
      }
    }
    for (const uid of withToday) {
      if (!listed.has(uid)) todayRowByUser.delete(uid);
    }
    console.log(`[partial-day] week-rows users=${todayRowByUser.size} unlisted=${withToday.length - todayRowByUser.size}`);

    const wleRows = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase
          .from("workout_log_exercises")
          .select("id, user_id, exercise_id, exercise_name")
          .in("user_id", chunk)
          .eq("workout_log_id", workoutLogId)
          .is("deleted_at", null),
      ids,
      { orderBy: "id", label: "partial-day wle" },
    );

    // Group by the row's own user_id; only REQUESTED ids are ever read back.
    const namesByUser = new Map<string, Set<string>>();
    for (const r of wleRows) {
      const uid = r.user_id;
      if (typeof uid !== "string") continue;
      const name = typeof r.exercise_name === "string" && r.exercise_name.length > 0
        ? r.exercise_name
        : r.exercise_id;
      if (typeof name !== "string" || name.length === 0) continue;
      let set = namesByUser.get(uid);
      if (!set) namesByUser.set(uid, set = new Set<string>());
      set.add(name);
    }

    let counted = 0;
    let nullCount = 0;
    let threw = 0;
    for (const uid of ids) {
      const todayRow = todayRowByUser.get(uid);
      if (todayRow === undefined) {
        nullCount++;
        continue;
      }
      try {
        const info = deps.computeUser(todayRow, namesByUser.get(uid) ?? new Set<string>());
        if (info) {
          out.set(uid, info);
          counted++;
        } else {
          nullCount++;
        }
      } catch {
        nullCount++;
        threw++;
      }
    }

    console.log(`[partial-day] users=${ids.length} counted=${counted} null=${nullCount}`);
    if (threw > 0) console.log(`[partial-day] count-threw=${threw}`);
    return out;
  } catch (e) {
    console.error(`[partial-day] read failed: ${errName(e)}`);
    return new Map<string, PartialDayInfo>();
  }
}
