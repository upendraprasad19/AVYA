// OI-341 Piece B2b — the EST seal never shows a future date
// (docs/plans/oi341-piece-b2b-client.md 2.5). Run with TZ=Asia/Kolkata.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/est_seal_date.dart';

void main() {
  final now = DateTime(2026, 10, 22, 10);

  test('no expiry: today', () {
    expect(estSealDate(expiresAt: null, plan: 'monthly', now: now), 'OCT 26');
  });

  test('monthly ending in 10 days: expiry - 30', () {
    expect(
        estSealDate(
            expiresAt: DateTime(2026, 11, 1, 10), plan: 'monthly', now: now),
        'OCT 26');
  });

  test('stacked: trial end in 5 days + 30 -> today until the trial ends', () {
    expect(
        estSealDate(
            expiresAt: DateTime(2026, 11, 26, 10), plan: 'monthly', now: now),
        'OCT 26');
  });

  test('a UTC expiry prints the LOCAL date (refreshFromSupabase stores UTC)',
      () {
    // Local 2026-10-02 01:30 as a UTC instant (2026-10-01 20:00Z in IST).
    final expiry = DateTime(2026, 10, 2, 1, 30).toUtc();
    expect(estSealDate(expiresAt: expiry, plan: 'monthly', now: now), 'SEP 26');
    // The first of a month at 01:30 local is still the month before in UTC.
    final first = DateTime(2026, 10, 31, 1, 30).toUtc(); // less 30 days: 1 Oct
    expect(estSealDate(expiresAt: first, plan: 'monthly', now: now), 'OCT 26');
  });

  test('yearly, the annual alias and mixed case back-compute 365', () {
    final exp = DateTime(2027, 9, 22, 10);
    for (final plan in ['yearly', 'annual', 'Yearly']) {
      expect(estSealDate(expiresAt: exp, plan: plan, now: now), 'SEP 26',
          reason: plan);
    }
  });
}
