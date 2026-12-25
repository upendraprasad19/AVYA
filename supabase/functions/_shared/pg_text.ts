// Text the database takes (OI-751). Port of `pgSafeText`, `pgSafeJson` and `cutText` in lib/core/utils/pg_text.dart: the
// phone stores and looks up what these three make of a text, so both sides must make the same of it. Both read
// _shared/testdata/pg_text_fixture.json (Deno: pg_text_test.ts; Dart: test/core/pg_text_test.dart).
//
// Postgres refuses U+0000 and half a surrogate pair (a broken emoji) in `text` and `jsonb`, and with them the whole
// insert: the user's message would fail although only one invisible character is wrong.

const isHigh = (unit: number): boolean => (unit & 0xfc00) === 0xd800;
const isLow = (unit: number): boolean => (unit & 0xfc00) === 0xdc00;

/** [raw] without U+0000 and without unpaired surrogates. */
export function pgSafeText(raw: string): string {
  let out = "";
  let from = 0;
  for (let i = 0; i < raw.length; i++) {
    const unit = raw.charCodeAt(i);
    if (isHigh(unit) && i + 1 < raw.length && isLow(raw.charCodeAt(i + 1))) {
      i++;
      continue;
    }
    if (unit === 0 || isHigh(unit) || isLow(unit)) {
      out += raw.slice(from, i);
      from = i + 1;
    }
  }
  return from === 0 ? raw : out + raw.slice(from);
}

/** At most [max] UTF-16 units of [text], never half a surrogate pair. */
export function cutText(text: string, max: number): string {
  if (text.length <= max) return text;
  if (max <= 0) return "";
  return text.slice(0, isHigh(text.charCodeAt(max - 1)) ? max - 1 : max);
}

/** [v] (a parsed JSON value) with [pgSafeText] on every text in it, keys included. */
export function pgSafeJson<T>(v: T): T;
export function pgSafeJson(v: unknown): unknown {
  if (typeof v === "string") return pgSafeText(v);
  if (Array.isArray(v)) return v.map((x) => pgSafeJson(x));
  if (v !== null && typeof v === "object") {
    // Own data properties only, `__proto__` included: a request body decides these names.
    const out: Record<string, unknown> = {};
    for (const [key, value] of Object.entries(v)) {
      Object.defineProperty(out, pgSafeText(key), { value: pgSafeJson(value), enumerable: true, writable: true, configurable: true });
    }
    return out;
  }
  return v;
}
