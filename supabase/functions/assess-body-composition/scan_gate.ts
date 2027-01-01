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
  work: () => Promise<Work<T>>,
): Promise<null | { refused: Reservation } | { failed: T } | { lost: true } | { result: Record<string, unknown> }> {
  const reserved = await db.rpc("body_fat_scan_reserve", { p_uid: userId, p_pro: pro, p_legacy_last: null });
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
    // A result the database refuses must not hold the reservation for 5 minutes. Harmless if the first call did
    // commit: the token is cleared by then.
    if (kept.error) await finish(null);
    return { lost: true };
  } finally {
    if (!ended) {
      const released = await finish(null);
      if (released.error) console.error("[assess-body-composition] release failed", released.error);
    }
  }
}

export type Refusal = { status: number; body: Record<string, unknown> };

/** Over this an image is refused before anything is reserved (about 6 MB; a web PNG is not re-encoded). */
export const MAX_IMAGE_CHARS = 8_000_000;

/** What is refused before the reservation. `age` is null when the profile states no usable date of birth. */
export function refusalBeforeScan(pro: boolean, useFree: unknown, age: number | null, image: unknown): Refusal | null {
  // A free user gets ONE estimate and must ask for it: an old app, or one that still believes it is PRO, is answered
  // as before.
  if (!pro && useFree !== true) return { status: 403, body: { error: "PRO required", code: "pro_required" } };
  if (!pro && (age === null || age < 18)) {
    const error = age === null
      ? "Add your date of birth in Edit Profile to use the photo estimate."
      : "The photo estimate is for adults.";
    return { status: 403, body: { error, code: "not_available" } };
  }
  if (!image || typeof image !== "string") return { status: 400, body: { error: "Missing image_base64" } };
  if (image.length > MAX_IMAGE_CHARS) return { status: 413, body: { error: "Photo too large", code: "unsuitable_image" } };
  return null;
}

/** The next IST midnight after [now] (IST is UTC+5:30, no summer time): when the daily limit starts again. */
export function nextIstMidnight(now: Date): string {
  const ist = 19_800_000;
  const day = 86_400_000;
  return new Date((Math.floor((now.getTime() + ist) / day) + 1) * day - ist).toISOString();
}

/** The answer to a reservation the database did not give. */
export function refusalFor(pro: boolean, r: Reservation, now = new Date()): Refusal {
  if (r.outcome === "free_used") {
    return { status: 403, body: { error: "Your free estimate is used.", code: "free_used", result: r.result } };
  }
  if (r.outcome === "rate_limited") {
    return {
      status: 429,
      body: {
        error: "That is all 3 estimates for today. Try again tomorrow.",
        code: "rate_limited",
        next_allowed_at: nextIstMidnight(now),
        result: r.result,
      },
    };
  }
  if (r.outcome === "in_progress") {
    return { status: 429, body: { error: "An estimate is already running.", code: "in_progress" } };
  }
  // A free account can be at its 15 tries in all, so "tomorrow" is not promised to it.
  const when = pro ? "tomorrow" : "later";
  return { status: 429, body: { error: `Too many tries. Try again ${when}, or type your body fat.`, code: "too_many" } };
}
