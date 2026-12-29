/**
 * Who is on a sick day today (first month 3b): `user_sick_days.days` holds the IST date, not ended. For the reminders
 * that read no schedule; the others ask `isMutedDay` of the day's row.
 */
import { fetchAllByIds } from "./paged_fetch.ts";

/** Never throws: a failed read mutes nobody, and says so in the log. */
export async function fetchSickToday(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
): Promise<Set<string>> {
  try {
    return await fetchSickTodayOrThrow(supabase, userIds, todayIST);
  } catch (e) {
    console.error(`[sick-today] read failed: ${e instanceof Error ? e.name : "unknown"}`);
    return new Set();
  }
}

/** The same for a message that had better not go than go to somebody who is sick. */
export async function fetchSickTodayOrThrow(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
): Promise<Set<string>> {
  const rows = await fetchAllByIds<{ user_id: string }>(
    (chunk) =>
      supabase
        .from("user_sick_days")
        .select("user_id")
        .in("user_id", chunk)
        .contains("days", { [todayIST]: {} })
        .not("days", "cs", JSON.stringify({ [todayIST]: { e: true } })),
    userIds,
    { orderBy: "user_id", label: "sick-today" },
  );
  return new Set(rows.map((r) => r.user_id));
}
