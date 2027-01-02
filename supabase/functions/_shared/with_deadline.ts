/**
 * A soft deadline for a read (moved here from `tools/progress/getPromotionStatus.ts` by OI-538 Landing 4e-ii-b so one
 * tool does not import another; that module re-exports it).
 */

/** `promise`, or `fallback` once `ms` passed; the timer is cleared either way. The promise itself keeps running. */
export async function withDeadline<T, F>(promise: Promise<T>, ms: number, fallback: F): Promise<T | F> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      promise,
      new Promise<F>((resolve) => {
        timer = setTimeout(() => resolve(fallback), Math.max(0, ms));
      }),
    ]);
  } finally {
    if (timer !== undefined) clearTimeout(timer);
  }
}
