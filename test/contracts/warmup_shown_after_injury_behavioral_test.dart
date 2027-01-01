// OI-770 (diagnose 5e8c31): a day planned before an injury was reported keeps its stored warm-up and cool-down, and
// no reader shows or counts a move of them that loads the injury. Pure rule first, then the readers over real boxes.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_show_context.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/warmup_cooldown.dart';

const _user = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
const _date = '2026-11-18';

Map<String, dynamic> _move(String name, int secs) => {
      'exercise_id': name,
      'exercise_name': name,
      'logging_type': 'timed',
      'sets': 1,
      'reps': '${secs}s',
      'rest_seconds': 0,
    };

Map<String, dynamic> _lift(String id, String name) => {
      'exercise_id': id,
      'exercise_name': name,
      'logging_type': 'weight_reps',
      'exercise_type': ['compound'],
      'sets': 3,
      'reps': '10',
      'rest_seconds': 90,
      'priority_tier': 1,
    };

Map<String, dynamic> _row() => {
      'date': _date,
      'week': 1,
      'day_of_week': 2,
      'type': 'workout',
      'workout_name': 'Legs',
      'status': 'planned',
      'exercises': [_lift('X1', 'Test Press A'), _lift('X2', 'Test Row B'), _lift('X3', 'Test Curl C')],
      'warmup': [_move('Jumping Jacks', 300), _move('High Knees', 60), _move('Arm Circles', 60)],
      'cooldown': [_move('Slow Walking', 300), _move('Standing Quad Stretch', 30), _move('Standing Lateral Stretch', 30)],
    };

