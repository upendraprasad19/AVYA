// a2c8e6, as the founder changed it on 2027-01-02 (docs/plans/delete-cancels-subscription.md): a renewal that cannot be
// stopped ends the deletion before anything is erased, and the user may go on all the same. What a2c8e6 was about stays:
// no outage of a store can keep somebody from being erased, and a renewal that is left is never silent.
//
// PRESENCE ONLY: the behaviour runs in supabase/functions/delete-account/index_test.ts (Deno, in CI).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('supabase/functions/delete-account/index.ts')
      .readAsStringSync()
      .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '')
      .replaceAll(RegExp(r'\s+'), ' ');

  test('only a renewal that was not stopped ends it, and never against the user', () {
    expect(
      src,
      contains('if (notStopped && body.delete_anyway !== true && '
          '!isEnvExactlyTrue(GATE_OFF_ENV)) {'),
    );
  });

  test('billing first, then the job, then the files, then the account', () {
    final order = [
      for (final s in [
        'await stopBilling(',
        r'`billing_not_stopped_${notStopped}`',
        'const queued = await queueBillingStop(',
        'await purgeUserStorage(',
        'admin.auth.admin.deleteUser(userId)',
      ])
        src.indexOf(s)
    ];
    expect(order, everyElement(isNonNegative));
    expect(order, [...order]..sort());
  });

  test('the log of deletions says what became of it, and the last resort line stays', () {
    expect(src, contains('razorpay_cancel_status: razorpayStatus'));
    expect(src, contains('ORPHAN_BILLING'));
  });
}
