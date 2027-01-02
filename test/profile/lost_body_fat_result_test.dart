import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/lost_body_fat_result.dart';

void main() {
  final now = DateTime.utc(2026, 12, 30, 12);
  Map<String, dynamic> made(Duration ago) => {
        'bf_low': 15,
        'bf_high': 19,
        'assessed_at': now.subtract(ago).toIso8601String(),
      };
  Object? take(Map<String, dynamic>? result, [Object? stored]) =>
      lostBodyFatResult(result, storedAssessedAt: stored, now: now);

  test('a fresh estimate the profile never got is taken', () {
    expect(take(made(const Duration(minutes: 5))), isNotNull);
    expect(
        take(made(const Duration(hours: 23)),
            now.subtract(const Duration(days: 40)).toIso8601String()),
        isNotNull);
  });

  test('an old one, or one not newer than the profile, is not', () {
    final fresh = made(const Duration(minutes: 5));
    expect(take(made(const Duration(hours: 24))), isNull);
    expect(take(fresh, fresh['assessed_at']), isNull);
    expect(take(fresh, now.toIso8601String()), isNull);
  });

  test('nothing, or a result without its figures or date, is not', () {
    expect(take(null), isNull);
    expect(take({'bf_low': 15, 'assessed_at': now.toIso8601String()}), isNull);
    expect(take({'bf_low': 15, 'bf_high': 19}), isNull);
  });
}