List<String> _names(Object? raw) => [for (final e in raw! as List) (e as Map)['exercise_name'] as String];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('warmup_shown');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tempDir.path,
    );
    Hive.init(tempDir.path);
    GuardedBox.testBypassOwnership = true;
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    await Hive.openBox(HiveService.exerciseBoxName);
    HiveService.instance.markInitializedForTests();
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    await HiveUserSession.openForUser(_user);
    await HiveService.instance.workoutBox.clear();
    await HiveService.instance.userBox.clear();
    await HiveService.instance.configBox.clear();
    SyncService.pausedForSimulation = true;
    SwapService.debugOnPlanPushForTests = () {};
  });

  tearDown(() async {
    SyncService.pausedForSimulation = false;
    SwapService.debugOnPlanPushForTests = null;
    await HiveUserSession.closeAll();
  });

  Future<void> profile(Object? injuries) =>
      HiveService.instance.userBox.put('profile', {'primary_goal': 'build_muscle', 'injuries': injuries});
  Future<void> store() => HiveService.instance.workoutBox.put('schedule_$_date', _row());
  Map<dynamic, dynamic> stored() => HiveService.instance.workoutBox.get('schedule_$_date') as Map;

  group('the rule', () {
    test('what loads the injury goes; Slow Walking leads in for the same time', () {
      final day = WarmupCooldownSelector.shownDay(_row(), {'knee'});
      expect(_names(day['warmup']), ['Slow Walking', 'Arm Circles']);
      expect(((day['warmup'] as List).first as Map)['reps'], '300s');
      expect(_names(day['cooldown']), ['Slow Walking', 'Standing Lateral Stretch']);
      expect(day['exercises'], _row()['exercises']);
    });

    test('nothing to leave out: the row itself', () {
      final row = _row();
      expect(WarmupCooldownSelector.shownDay(row, const {}), same(row));
      expect(WarmupCooldownSelector.shownDay(row, {'neck'}), same(row));
      final bare = <String, dynamic>{'type': 'rest'};
      expect(WarmupCooldownSelector.shownDay(bare, {'knee'}), same(bare));
    });

    test('a warm-up that would be only the walk gets Deep Breathing, a cool-down is never empty', () {
      final row = {
        'warmup': [_move('Cycling (Stationary)', 240), _move('High Knees', 60)],
        'cooldown': [_move('Standing Quad Stretch', 30)],
      };
      final day = WarmupCooldownSelector.shownDay(row, {'knee'});
      expect(_names(day['warmup']), ['Cycling (Stationary)', 'Deep Breathing']);
      expect(_names(day['cooldown']), ['Deep Breathing']);
      expect(((day['warmup'] as List).last as Map)['category'], 'warmup');
      expect(((day['cooldown'] as List).last as Map)['category'], 'cooldown');
      expect(((day['warmup'] as List).last as Map)['reps'], '60s');
      expect(((day['cooldown'] as List).last as Map)['reps'], '60s');
    });

    // A 30-minute day leads in for 60 seconds, a 60-minute day for 180.
    test('the walk is a warm-up move of the lead-in it replaces, short ones too', () {
      for (final seconds in [60, 180, 300]) {
        final day = WarmupCooldownSelector.shownDay({
          'warmup': [_move('Jumping Jacks', seconds), _move('Arm Circles', 60)],
        }, {'knee'});
        final walk = (day['warmup'] as List).first as Map;
        expect([walk['exercise_name'], walk['reps'], walk['category']], ['Slow Walking', '${seconds}s', 'warmup']);
      }
    });

    test('a move is known by either key of its name; the walk takes the time the minutes count', () {
      final row = {
        'warmup': [
          {..._move('Jumping Jacks', 0), 'reps': '5 min'},
          {'name': ' High Knees ', 'reps': '60s'},
          _move('Arm Circles', 60),
        ],
      };
      final day = WarmupCooldownSelector.shownDay(row, {'knee'});
      expect(_names(day['warmup']), ['Slow Walking', 'Arm Circles']);
      expect(((day['warmup'] as List).first as Map)['reps'], '300s');
    });

    test('a move it does not know, and an entry it cannot read, stay', () {
      final row = {
        'warmup': [_move('Jumping Jacks', 60), _move('My Own Drill', 60), 'odd'],
      };
      expect((WarmupCooldownSelector.shownDay(row, {'knee'})['warmup'] as List).skip(1).map((e) => e is Map ? e['exercise_name'] : e),
          ['My Own Drill', 'odd']);
    });

    test('two moves that only older plans hold go as well', () {
      final row = {
        'warmup': [_move('Jump Rope', 300), _move('Arm Circles', 30), _move('Wrist Rotations', 30)],
        'cooldown': [_move('Slow Walking', 300), _move('Standing Toe Touch', 30), _move('Side Bend Stretch', 30)],
      };
      final wrist = WarmupCooldownSelector.shownDay(row, {'wrist'});
      expect(_names(wrist['warmup']), ['Slow Walking', 'Arm Circles']);
      expect(_names(wrist['cooldown']), ['Slow Walking', 'Standing Toe Touch', 'Side Bend Stretch']);
      final back = WarmupCooldownSelector.shownDay(row, {'lower_back'});
      expect(_names(back['warmup']), ['Jump Rope', 'Arm Circles', 'Wrist Rotations']);
      expect(_names(back['cooldown']), ['Slow Walking']);
    });

    test('switched off, every move is shown', () async {
      await HiveService.instance.configBox.put('disable_warmup_injury_filter', true);
      final row = _row();
      expect(WarmupCooldownSelector.shownDay(row, {'knee'}), same(row));
    });

    // The plan made after the injury and the older plan as it is shown leave the same moves out.
    test('the same moves as a plan made after the injury leaves out, for every injury and kind of day', () {
      WorkoutDay attach(String name, String level, List<String> injuries) => WarmupCooldownSelector.attach([
            WeekPlan(weekNumber: 1, weekInPhase: 1, overloadNotes: '', workoutDays: [
              WorkoutDay(dayNumber: 1, name: name, focus: name, exercises: const []),
            ]),
          ], level, const [], injuries: injuries).single.workoutDays.single;
      List<String> names(List<PlannedExercise> l) => [for (final e in l) e.exerciseName];
      var left = 0;
      for (final name in ['Push', 'Pull', 'Legs', 'Upper', 'Full Body', 'Shoulders & Arms']) {
        for (final level in ['beginner', 'advanced']) {
          final before = attach(name, level, const []);
          for (final injury in InjuryVocab.canonicalTokens) {
            final after = attach(name, level, [injury]);
            final shown = WarmupCooldownSelector.shownDay(before.toMap(), {injury});
            // The lead-in may be another safe one: a new plan has the whole list to choose from.
            expect(_names(shown['warmup']).skip(1), names(after.warmup).skip(1), reason: '$name $level $injury');
            expect(_names(shown['cooldown']), names(after.cooldown), reason: '$name $level $injury');
            for (final n in [..._names(shown['warmup']), ..._names(shown['cooldown'])]) {
              expect(WarmupCooldownSelector.moveInjuries[n], isNot(contains(injury)), reason: '$n for $injury');
            }
            if (_names(shown['warmup']).join() != names(before.warmup).join()) left++;
          }
        }
      }
      expect(left, greaterThan(20), reason: 'the cases do leave moves out');
    });
  });

  group('the readers', () {
    test('Train shows the day without them, and counts what it shows; the stored day keeps all', () async {
      await store();
      await profile(const ['none']);
      final before = workoutDayForDate(DateTime.parse(_date))!;
      expect(before.warmup.map((e) => e.name), ['Jumping Jacks', 'High Knees', 'Arm Circles']);

      await profile(const ['knee']);
      final day = workoutDayForDate(DateTime.parse(_date))!;
      expect(day.warmup.map((e) => e.name), ['Slow Walking', 'Arm Circles']);
      expect(day.warmup.first.reps, '300');
      expect(day.cooldown.map((e) => e.name), ['Slow Walking', 'Standing Lateral Stretch']);
      expect(day.budgetMinutes, lessThan(before.budgetMinutes!));
      expect(jsonEncode(stored()), jsonEncode(_row()));

      final list = workoutDayDataFromScheduleRow(_row(), w: 1, finisherContext: FinisherShowContextReader.read());
      expect(list.warmup.map((e) => e.name), day.warmup.map((e) => e.name));
      expect(list.cooldown.map((e) => e.name), day.cooldown.map((e) => e.name));
      expect(list.budgetMinutes, day.budgetMinutes);
      expect(
          homeCardMinutes(WarmupCooldownSelector.shownDay(_row(), FinisherShowContextReader.read().injuries),
              finisher: const []),
          day.budgetMinutes,
          reason: 'Home and Train name the same minutes');

      // The injury is over: the day is as it was planned.
      await profile(const ['none']);
      expect(workoutDayForDate(DateTime.parse(_date))!.warmup.map((e) => e.name),
          ['Jumping Jacks', 'High Knees', 'Arm Circles']);
    });

    test('an old word for the injury counts, and no profile counts as every injury', () async {
      await store();
      await profile('knees');
      expect(FinisherShowContextReader.read().injuries, {'knee'});
      expect(workoutDayForDate(DateTime.parse(_date))!.warmup.map((e) => e.name), ['Slow Walking', 'Arm Circles']);
      await HiveService.instance.userBox.clear();
      expect(FinisherShowContextReader.read().injuries, InjuryVocab.canonicalTokens);
      expect(workoutDayForDate(DateTime.parse(_date))!.cooldown.map((e) => e.name), ['Slow Walking']);
    });

    test('the coach shortens by the minutes the user sees, and writes no move away', () async {
      await store();
      await profile(const ['knee']);
      final seen = workoutDayForDate(DateTime.parse(_date))!.budgetMinutes!;
      final all = budgetedDayMinutes(_row(), finisher: const [])!;
      expect(all, greaterThan(seen));
      final fits = await WorkoutScheduleService.instance.shortenDay(date: _date, targetMinutes: seen + 1);
      expect(fits.droppedExerciseNames, isEmpty, reason: 'the day already fits');
      expect(fits.estimatedOriginalMinutes, inInclusiveRange(seen, seen + 1));

      // Four exercises; one less fits exactly on the day they see. With the moves they do not see, two would go.
      final row = _row()..['exercises'] = [..._row()['exercises'] as List, _lift('X4', 'Test Raise D')];
      await HiveService.instance.workoutBox.put('schedule_$_date', row);
      int minutesOfThree(Map<String, dynamic> r) =>
          (budgetedDaySeconds({...r, 'exercises': (r['exercises'] as List).take(3).toList()}, finisher: const [])! / 60)
              .ceil();
      final target = minutesOfThree(WarmupCooldownSelector.shownDay(row, {'knee'}));
      expect(minutesOfThree(row), greaterThan(target));
      final res = await WorkoutScheduleService.instance.shortenDay(date: _date, targetMinutes: target);
      expect(res.droppedExerciseNames, ['Test Raise D']);
      expect(res.estimatedTrimmedMinutes, target);
      expect(_names(stored()['warmup']), _names(_row()['warmup']));
    });

    test('a profile that cannot be read counts as every injury', () async {
      await HiveUserSession.closeAll();
      expect(FinisherShowContextReader.read().injuries, InjuryVocab.canonicalTokens);
    });
  });

  // A new reader of the stored moves, or a new caller that prices a day, has to take the shown day. It is named here
  // once it does (or once it writes them).
  test('no other file under lib/ reads the stored moves or prices a day', () {
    final reads = RegExp(r'''\[\s*['"](warmup|cooldown)['"]\s*[,\]]''');
    final prices = RegExp(r'\b(budgetedDayMinutes|budgetedDaySeconds|homeCardMinutes|homeShownMinutes|estimateDay\w*FromPlanDay)\s*\(');
    final reading = <String>{}, pricing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      final code = f.readAsLinesSync().where((l) => !l.trimLeft().startsWith('//')).join('\n');
      if (reads.hasMatch(code)) reading.add(path);
      if (prices.hasMatch(code)) pricing.add(path);
    }
    expect(reading, {
      'lib/core/services/template_service.dart', // writes them
      'lib/features/train/providers/train_provider.dart',
      // Reads its own copy of a begun workout: the moves the screen was showing.
      'lib/features/train/services/unfinished_workout_codec.dart',
      'lib/shared/repositories/plan_engine/session_budget.dart',
      'lib/shared/repositories/plan_engine/warmup_cooldown.dart',
    });
    expect(pricing, {
      'lib/core/services/day_card_recorder.dart',
      'lib/core/services/swap_service.dart',
      'lib/features/ai_coach/providers/coach_opening_provider.dart', // homeShownMinutes: the shown day
      'lib/features/home/screens/home_screen.dart',
      'lib/features/profile/providers/week_recap_provider.dart',
      'lib/features/train/providers/train_provider.dart',
      'lib/shared/repositories/plan_engine/session_budget.dart',
      'lib/shared/repositories/plan_engine/session_estimate.dart',
    });
  });
}
