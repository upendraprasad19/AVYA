import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';

void main() {
  test('the Navy formulas, against hand-worked numbers', () {
    // Man 175 / neck 38 / waist 85: density 1.0601, 16.9 %.
    expect(tapeBodyFatPercent(gender: 'male', heightCm: 175, waistCm: 85, neckCm: 38), 17);
    // Woman 162 / neck 32 / waist 72 / hips 96: density 1.0373, 27.2 %.
    expect(
        tapeBodyFatPercent(gender: 'female', heightCm: 162, waistCm: 72, neckCm: 32, hipsCm: 96), 27);
  });

  test('no estimate without what the formula needs', () {
    double? f({Object? gender = 'male', double? h = 175, double? w = 85, double? n = 38, double? hips}) =>
        tapeBodyFatPercent(gender: gender, heightCm: h, waistCm: w, neckCm: n, hipsCm: hips);
    expect(f(gender: 'other'), isNull);
    expect(f(gender: null), isNull);
    expect(f(h: null), isNull);
    expect(f(w: null), isNull);
    expect(f(n: null), isNull);
    expect(f(gender: 'female'), isNull, reason: 'a woman needs hips');
    expect(f(w: 38), isNull, reason: 'log of zero');
    expect(f(w: 30), isNull);
    expect(f(h: 0), isNull);
    expect(f(w: double.nan), isNull);
    expect(f(w: 50, n: 45), isNull, reason: 'under 3 %');
    expect(f(h: 120, w: 200, n: 20), isNull, reason: 'over 60 %');
  });

  group('the source label', () {
    final now = DateTime.utc(2026, 12, 30, 20, 0); // 31 Dec in India
    Map<String, dynamic> profile(BodyFatSourceKind kind, {num percent = 17, String? assessed}) => {
          'body_fat_percent': percent,
          'body_fat_source': bodyFatSourceLabel(kind, percent, now),
          'body_fat_assessed_at': assessed,
        };

    test('carries the kind, the figure and the Indian day', () {
      expect(bodyFatSourceLabel(BodyFatSourceKind.tape, 17, now), 'tape|17.0|2026-12-31');
      final s = bodyFatSourceOf(profile(BodyFatSourceKind.tape, assessed: now.toIso8601String()))!;
      expect((s.kind, s.date), (BodyFatSourceKind.tape, '2026-12-31'));
    });

    test('is unknown once the figure or the assessment day differs', () {
      final p = profile(BodyFatSourceKind.photo, assessed: now.toIso8601String());
      expect(bodyFatSourceOf({...p, 'body_fat_percent': 18}), isNull);
      expect(bodyFatSourceOf({...p, 'body_fat_percent': null}), isNull);
      expect(bodyFatSourceOf({...p, 'body_fat_assessed_at': '2026-12-01T10:00:00Z'}), isNull);
      expect(bodyFatSourceOf({...p, 'body_fat_assessed_at': null}), isNull);
    });

    test('a typed figure needs no assessment date', () {
      expect(bodyFatSourceOf(profile(BodyFatSourceKind.typed))!.kind, BodyFatSourceKind.typed);
    });

    test('anything malformed is unknown', () {
      for (final bad in [null, 5, '', 'typed|17.0', 'scan|17.0|2026-12-31', 'typed|17.0|yesterday']) {
        expect(bodyFatSourceOf({'body_fat_percent': 17, 'body_fat_source': bad}), isNull, reason: '$bad');
      }
    });
  });
}
