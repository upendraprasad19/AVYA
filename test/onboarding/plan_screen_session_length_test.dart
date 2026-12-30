// The workout length asked in setup (web check O14) goes on with the answers;
// another way in, which never asked it, sends none, and Home asks.
// Its own file: it starts the sign-in client.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/features/onboarding/providers/onboarding_provider.dart';
import 'package:icanbefitter/features/onboarding/screens/plan_screen.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart'
    show Phase;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

/// The setup without its writes: what it was told when it was asked to finish.
class _Setup extends OnboardingNotifier {
  Map<String, dynamic>? sent;

  @override
  Future<Phase?> completeOnboarding() async {
    sent = state.answers;
    return null;
  }
}

void main() {
  late Directory dir;
  setUp(() async => dir = await setUpHiveForTests());
  tearDown(() => tearDownHiveForTests(dir));

  testWidgets('the length goes on when it was asked, and only then',
      (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/shared_preferences'),
            (call) async =>
                call.method == 'getAll' ? <String, dynamic>{} : true);
    await Supabase.initialize(
      url: 'https://fake-project.supabase.co',
      anonKey: 'fake-anon-key',
      authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false, detectSessionInUri: false),
    );
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final minutes in [45, null]) {
      final setup = _Setup();
      await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [onboardingProvider.overrideWith(() => setup)],
          child: MaterialApp(
              home: PlanScreen(data: {
            'days_per_week': 4,
            'session_duration_minutes': ?minutes,
          }))));
      await tester.pump();
      await tester.tap(find.text(WardroomCopy.onboardingCommitCta));
      await tester.pump();
      expect(setup.sent, isNotNull);
      expect(setup.sent!['session_duration_minutes'], minutes);
    }
    await tester.pumpWidget(const SizedBox());
  });
}
