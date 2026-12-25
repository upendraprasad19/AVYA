// Text the database takes. Postgres refuses U+0000 and half a surrogate pair (a
// broken emoji) in `text` and in `jsonb`, and with them the whole row or call:
// one broken food name would keep its meal from ever being backed up (OI-741),
// one broken exercise name its workout (OI-751). So a text is cleaned where it
// is STORED on the phone, and a name's key is the key of its clean form.
// The server's port is `supabase/functions/_shared/pg_text.ts`; both read
// `_shared/testdata/pg_text_fixture.json`. No Flutter, no Hive.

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
  if (max <= 0) return '';
  return text.substring(0, _isHigh(text.codeUnitAt(max - 1)) ? max - 1 : max);
}

/// [v] with [pgSafeText] on every text in it, keys included. Returns [v] itself
/// when there is nothing to take out, so a clean row keeps its own object and
/// types.
Object? pgSafeJson(Object? v) {
  if (v is String) return pgSafeText(v);
  if (v is List) {
    final out = [for (final x in v) pgSafeJson(x)];
    for (var i = 0; i < out.length; i++) {
      if (!identical(out[i], v[i])) return out;
    }
    return v;
  }
  if (v is Map) {
    var changed = false;
    final out = <Object?, Object?>{};
    for (final e in v.entries) {
      final key = pgSafeJson(e.key);
      final value = pgSafeJson(e.value);
      changed |= !identical(key, e.key) || !identical(value, e.value);
      out[key] = value;
    }
    return changed ? out : v;
  }
  return v;
}

/// [pgSafeJson] for a row about to be stored.
Map<String, dynamic> pgSafeRow(Map<String, dynamic> row) {
  final safe = pgSafeJson(row)! as Map;
  return identical(safe, row) ? row : Map<String, dynamic>.from(safe);
}
