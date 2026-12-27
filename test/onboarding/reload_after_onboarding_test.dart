// The first reload of a new account: `restoring_screen.dart` stops it on the way
// to onboarding, and whoever waits for the user's own logs waited until the next
// start of the app. What it may do beside a workout, another reload or a dead
// line stands in `test/sync/restore_health_test.dart` ("a first reload").
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_source_scan.dart';

void main() {
  test('both ways a new account reaches the cloud end in it (source)', () {
    final src = stripDartComments(File(
            'lib/features/onboarding/providers/onboarding_provider.dart')
        .readAsStringSync());
    // Only when the account's rows are in the cloud: at once, or by the retry
    // after ten seconds.
    final landed = RegExp(
            r"await _syncOnboardingToSupabase\(profile\);\s+"
            r"await MigratedKey\.delete\('pending_onboarding_sync'\);\s+"
            r"(debugPrint\('\[Onboarding\] Retry succeeded'\);\s+)?"
            r'_firstReload\(owner\);')
        .allMatches(src);
    expect(landed, hasLength(2));
    expect('_syncOnboardingToSupabase(profile)'.allMatches(src), hasLength(2),
        reason: 'no third way that ends without it');
    // Ten seconds are enough to sign in as somebody else.
    expect(src, contains('owner = SupabaseService.instance.client.auth.currentUser?.id;\n'
        '      await _syncOnboardingToSupabase(profile);'));
    expect(src, contains('if (SupabaseService.instance.client.auth.currentUser?.id != owner) return;\n'
        '          await _syncOnboardingToSupabase(profile);'));
    expect(
        src,
        contains('  static void _firstReload(String? owner) {\n'
            '    if (SupabaseService.instance.client.auth.currentUser?.id != owner) return;\n'
            '    if (SyncService.instance.ownLogsBackForCurrentUser) return;\n'
            '    unawaited(RestoreHealth.instance.firstReload());\n'
            '  }\n'));
  });
}
