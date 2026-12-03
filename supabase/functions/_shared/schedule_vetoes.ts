/**
 * What the cloud week row may not know yet (OI-538 Landing 4a hermes folds H-1 / H-2, plan
 * docs/plans/2026-12-01-coach-parity-l4.md "Hermes folds").
 *
 * The week rows (`user_schedule_weeks`) are pushed only with a plan push (`_syncWorkoutPlan`), so a day edit made
 * since then (`markCompleted`, `markSkipped`, a template delete) is not in them yet. Two reads that ARE pushed at once
 * fill the gap, and each can only make a push quieter:
 *   - `scheduled_workouts` (the fan-out sends every day row with the local row's own status, `sync_workout.dart:2301`):
 *     today's status VETOES a planned day (not `planned` and not null = not planned), and the status of a user's own
 *     `last_workout_date` reading `completed` lets that day count as completed while the week row still reads it
 *     `planned` or has no row (`streak_fresh.ts`).
 *   - `workout_templates` with `deleted_at` set, read as the app reads them (`sync_workout.dart:1962-1967`): a day
 *     whose `template_id` is `tmpl_<uuid>` naming one of them is a ghost (the app's `isGhostScheduleEntry`,
 *     `plan_integrity_reconciler.dart:69-77`, with `cloudIdFromKey`, `template_identity.dart:28-33`).
 *
 * Read per 100-user chunk, each chunk retried ONCE about 2 s later (hermes delta seat C F1, as the schedule read); a
 * chunk whose read still fails puts its users in `failedUsers` and the callers send them nothing. The deleted-template
 * read asks only for the template ids the asked days name (seat C F4), and is skipped when they name none.
 * Only the asked (user, date) pairs are kept: the `.in("scheduled_date", ...)` filter is a cross product.
 */

import { fetchAllByIds } from "./paged_fetch.ts";
import { SCHEDULE_ROWS_RETRY_MS, type ScheduleDayRow } from "./schedule_rows.ts";

export const VETO_CHUNK_USERS = 100;

export interface DayVetoAsk {
  userId: string;
  /** IST date keys whose `scheduled_workouts` status this caller needs for this user. */
  dates: string[];
  /** The `template_id`s of this user's asked days (raw; only `tmpl_<uuid>` keys are read). */
  templateIds?: Array<string | null>;
}

export interface DayVetoes {
  /** `${user_id}|${scheduled_date}` -> every status read for that pair (null for a null status). */
  statuses: Map<string, Array<string | null>>;
  /** user id -> the cloud ids of that user's deleted templates (only when templates were asked). */
  deletedTemplates: Map<string, Set<string>>;
  /** Users of a chunk whose read failed: send them nothing. */
  failedUsers: Set<string>;
  /**
   * Only with `withCompletedAt` (OI-538 Landing 4e-ii-b): the same pairs as `statuses`, each row's `completed_at` in
   * the same order (null when absent or not a string).
   */
  completedAts?: Map<string, Array<string | null>>;
}

const UUID = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

/** The app's `cloudIdFromKey`: the uuid of a `tmpl_<uuid>` key, else null (case kept, as the app keeps it). */
export function cloudIdFromKey(key: unknown): string | null {
  if (typeof key !== "string" || !key.startsWith("tmpl_")) return null;
  const candidate = key.substring(5);
  return UUID.test(candidate) ? candidate : null;
}

const pair = (userId: string, date: string) => `${userId}|${date}`;

/** A row read for (user, date) whose status is neither null nor `planned`: that day is not planned. */
export function vetoedByCloudStatus(v: DayVetoes, userId: string, date: string): boolean {
  const s = v.statuses.get(pair(userId, date));
  return s !== undefined && s.some((x) => x !== null && x !== "planned");
}

/** Every row read for (user, date) reads `completed` (at least one): the day was completed on the device. */
export function completedInCloud(v: DayVetoes, userId: string, date: string): boolean {
  const s = v.statuses.get(pair(userId, date));
  return s !== undefined && s.length > 0 && s.every((x) => x === "completed");
}

/** The rows read for (user, date): statuses and (only with `withCompletedAt`) their `completed_at`s; none = undefined. */
export function cloudRowsOf(
  v: DayVetoes,
  userId: string,
  date: string,
): { statuses: Array<string | null>; completedAts: Array<string | null> } | undefined {
  const statuses = v.statuses.get(pair(userId, date));
  if (statuses === undefined) return undefined;
  return { statuses, completedAts: v.completedAts?.get(pair(userId, date)) ?? [] };
}

