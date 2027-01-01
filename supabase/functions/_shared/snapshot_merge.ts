// supabase/functions/_shared/snapshot_merge.ts
//
// user_daily_snapshots.snapshot_json is written by TWO kinds of callers:
// the client (`daily-snapshot`, a wholesale rebuild from Hive on every app
// sync) and several server-side crons that each own ONE key inside the same
// blob (morning-alert's `morning_alert`, rolling-context's semantic-retrieval
// fields, future-prediction's `future_prediction`).
// The cron writers already read-modify-write correctly. The client writer
// did not — it replaced the whole row, so any cron-owned key written earlier
// that day was silently destroyed the next time the client pushed (diagnose
// d8a2f6, recurrence of e4a1b7/OI-98 on a different key).
//
// This merge exists to make the client writer safe: keys the incoming
// payload never mentions survive from the existing row.

/**
 * Merges an incoming client-submitted snapshot over an existing row's
 * snapshot_json. `existing` is spread first so `incoming` wins on any key
 * both sides carry — the client is authoritative for everything it knows
 * about. A key `incoming` never mentions (a server-cron-owned key like
 * `morning_alert`) survives untouched from `existing`.
 */
export function mergeSnapshotJson(
  existing: Record<string, unknown> | null | undefined,
  incoming: Record<string, unknown>,
): Record<string, unknown> {
  return { ...(existing ?? {}), ...incoming };
}

/** What the nightly chat summary (`rolling-context`) writes into the day's row, and nobody else does. */
const NIGHT_KEYS = ["fitness_summary", "fitness_summary_updated_at", "messages_summarized", "messages_kept", "health_facts", "fitness_prose"];

/**
 * [incoming] from an app without the night's keys. A build of before 2026-09-21 sends its own, older copy of the
 * summary, and `incoming` wins the merge: the next night would go on from that copy (OI-748).
 */
export function withoutNightKeys(incoming: Record<string, unknown>): Record<string, unknown> {
  return Object.fromEntries(Object.entries(incoming).filter(([k]) => !NIGHT_KEYS.includes(k)));
}

/** The day's row after an app's push. [existing] is null only when there is no row, never when it could not be read. */
export function mergePush(
  existing: Record<string, unknown> | null | undefined,
  push: Record<string, unknown>,
): Record<string, unknown> {
  return mergeSnapshotJson(existing, withoutNightKeys(push));
}
