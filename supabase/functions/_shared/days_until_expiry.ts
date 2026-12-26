// OI-597 (rule 25, coach and app use one rule): the port of the app's "days left on PRO" rule and its words
// (lib/core/utils/days_until_expiry.dart `daysUntilExpiryAt` / `expiryDaysText`), read by expiry-reminder.
// Pinned by testdata/days_until_expiry_fixture.json, which the Dart test
// test/contracts/days_until_expiry_parity_test.dart reads too.

const MS_PER_DAY = 86_400_000;

/// Whole days from `nowMs` until `endMs`, truncated toward zero as Dart's `Duration.inDays`, never negative.
/// `Math.max` also turns a `-0` (a sub-day past end) into `0`.
export function daysUntilExpiryAt(endMs: number, nowMs: number): number {
  return Math.max(0, Math.trunc((endMs - nowMs) / MS_PER_DAY));
}

/// The app banner's words for `days` left: `in 0 days`, `in 1 day`, `in 2 days`.
export function expiryDaysText(days: number): string {
  return `in ${days} ${days === 1 ? "day" : "days"}`;
}
