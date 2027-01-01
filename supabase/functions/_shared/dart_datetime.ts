// supabase/functions/_shared/dart_datetime.ts
//
// Dart `DateTime.tryParse(text)?.microsecondsSinceEpoch` for a server port of an app rule that compares timestamps
// as Dart instants (OI-538 Landing 4d-ii, diagnose 7b3e9d: the restore's `_instant` in `exlog_restore_rules.dart`).
// `Date.parse` is not the same rule: it keeps milliseconds only and accepts other spellings.
//
// The format is Dart SDK `DateTime._parseFormat`, byte for byte; `_shared/strip_day.ts` carries the same pattern for
// its IST-date parse (4a) and `dart_datetime_test.ts` pins the two patterns equal, so neither can drift alone.
// Fraction digits: Dart keeps the first six (microseconds) and drops the rest. A value with no zone is the device's
// local time in the app; the server reads it as IST wall time (the app's market; stated as in `strip_day.ts`).

export const DART_PARSE_FORMAT_SOURCE = "^([+-]?\\d{4,6})-?(\\d\\d)-?(\\d\\d)" +
  "(?:[ T](\\d\\d)(?::?(\\d\\d)(?::?(\\d\\d)(?:[.,](\\d+))?)?)?" +
  "( ?[zZ]| ?([-+])(\\d\\d)(?::?(\\d\\d))?)?)?$";

const DART_PARSE_FORMAT = new RegExp(DART_PARSE_FORMAT_SOURCE);

const IST_OFFSET_MS = (5 * 60 + 30) * 60 * 1000;
// Dart's DateTime range: +/- 8.64e15 ms from the epoch.
const MAX_MS = 8.64e15;

/** Microseconds since the epoch of `text` as Dart `DateTime.tryParse` reads it; `null` where Dart returns null. */
export function dartTryParseMicros(text: string): number | null {
  const m = DART_PARSE_FORMAT.exec(text);
  if (!m) return null;
  const years = parseInt(m[1], 10);
  const month = parseInt(m[2], 10);
  const day = parseInt(m[3], 10);
  const hour = m[4] ? parseInt(m[4], 10) : 0;
  let minute = m[5] ? parseInt(m[5], 10) : 0;
  const second = m[6] ? parseInt(m[6], 10) : 0;
  const frac6 = m[7] ? parseInt(m[7].slice(0, 6).padEnd(6, "0"), 10) : 0;
  const hasZone = m[8] !== undefined;
  if (hasZone && m[9] !== undefined) {
    const sign = m[9] === "-" ? -1 : 1;
    const diff = parseInt(m[10], 10) * 60 + (m[11] ? parseInt(m[11], 10) : 0);
    minute -= sign * diff;
  }
  const d = new Date(0);
  d.setUTCFullYear(years, month - 1, day);
  d.setUTCHours(hour, minute, second, 0);
  let ms = d.getTime();
  if (!Number.isFinite(ms)) return null;
  if (!hasZone) ms -= IST_OFFSET_MS; // IST wall time -> the instant
  if (Math.abs(ms) > MAX_MS) return null;
  return ms * 1000 + frac6;
}

/** The app's `_instant` (`exlog_restore_rules.dart`): a string's Dart instant in microseconds, else -1. */
export function dartInstantMicros(v: unknown): number {
  if (typeof v !== "string") return -1;
  const t = dartTryParseMicros(v);
  return t === null ? -1 : t;
}
