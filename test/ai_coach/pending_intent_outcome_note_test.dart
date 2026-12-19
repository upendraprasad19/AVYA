// Landing 2a (diagnose b3d5f8, OI-536): the intent carries what its action left
// out. `PendingToolIntentsNotifier.confirm` stores the outcome label and note
// on the intent in the SAME state write that sets `executed`, so the applied
// pill never shows a green "Applied" first; a full success stores nothing, and
// a failure followed by a clean retry ends with nothing.
//
// Real notifier, real dispatcher, real Hive; the only seam is the write
// service's forced result.
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/features/ai_coach/services/tool_outcome.dart';

import '../helpers/hive_test_setup.dart';

ToolIntent _intent(String id, String type) => ToolIntent(
      id: id,
      type: type,
      payload: const <String, dynamic>{},
      confirmationClass: ConfirmationClass.destructive,
      previewSummary: '3-day hotel plan',
      createdAt: DateTime.now(),
    );

void main() {
  // ── the intent carries the outcome ──────────────────────────────────────
  group('PendingToolIntentsNotifier.confirm (real notifier, real dispatcher)',
      () {
    late Directory tempDir;
    final today = nowWall();
    String day(int offset) => istDateStr(today.add(Duration(days: offset)));

    setUp(() async {
      tempDir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
    });

    tearDown(() async {
      WorkoutWriteService.debugUpsertScheduledResultForTests = null;
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tempDir);
    });

    void cacheHotel(String id) => HotelWorkoutPlanner.instance.cache(
          id,
          const <HotelWorkoutDay>[],
          [
            for (final d in [day(1), day(2)])
              <String, dynamic>{
                'date': d,
                'type': 'workout',
                'workout_name': 'Hotel',
                'status': 'planned',
                'exercises': const <Map<String, dynamic>>[],
              },
          ],
        );

    void failWritesOn(Set<String> dates) {
      WorkoutWriteService.debugUpsertScheduledResultForTests =
          (date, source) => dates.contains(istDateStr(date))
              ? WriteResult.fail('forced write failure')
              : null;
    }

    test('a success with gaps is stored with its label and note, in ONE write',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(pendingToolIntentsProvider.notifier);
      notifier.addIntents([_intent('n_gap', 'generate_hotel_workout')]);
      cacheHotel('n_gap');
      failWritesOn({day(2)});

      final seen = <ToolIntent>[];
      container.listen<List<ToolIntent>>(pendingToolIntentsProvider,
          (_, next) => seen.add(next.single));

      final result = await notifier.confirm('n_gap');

      expect(result.success, isTrue);
      final stored = container.read(pendingToolIntentsProvider).single;
      expect(stored.status, ToolIntentStatus.executed);
      expect(stored.outcomeLabel, 'Applied in part');
      expect(stored.outcomeNote, '${dayLabel(day(2))} (could not be saved)');
      expect(
        seen.where((i) =>
            i.status == ToolIntentStatus.executed && i.outcomeNote == null),
        isEmpty,
        reason: 'a second write for the note would show a green "Applied" '
            'pill for a frame',
      );
    });

    test('a success with nothing left out stores no label and no note',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(pendingToolIntentsProvider.notifier);
      notifier.addIntents([_intent('n_full', 'generate_hotel_workout')]);
      cacheHotel('n_full');

      await notifier.confirm('n_full');

      final stored = container.read(pendingToolIntentsProvider).single;
      expect(stored.status, ToolIntentStatus.executed);
      expect(stored.outcomeLabel, isNull);
      expect(stored.outcomeNote, isNull);
    });

    test('a failure, then a clean retry, ends with no note', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(pendingToolIntentsProvider.notifier);
      notifier.addIntents([_intent('n_retry', 'generate_hotel_workout')]);
      cacheHotel('n_retry');
      failWritesOn({day(1), day(2)});

      final first = await notifier.confirm('n_retry');
      expect(first.success, isFalse);
      var stored = container.read(pendingToolIntentsProvider).single;
      expect(stored.status, ToolIntentStatus.failed);
      expect(stored.outcomeNote, isNull, reason: 'a failure sets no outcome');

      WorkoutWriteService.debugUpsertScheduledResultForTests = null;
      cacheHotel('n_retry'); // the sheet re-plans on retry
      final second = await notifier.retry('n_retry');
      expect(second.success, isTrue);
      stored = container.read(pendingToolIntentsProvider).single;
      expect(stored.status, ToolIntentStatus.executed);
      expect(stored.outcomeLabel, isNull);
      expect(stored.outcomeNote, isNull);
      expect(HiveService.instance.workoutBox.get('schedule_${day(1)}'),
          isNotNull);
    });
  });
}
