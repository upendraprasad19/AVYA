// Text the database takes. Postgres refuses U+0000 and half a surrogate pair (a
// broken emoji) in `text` and in `jsonb`, and with them the whole row or call:
// one broken food name would keep its meal from ever being backed up (OI-741).
// No Flutter, no Hive.

bool _isHigh(int unit) => unit & 0xFC00 == 0xD800;
bool _isLow(int unit) => unit & 0xFC00 == 0xDC00;

/// [raw] without U+0000 and without unpaired surrogates. Returns [raw] itself
/// when there is nothing to take out.
String pgSafeText(String raw) {
  StringBuffer? out;
  var i = 0;
  while (i < raw.length) {
    final unit = raw.codeUnitAt(i);
    final pair = _isHigh(unit) &&
        i + 1 < raw.length &&
        _isLow(raw.codeUnitAt(i + 1));
    if (pair) {
      out?.write(raw.substring(i, i + 2));
      i += 2;
      continue;
    }
    if (unit == 0 || _isHigh(unit) || _isLow(unit)) {
      out ??= StringBuffer(raw.substring(0, i));
    } else {
      out?.writeCharCode(unit);
    }
    i++;
  }
  return out?.toString() ?? raw;
}

/// At most [max] code units of [text], never half a surrogate pair.
String cutText(String text, int max) {
  if (text.length <= max) return text;
  return text.substring(0, _isHigh(text.codeUnitAt(max - 1)) ? max - 1 : max);
}

/// [v] with [pgSafeText] on every text in it, keys included.
Object? pgSafeJson(Object? v) {
  if (v is String) return pgSafeText(v);
  if (v is List) return [for (final x in v) pgSafeJson(x)];
  if (v is Map) {
    return {for (final e in v.entries) pgSafeJson(e.key): pgSafeJson(e.value)};
  }
  return v;
}
