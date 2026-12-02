import { istDateStr } from "../_shared/ist_date.ts";

export function buildReengagementMessage(firstName: string | null): string {
  const greeting = firstName ? `${firstName} — ` : "";
  return `${greeting}haven't heard from you in a few days. Everything okay? No judgment — just tell me what happened and we reset.`;
}

/**
 * The IST date `days` days before `nowMs` (OI-538 Landing 4c): the silent-candidate RPC compares it with IST date keys
 * (`workout_logs.date`, `nutrition_logs.date`), so it must be an IST date too. It was the UTC date of the same instant
 * (`toISOString().slice(0, 10)`), one day early between 18:30 and 24:00 UTC; the 06:30 UTC cron never saw a
 * difference, a manual run in that window did.
 */
export function reengagementCutoffDate(nowMs: number, days: number): string {
  return istDateStr(new Date(nowMs - days * 86_400_000));
}