/** The day names a template the user deleted (the app's `isGhostScheduleEntry`). */
export function isGhostDay(v: DayVetoes, userId: string, row: ScheduleDayRow | undefined): boolean {
  const id = cloudIdFromKey(row?.template_id);
  return id !== null && (v.deletedTemplates.get(userId)?.has(id) ?? false);
}

/** Reads the statuses of the asked pairs, and (with `templates`) each asked user's deleted templates. */
export async function loadDayVetoes(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  asks: DayVetoAsk[],
  opts: { label: string; retryDelayMs?: number; withCompletedAt?: boolean },
): Promise<DayVetoes> {
  const withCompletedAt = opts.withCompletedAt === true;
  const out: DayVetoes = { statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set() };
  if (withCompletedAt) out.completedAts = new Map();
  const wanted = new Set<string>();
  const byUser = new Map<string, Set<string>>();
  const templatesByUser = new Map<string, Set<string>>();
  for (const a of asks) {
    if (typeof a.userId !== "string" || a.userId.length === 0) continue;
    const ds = byUser.get(a.userId) ?? new Set<string>();
    for (const d of a.dates) {
      ds.add(d);
      wanted.add(pair(a.userId, d));
    }
    byUser.set(a.userId, ds);
    const ts = templatesByUser.get(a.userId) ?? new Set<string>();
    for (const t of a.templateIds ?? []) {
      const id = cloudIdFromKey(t);
      if (id !== null) ts.add(id);
    }
    templatesByUser.set(a.userId, ts);
  }
  const delay = opts.retryDelayMs ?? SCHEDULE_ROWS_RETRY_MS;
  const ids = [...byUser.keys()];
  for (let i = 0; i < ids.length; i += VETO_CHUNK_USERS) {
    const chunk = ids.slice(i, i + VETO_CHUNK_USERS);
    const dates = [...new Set(chunk.flatMap((u) => [...byUser.get(u)!]))].sort();
    const templateIds = [...new Set(chunk.flatMap((u) => [...templatesByUser.get(u)!]))].sort();
    for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const statuses = new Map<string, Array<string | null>>();
      const completedAts = new Map<string, Array<string | null>>();
      if (dates.length > 0) {
        const rows = await fetchAllByIds<Record<string, unknown>>(
          (c) =>
            supabase.from("scheduled_workouts")
              .select(withCompletedAt ? "user_id, scheduled_date, status, completed_at" : "user_id, scheduled_date, status")
              .in("user_id", c)
              .in("scheduled_date", dates),
          chunk,
          { orderBy: "id", label: `${opts.label} scheduled-status` },
        );
        for (const r of rows) {
          if (typeof r.user_id !== "string" || typeof r.scheduled_date !== "string") continue;
          const k = pair(r.user_id, r.scheduled_date.slice(0, 10));
          if (!wanted.has(k)) continue;
          const list = statuses.get(k) ?? [];
          list.push(typeof r.status === "string" ? r.status : null);
          statuses.set(k, list);
          if (withCompletedAt) {
            const at = completedAts.get(k) ?? [];
            at.push(typeof r.completed_at === "string" ? r.completed_at : null);
            completedAts.set(k, at);
          }
        }
      }
      const deleted = new Map<string, Set<string>>();
      if (templateIds.length > 0) {
        const rows = await fetchAllByIds<Record<string, unknown>>(
          (c) =>
            supabase.from("workout_templates").select("id, user_id, deleted_at").in("user_id", c)
              .in("id", templateIds).not("deleted_at", "is", null),
          chunk,
          { orderBy: "id", label: `${opts.label} deleted-templates` },
        );
        for (const r of rows) {
          if (typeof r.user_id !== "string" || typeof r.id !== "string" || r.deleted_at == null) continue;
          const set = deleted.get(r.user_id) ?? new Set<string>();
          set.add(r.id);
          deleted.set(r.user_id, set);
        }
      }
      for (const [k, v] of statuses) out.statuses.set(k, v);
      if (out.completedAts) for (const [k, v] of completedAts) out.completedAts.set(k, v);
      for (const [k, v] of deleted) out.deletedTemplates.set(k, v);
      break;
    } catch (e) {
      console.error(
        `[${opts.label}] veto read failed for ${chunk.length} users (attempt ${attempt + 1} of 2): ` +
          `${e instanceof Error ? e.name : "unknown"}`,
      );
      if (attempt === 0) {
        if (delay > 0) await new Promise((r) => setTimeout(r, delay));
        continue;
      }
      for (const u of chunk) out.failedUsers.add(u);
    }
    }
  }
  return out;
}
