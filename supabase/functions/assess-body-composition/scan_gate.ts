// The server's record of body-fat photo estimates (body_fat_scans): reserve before the AI call, then keep the result
// or give the reservation back. The rules are in the two SQL functions; this only makes sure every path ends one.

// deno-lint-ignore no-explicit-any
export type ScanDb = { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: any; error: unknown }> };

export type Reservation = {
  outcome: "ok" | "free_used" | "rate_limited" | "in_progress" | "too_many";
  token: string | null;
  result: Record<string, unknown> | null;
  counted_at: string | null;
};

/** `failed`: the work answered without a result (nothing is used up). */
export type Work<T> = { result: Record<string, unknown> } | { failed: T };

/**
 * Null: the reservation could not be read. `refused`: it was not given. `failed`: the work said so, the reservation is
 * released. `lost`: the answer was good but could not be kept, which must not be told as a success (a free estimate
 * would not count). A throw from `work` releases and is rethrown.
 */
export async function runReserved<T>(
  db: ScanDb,
  userId: string,
  pro: boolean,
  legacyLast: string | null,
  work: () => Promise<Work<T>>,
): Promise<null | { refused: Reservation } | { failed: T } | { lost: true } | { result: Record<string, unknown> }> {
  const reserved = await db.rpc("body_fat_scan_reserve", { p_uid: userId, p_pro: pro, p_legacy_last: legacyLast });
  const row = (Array.isArray(reserved.data) ? reserved.data[0] : reserved.data) as Reservation | null | undefined;
  if (reserved.error || !row) {
    console.error("[assess-body-composition] reserve failed", reserved.error);
    return null;
  }
  if (row.outcome !== "ok" || !row.token) return { refused: row };
  const finish = (result: Record<string, unknown> | null) =>
    db.rpc("body_fat_scan_finish", { p_uid: userId, p_token: row.token, p_pro: pro, p_result: result });
  let ended = false;
  try {
    const done = await work();
    if ("failed" in done) return done;
    ended = true;
    const kept = await finish(done.result);
    if (!kept.error && kept.data === true) return done;
    console.error("[assess-body-composition] finish failed", kept.error);
    return { lost: true };
  } finally {
    if (!ended) {
      const released = await finish(null);
      if (released.error) console.error("[assess-body-composition] release failed", released.error);
    }
  }
}
