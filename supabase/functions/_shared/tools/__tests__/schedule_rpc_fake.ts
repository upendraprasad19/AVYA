// OI-538 Landing 4b-ii-b: an `rpc` hook for fake_sb.ts that answers the two week-row reads the way the live functions
// do (schedule_day_rows: the asked users' rows inside [p_from, p_to], one page then empty; schedule_day_bounds: the
// first / last listed day per user). Rows: {user_id, day, type, status, completed_at?, template_id?}.
// `override(name, args, nth)` may return an answer (an error, "hang") to replace the default for one call.
// deno-lint-ignore-file no-explicit-any
import type { FakeRpc, FakeRpcAnswer } from "./fake_sb.ts";

export function scheduleRpc(
  weekRows: any[],
  override: (name: string, args: Record<string, unknown>, nth: number) => FakeRpcAnswer | undefined = () => undefined,
): FakeRpc {
  return (name, args, nth) => {
    const o = override(name, args, nth);
    if (o !== undefined) return o;
    const ids = args.p_user_ids as string[];
    const rows = weekRows.filter((r) => ids.includes(r.user_id));
    if (name === "schedule_day_rows") {
      const data = (args.p_offset as number) > 0 ? [] : rows
        .filter((r) => r.day >= (args.p_from as string) && r.day <= (args.p_to as string))
        .map((r) => ({ reason: null, workout_name: null, template_id: null, completed_at: null, ...r }));
      return { data, error: null };
    }
    if (name === "schedule_day_bounds") {
      const data = ids.filter((u) => rows.some((r) => r.user_id === u)).map((u) => {
        const days = rows.filter((r) => r.user_id === u).map((r) => r.day).sort();
        return { user_id: u, first_day: days[0], last_day: days.at(-1), skipped_weeks: 0, manifest_skipped: false };
      });
      return { data, error: null };
    }
    return { data: null, error: { message: `unexpected rpc ${name}` } };
  };
}
