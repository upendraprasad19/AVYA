// The tape estimate after a measurements save: offered, never applied without a
// tap, stored with its source, and the targets move with it.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/tape_estimate_offer.dart';

import '../helpers/hive_test_setup.dart';

Map<String, dynamic> _profile() => {
      'full_name': 'T',
      'gender': 'male',
      'height_cm': 175.0,
      'current_weight_kg': 75.0,
      'target_weight_kg': 70.0,
      'primary_goal': 'lose_fat',
      'date_of_birth': '1995-06-15',
      'activity_level': 'moderate',
      'lifestyle_activity': 'moderate',
      'days_per_week': 4,
      'body_fat_percent': 25.0,
      'daily_calories': 2000,
      'protein_grams': 150,
    };

class _NoRecompute extends UserProfileNotifier {
  @override
  Future<void> recalculateTargets() async => throw StateError('disk full');
}

void main() {
  final now = DateTime.utc(2026, 12, 30, 6);

  group('tapeEstimateFor', () {
    const stored = {'neck': (cm: 38.0, date: '2026-12-20')};
    double? f(Map<String, double> saved,
            [Map<String, ({double cm, String date})> latest = stored, Map<String, dynamic>? p]) =>
        tapeEstimateFor(profile: p ?? _profile(), saved: saved, latest: latest, now: now);

    test('this save, completed by a recent stored value', () {
      expect(f({'waist': 85}), 17);
      expect(f({'waist': 85, 'neck': 38}, const {}), 17);
    });

    test('a stored value older than 30 days does not complete it', () {
      expect(f({'waist': 85}, const {'neck': (cm: 38.0, date: '2026-11-30')}), 17);
      expect(f({'waist': 85}, const {'neck': (cm: 38.0, date: '2026-11-29')}), isNull);
    });

    test('a save of sites the formula does not use offers nothing', () {
      expect(f({'arms': 34, 'hips': 95}), isNull, reason: 'hips do not count for a man');
    });

    test('adults only: under 18, or no date of birth, gets no estimate', () {
      for (final dob in <Object?>['2008-12-31', null, 'unknown']) {
        expect(f({'waist': 85}, stored, {..._profile(), 'date_of_birth': dob}),
            isNull, reason: '$dob');
      }
      expect(f({'waist': 85}, stored, {..._profile(), 'date_of_birth': '2008-12-30'}), 17,
          reason: 'the 18th birthday is today');
    });

    test('a woman needs hips', () {
      final woman = {..._profile(), 'gender': 'female', 'height_cm': 162.0};
      expect(f({'waist': 72, 'neck': 32}, const {}, woman), isNull);
      expect(f({'waist': 72, 'neck': 32, 'hips': 96}, const {}, woman), 27);
    });
  });

  group('offerTapeEstimate', () {
    late Directory dir;
    var applied = 0;

    // One session for both rows: a box close waits for watchers opened in the
    // fake-async zone, so a close between two rows never returns.
    setUpAll(() async => dir = await setUpHiveForTests());
    tearDownAll(() async {
      const bound = Duration(seconds: 5);
      await Future.any<void>(
          [tearDownHiveForTests(dir), Future<void>.delayed(bound)]);
    });

    Future<void> run(WidgetTester tester, String answer,
        {bool recomputeThrows = false}) async {
      await tester.runAsync(
          () => HiveService.instance.userBox.put('profile', _profile()));
      SyncService.pausedForSimulation = true;
      addTearDown(() => SyncService.pausedForSimulation = false);
      applied = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authUserIdTokenProvider.overrideWithValue(kTestUserId),
          if (recomputeThrows)
            userProfileProvider.overrideWith(_NoRecompute.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => offerTapeEstimate(
                  context: context,
                  container: ProviderScope.containerOf(context, listen: false),
                  saved: const {'waist': 85, 'neck': 38},
                  latest: const {},
                  onApplied: () => applied++,
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      // In the real zone: the Hive writes that follow must be able to finish.
      await tester.runAsync(() => tester.tap(find.text('go')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Your measurements give 17% body fat (you have 25%). '
          'Using it updates your calorie and protein targets.'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.text(answer)));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    Map<dynamic, dynamic> stored() => HiveService.instance.userBox.get('profile') as Map;

    testWidgets('Use it stores the figure, says it came from the tape, and moves the targets',
        (tester) async {
      await run(tester, 'Use it');
      expect(stored()['body_fat_percent'], 17.0);
      expect(bodyFatSourceOf(stored())!.kind, BodyFatSourceKind.tape);
      expect(DateTime.parse(stored()['body_fat_assessed_at'] as String).isUtc, isTrue);
      expect(stored()['protein_grams'], isNot(150), reason: 'the targets were recomputed');
      expect(applied, 1);
      await close(tester);
    });

    testWidgets('a failed target recompute is said, and the screens still take the stored figure',
        (tester) async {
      await run(tester, 'Use it', recomputeThrows: true);
      expect(stored()['body_fat_percent'], 17.0);
      expect(applied, 1);
      expect(find.text('That did not finish. Check your body fat in Edit Profile.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('Not now writes nothing', (tester) async {
      await run(tester, 'Not now');
      expect(stored()['body_fat_percent'], 25.0);
      expect(stored().containsKey('body_fat_source'), isFalse);
      expect(stored()['protein_grams'], 150);
      expect(applied, 0);
      await close(tester);
    });
  });
}
