// OI-604 (rule 25): the coach's tag draft holds the app's one logging rule.
// A set past it makes its exercise a failed index, nothing written; the card
// says which set and why before any CONFIRM; an edit to a value inside the
// rule saves. Real Hive, the real writer, the real card.
//
// ORDER IS LOAD-BEARING (card_harness.dart): the first widget test renders
// every font family with NO path_provider mock; Hive opens lazily inside
// `runAsync` afterwards and closes in tearDownAll.
//
// Mutants: the submit loop's check dropped; the card's branch dropped; the
// helper fed `exercise.sets`.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/conversational_log_handler.dart';
import 'package:icanbefitter/features/ai_coach/widgets/workout_log_confirm_card.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../helpers/hive_test_setup.dart';

class _SeededDraft extends WorkoutDraftNotifier {
  _SeededDraft(this.seed);
  final WorkoutDraft seed;
  @override
  WorkoutDraft? build() => seed;
}

WorkoutDraft draft(List<DraftExercise> exercises) =>
    WorkoutDraft(id: 'wdraft_bounds', exercises: exercises, date: DateTime.now());

DraftExercise lift(String name, List<DraftSet> sets,
        {String type = 'weight_reps'}) =>
    DraftExercise(name: name, loggingType: type, sets: sets);

List<Map> exlogs() => [
      for (final k in HiveService.instance.workoutBox.keys)
        if (k.toString().startsWith('exlog_'))
          Map.from(HiveService.instance.workoutBox.get(k) as Map),
    ];

bool anyExlog() => exlogs().isNotEmpty;

void main() {
  Directory? dir;
  Future<void> ensureHive(WidgetTester tester) async {
    dir ??= await tester.runAsync(setUpHiveForTests);
    await tester.runAsync(() => HiveService.instance.workoutBox.clear());
  }

  tearDownAll(() async {
    if (dir != null) await tearDownHiveForTests(dir!);
  });

  testWidgets('fonts degrade before any Hive mock', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('a', style: AppTypography.h2),
        Text('b', style: AppTypography.h3),
        Text('c', style: AppTypography.mono),
        Text('d', style: AppTypography.monoXs),
        Text('e', style: AppTypography.bodySm),
        Text('f', style: AppTypography.body),
      ]),
    ));
  });

  Future<ProviderContainer> pumpWithDraft(WidgetTester tester,
      WorkoutDraft seed, void Function(WidgetRef) onRef) async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      workoutDraftProvider.overrideWith(() => _SeededDraft(seed)),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Consumer(builder: (context, ref, _) {
              onRef(ref);
              return const WorkoutLogConfirmCard();
            }),
          ),
        ),
      ),
    ));
    return c;
  }

  testWidgets('a 600 kg set: the card names the set and the rule before any '
      'CONFIRM; the submit fails that exercise and writes nothing for it; '
      'edited to 60 kg, the retry saves', (tester) async {
    await ensureHive(tester);
    late WidgetRef ref;
    final heavy = lift('Bench Press', [DraftSet(weightKg: 600, reps: 8)]);
    final seed = draft([
      heavy,
      lift('Row', [DraftSet(), DraftSet(weightKg: 40, reps: 8)]),
      lift('Curl', [DraftSet(weightKg: 12)]),
    ]);
    await pumpWithDraft(tester, seed, (r) => ref = r);
    expect(
        find.textContaining('set 1: Weight must be ≤ 500 kg per set. Typo?'),
        findsOneWidget);
    // Two exercises would be written: CONFIRM is enabled.
    expect(
        tester
            .widget<GestureDetector>(find
                .ancestor(
                    of: find.text('CONFIRM \u00B7 LOG WORKOUT'),
                    matching: find.byType(GestureDetector))
                .first)
            .onTap,
        isNotNull);

    final first = await tester.runAsync(() => submitWorkoutDraft(seed, ref));
    expect(first!.failedIndices, [0]);
    expect(first.savedIndices, [1, 2],
        reason: 'a blank row plus a good set saves; a weight-only set saves');
    expect(exlogs().map((e) => e['exercise_name']).toSet(), {'Row', 'Curl'});

    heavy.sets[0].weightKg = 60;
    expect(draftBoundsError(heavy), isNull);
    final again = await tester.runAsync(
        () => submitWorkoutDraft(draft([heavy]), ref));
    expect(again!.failedIndices, isEmpty);
    expect(again.savedIndices, [0]);
    expect(exlogs().map((e) => e['exercise_name']).toSet(),
        {'Row', 'Curl', 'Bench Press'});

    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });

  testWidgets('an exercise typed "strength" with 600 kg is a failed index; 21 '
      'sets is a failed index with its own line; -5 kg keeps the card\'s text',
      (tester) async {
    await ensureHive(tester);
    late WidgetRef ref;
    final seed = draft([
      lift('Deadlift', [DraftSet(weightKg: 600, reps: 5)], type: 'strength'),
      lift('Squat',
          [for (var i = 0; i < 21; i++) DraftSet(weightKg: 40, reps: 8)]),
      lift('Press', [DraftSet(weightKg: -5, reps: 8)]),
    ]);
    await pumpWithDraft(tester, seed, (r) => ref = r);
    expect(
        find.textContaining('set 1: Weight must be ≤ 500 kg per set. Typo?'),
        findsOneWidget);
    expect(find.textContaining('A log holds at most 20 sets.'), findsOneWidget);
    expect(find.textContaining('set 1: 8 @ -5.0kg'), findsOneWidget);

    final out = await tester.runAsync(() => submitWorkoutDraft(seed, ref));
    expect(out!.failedIndices.contains(0), isTrue);
    expect(out.failedIndices.contains(1), isTrue);
    expect(
        exlogs().map((e) => e['exercise_name']).toSet().intersection(
            {'Deadlift', 'Squat'}),
        isEmpty);

    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });

  testWidgets('every exercise past the rule: CONFIRM is disabled, the rows say '
      'why, and the "no sets" line is not shown (B-pass dd7ec5413 finding 5)',
      (tester) async {
    await ensureHive(tester);
    final seed = draft([
      lift('Deadlift', [DraftSet(weightKg: 600, reps: 5)]),
      lift('Squat', [DraftSet(weightKg: 40, reps: 61)]),
    ]);
    await pumpWithDraft(tester, seed, (_) {});
    expect(find.textContaining('Weight must be ≤ 500 kg per set. Typo?'),
        findsOneWidget);
    expect(find.textContaining('Reps must be ≤ 60 per set. Typo?'),
        findsOneWidget);
    final confirm = tester.widget<GestureDetector>(find
        .ancestor(
            of: find.text('CONFIRM \u00B7 LOG WORKOUT'),
            matching: find.byType(GestureDetector))
        .first);
    expect(confirm.onTap, isNull);
    expect(find.text(WardroomCopy.coachDraftNoSets), findsNothing);

    expect(anyExlog(), isFalse);
    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });
}
