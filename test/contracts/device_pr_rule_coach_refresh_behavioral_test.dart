// OI-538 Landing 4e-i-b2a-i (plan "4e-i-b2a-i" v5.1, round 5 seat 9 F2/F3):
// the coach's early returns refresh the workout surfaces, so the PR list (and
// the device PR rule that watches it) sees rows the coach wrote before it
// stopped:
//   * a FAILED `log_set` dispatch (`logExercise` can write the row and still
//     report a failure when a later step throws; no seam reaches that inner
//     throw, so this pins the branch on a failure that wrote nothing);
//   * a chat draft submit stopped by an account change after it saved a row.
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_dispatcher.dart';
import 'package:icanbefitter/features/ai_coach/widgets/workout_draft_slot.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/workout_draft_seed.dart';

const _userB = 'bbbbbbbb-cccc-dddd-eeee-ffffffffffff';

int _prBuilds = 0;

class _CountingPRs extends AllExercisePRsNotifier {
  @override
  List<ExercisePR> build() {
    _prBuilds++;
    return const [];
  }
}

final _refProvider = Provider<Ref>((ref) => ref);

Directory? _dir;

void main() {
  testWidgets('fonts degrade before any Hive mock', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('a', style: AppTypography.h1),
        Text('a', style: AppTypography.h2),
        Text('b', style: AppTypography.h3),
        Text('c', style: AppTypography.mono),
        Text('d', style: AppTypography.monoXs),
        Text('e', style: AppTypography.bodySm),
        Text('f', style: AppTypography.body),
      ]),
    ));
  });

  setUp(() {
    _prBuilds = 0;
    SyncService.pausedForSimulation = true;
    DraftSubmitDebug.debugBeforeMarkGate = null;
    DraftSubmitDebug.debugSubmitGate = null;
    DraftSubmitDebug.debugAfterExercise = null;
  });

  tearDown(() {
    SyncService.pausedForSimulation = false;
    DraftSubmitDebug.debugBeforeMarkGate = null;
    DraftSubmitDebug.debugSubmitGate = null;
    DraftSubmitDebug.debugAfterExercise = null;
  });

  tearDownAll(() async {
    if (_dir != null) await tearDownHiveForTests(_dir!);
  });

  Future<void> open(WidgetTester tester) async {
    _dir ??= await tester.runAsync(setUpHiveForTests);
    await tester.runAsync(() async {
      if (HiveUserSession.currentOwnerFullId != kTestUserId) {
        await HiveUserSession.openForUser(kTestUserId);
      }
      await HiveService.instance.workoutBox.clear();
      await HiveService.instance.coachBox.clear();
    });
  }

  testWidgets('a failed log_set dispatch invalidates the PR list',
      (tester) async {
    await open(tester);
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    final ref = c.read(_refProvider);
    final before = _prBuilds;
    final intent = ToolIntent(
      id: 'intent_bad_log_set',
      type: 'log_set',
      payload: const {'weightKg': 60}, // no exercise: refused
      confirmationClass: ConfirmationClass.reviewable,
      previewSummary: '',
      createdAt: DateTime.now(),
    );
    final res = (await tester
        .runAsync(() => ToolDispatcher.instance.execute(ref, intent)))!;
    expect(res.success, isFalse);
    c.read(allExercisePRsProvider);
    expect(_prBuilds, greaterThan(before),
        reason: 'the failed log_set refreshed the workout surfaces');
  });

  testWidgets('a failed intent that is not log_set leaves the PR list '
      'alone (B-pass N36)', (tester) async {
    await open(tester);
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    final ref = c.read(_refProvider);
    final before = _prBuilds;
    final intent = ToolIntent(
      id: 'intent_bad_meal',
      type: 'log_meal_by_text',
      payload: const {}, // nothing to log: refused
      confirmationClass: ConfirmationClass.reviewable,
      previewSummary: '',
      createdAt: DateTime.now(),
    );
    final res = (await tester
        .runAsync(() => ToolDispatcher.instance.execute(ref, intent)))!;
    expect(res.success, isFalse);
    c.read(allExercisePRsProvider);
    expect(_prBuilds, before);
  });

  /// Pumps the draft card for [draft]; returns the container and a live ref.
  Future<(ProviderContainer, WidgetRef)> pumpDraft(
      WidgetTester tester, WorkoutDraft draft) async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      workoutDraftProvider.overrideWith(() => SeededWorkoutDraftNotifier(draft)),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    late WidgetRef slotRef;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: Column(children: [
            Consumer(builder: (context, ref, _) {
              slotRef = ref;
              return const SizedBox.shrink();
            }),
            const Expanded(child: WorkoutDraftSlot()),
          ]),
        ),
      ),
    ));
    await tester.pump();
    return (c, slotRef);
  }

  WorkoutDraft twoExercises() => WorkoutDraft(
        id: 'wdraft_two',
        date: DateTime.now(),
        exercises: [
          DraftExercise(
            name: 'Bench Press',
            loggingType: 'weight_reps',
            sets: [DraftSet(weightKg: 60, reps: 8)],
          ),
          DraftExercise(
            name: 'Squat',
            loggingType: 'weight_reps',
            sets: [DraftSet(weightKg: 80, reps: 5)],
          ),
        ],
      );

  testWidgets('a draft card replaced between two exercises, after a saved '
      'row, invalidates the PR list (B-pass N40)', (tester) async {
    await open(tester);
    final draft = twoExercises();
    final (c, slotRef) = await pumpDraft(tester, draft);
    final before = _prBuilds;
    DraftSubmitDebug.debugAfterExercise = (i) async {
      // The card goes away (it is cleared) after the first save.
      if (i == 0) c.invalidate(workoutDraftProvider);
    };
    final out = (await tester.runAsync(() => submitWorkoutDraft(draft, slotRef)))!;
    expect(out.savedIndices, [0]);
    c.read(allExercisePRsProvider);
    expect(_prBuilds, greaterThan(before));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a draft card replaced before any save does not refresh '
      '(B-pass N38)', (tester) async {
    await open(tester);
    final draft = twoExercises();
    final (c, slotRef) = await pumpDraft(tester, draft);
    final before = _prBuilds;
    final gate = (await tester.runAsync(() async => Completer<void>()))!;
    DraftSubmitDebug.debugSubmitGate = gate;
    final out = (await tester.runAsync(() async {
      final f = submitWorkoutDraft(draft, slotRef);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      c.invalidate(workoutDraftProvider);
      gate.complete();
      return f;
    }))!;
    expect(out.savedIndices, isEmpty);
    c.read(allExercisePRsProvider);
    expect(_prBuilds, before);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a draft submit stopped by an account change after a saved row '
      'invalidates the PR list', (tester) async {
    await open(tester);
    final draft = WorkoutDraft(
      id: 'wdraft_x',
      date: DateTime.now(),
      exercises: [
        DraftExercise(
          name: 'Bench Press',
          loggingType: 'weight_reps',
          sets: [DraftSet(weightKg: 60, reps: 8)],
        ),
      ],
    );
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      workoutDraftProvider.overrideWith(() => SeededWorkoutDraftNotifier(draft)),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    late WidgetRef slotRef;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: Column(children: [
            Consumer(builder: (context, ref, _) {
              slotRef = ref;
              return const SizedBox.shrink();
            }),
            const Expanded(child: WorkoutDraftSlot()),
          ]),
        ),
      ),
    ));
    await tester.pump();
    final before = _prBuilds;

    // Created in the REAL zone (a fake-zone Completer never resumes inside
    // runAsync).
    final gate = (await tester.runAsync(() async => Completer<void>()))!;
    DraftSubmitDebug.debugBeforeMarkGate = gate;
    final out = (await tester.runAsync(() async {
      final f = submitWorkoutDraft(draft, slotRef);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await HiveUserSession.openForUser(_userB);
      gate.complete();
      return f;
    }))!;
    expect(out.savedIndices, [0], reason: 'a row was saved before the stop');
    expect(out.dayMarked, isFalse);
    c.read(allExercisePRsProvider);
    expect(_prBuilds, greaterThan(before),
        reason: 'the early return refreshed the workout surfaces');

    await tester.runAsync(() => HiveUserSession.openForUser(kTestUserId));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
