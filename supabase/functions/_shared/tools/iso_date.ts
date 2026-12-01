// The ONE real-calendar-date rule for coach tool date fields (moved out of
// swapWorkoutDays.ts, OI-538 Landing 2b B-pass seat C finding 2, so
// scheduleTemplate uses the same rule).
//
// ISO_DATE validates SHAPE only: "2026-02-30" and "2026-13-01" both match it.
// isRealCalendarDate parses as UTC and requires the round-trip
// (year/month/day read back off the constructed Date) to equal the input.
// `new Date(Date.UTC(2026, 1, 30))` silently rolls forward to March 2 rather
// than throwing, which is why a naive `!isNaN(Date.parse(...))` check would
// NOT catch this. Applied via `.refine()` so a failure still produces the
// same `safeParse({success: false})` shape the regex check produces (a Zod
// issue on the field), which tool-loop.ts reports to the model as
// invalid_args, and zodToGemini.ts unwraps.

export const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;

export function isRealCalendarDate(value: string): boolean {
  if (!ISO_DATE.test(value)) return false;
  const [y, m, d] = value.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return (
    dt.getUTCFullYear() === y &&
    dt.getUTCMonth() === m - 1 &&
    dt.getUTCDate() === d
  );
}

export const REAL_DATE_MESSAGE =
  "must be a real calendar date (YYYY-MM-DD), not just the right shape";
