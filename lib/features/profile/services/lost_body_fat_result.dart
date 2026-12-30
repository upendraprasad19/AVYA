/// An estimate the server made and the phone never received.
///
/// The server keeps its last answer and sends it with a `free_used` or
/// `rate_limited` refusal. It is taken only while it is fresh and newer than
/// what the profile holds, so an old estimate never replaces a later figure.
library;

Map<String, dynamic>? lostBodyFatResult(
  Map<String, dynamic>? result, {
  required Object? storedAssessedAt,
  required DateTime now,
}) {
  if (result == null) return null;
  if (result['bf_low'] is! num || result['bf_high'] is! num) return null;
  DateTime? at(Object? v) => v is String ? DateTime.tryParse(v) : null;
  final made = at(result['assessed_at']);
  if (made == null || now.difference(made) >= const Duration(hours: 24)) {
    return null;
  }
  final stored = at(storedAssessedAt);
  if (stored != null && !made.isAfter(stored)) return null;
  return result;
}
