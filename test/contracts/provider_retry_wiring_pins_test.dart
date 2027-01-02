// OI-649: PRESENCE pins (source text only; the behaviour is in
// provider_retry_behavioral_test.dart and call_function_timeout_behavioral_test.dart).
//
// Mutants: `retry: appProviderRetry` dropped from one entry point; the admin
// repository's limit or cap dropped; the two explicit limits dropped.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  for (final f in ['lib/main.dart', 'lib/main_dev.dart', 'lib/main_prod.dart']) {
    test('$f passes retry: appProviderRetry to its one ProviderScope', () {
      final s = _src(f);
      expect('ProviderScope('.allMatches(s).length, 1);
      expect('retry: appProviderRetry,'.allMatches(s).length, 1);
    });
  }

  test('the admin call names a 20 s limit and one gateway re-send', () {
    final s = _src('lib/features/admin/repositories/admin_dashboard_repository.dart');
    expect(s, contains('timeout: kAdminDashboardTimeout'));
    expect(s, contains('maxColdStartRetries: 1'));
    expect(s, contains('const Duration kAdminDashboardTimeout = Duration(seconds: 20)'));
    expect(s, contains('AdminNotAuthorizedException implements Exception, FinalLoadAnswer'));
  });

  test('the two callers the 120 s default must not judge name their own limit',
      () {
    expect(_src('lib/features/profile/screens/delete_account_screen.dart'),
        contains('timeout: const Duration(seconds: 150)'));
    expect(_src('lib/features/profile/screens/reports_screen.dart'),
        contains('WeeklyReportCallGate.callTimeout +'));
  });

  test('callFunction applies the limit to the one raw invoke', () {
    final s = _src('lib/core/services/supabase_service.dart');
    expect(s, contains('effectiveFunctionTimeout(timeout, budget)'));
    expect(s, contains('.timeout(attemptLimit)'));
  });
}
