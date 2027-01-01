/**
 * The app's one age rule, server port (AS6d-1, OI-300): lib/core/utils/age_years.dart `ageYearsOn`. Held to the same
 * answers by `_shared/testdata/review_safety_fixture.json` (`review_safety_test.ts`,
 * test/contracts/review_safety_parity_test.dart). Null is NOT adult.
 */
import { isRealCalendarDate } from "./tools/iso_date.ts";

/** An age at or above this is an unreadable date, not a very old user. */
const IMPLAUSIBLE_AGE_YEARS = 120;

/**
 * Whole years of age on the day key `today`, or null when `dob` is missing, no text, no real date, in the future or too
 * long ago. By month and day, so a birthday on 29 February counts as 1 March in a year without one. A time part after
 * the date is ignored.
 */
export function ageYearsOn(dob: unknown, today: string): number | null {
  if (typeof dob !== "string") return null;
  const day = /^(\d{4}-\d{2}-\d{2})(?:$|[T ])/.exec(dob.trim())?.[1];
  if (day === undefined || !isRealCalendarDate(day)) return null;
  const age = Number(today.slice(0, 4)) - Number(day.slice(0, 4)) - (today.slice(5) < day.slice(5) ? 1 : 0);
  return age < 0 || age >= IMPLAUSIBLE_AGE_YEARS ? null : age;
}
