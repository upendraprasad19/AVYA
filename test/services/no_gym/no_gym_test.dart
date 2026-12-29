// No gym for a while (first month 3c, plan docs/plans/2026-12-29-first-month-3c-no-gym.md):
// the real service over real Hive, the real exercise library and generator, swaps,
// sick days, a rebuild, an extra week and the coach's travel tool.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/no_gym_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_rules.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_store.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_write_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/hotel_workout_planner.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/equipment_capability.dart';

import '../../helpers/hive_test_setup.dart';

// Mon 10 March 2031; the plan is the real one, four days a week.
const mon = '2031-03-10';
String day(int i) => DaySwapRules.addDays(mon, i);

final service = NoGymService.instance;
final sick = SickDaysService.instance;
final store = SickDaysStore.instance;

Map<String, dynamic> row(String date) =>
    Map<String, dynamic>.from(HiveService.instance.workoutBox.get('schedule_$date') as Map);
Future<void> put(Map<String, dynamic> r) => HiveService.instance.workoutBox.put('schedule_${r['date']}', r);

/// A row without the stamps every write renews.
Map<String, dynamic> content(String date) =>
    row(date)..removeWhere((k, _) => k == 'updated_at_ms' || k == 'source');
Map<String, Map<String, dynamic>> plan() => {for (var i = 0; i < 28; i++) day(i): content(day(i))};

final _bare = EquipmentVocab.effectiveItems('bodyweight', null, null);
bool bodyweight(String date) =>
    row(date)['type'] == 'workout' &&
    (row(date)['exercises'] as List).isNotEmpty &&
    [
      for (final part in ['exercises', 'warmup', 'cooldown', 'finisher']) ...?(row(date)[part] as List?),
    ].every((e) => EquipmentCapability.canPerform((e as Map)['equipment_needed'], _bare));

void clock(String day, [int hour = 10]) =>
    setTestClockTo(DateTime.parse('${day}T${hour.toString().padLeft(2, '0')}:00:00+05:30'));

void main() {
  late Directory dir;
  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    store.debugReset();
    SwapService.debugOnPlanPushForTests = () {};
    clock(mon);
    final box = HiveService.instance.exerciseBox;
    for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List).cast<Map>()) {
      await box.put('${r['id'] ?? r['name']}', Map<String, dynamic>.from(r));
    }
    await HiveService.instance.userBox.put('profile', {
      'id': 'A',
      'onboarding_completed_at': '2031-02-01T10:00:00Z',
      'primary_goal': 'build_muscle',
      'fitness_experience': 'beginner',
      'equipment_access': 'full_gym',
      'days_per_week': 4,
      'injuries': ['none'],
    });
    await WorkoutScheduleReadService.instance.generateAndSchedule(
        goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 4, startDate: DateTime(2031, 3, 10));
  });
  tearDown(() async {
    SwapService.debugOnPlanPushForTests = null;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  List<String> workoutsIn(int from, int to) =>
      [for (var i = from; i < to; i++) if (row(day(i))['type'] == 'workout') day(i)];

  test('three days: their workouts need nothing, rest stays rest, the gym comes back by itself', () async {
    final before = plan();
    final shown = service.preview(day(0), 3);
    await service.start(day(0), 3);
    final changed = workoutsIn(0, 3);
    expect(changed, isNotEmpty);
    expect([for (final r in shown) r['date']], changed, reason: 'what was shown');
    for (var i = 0; i < 28; i++) {
      if (changed.contains(day(i))) {
        expect(bodyweight(day(i)), isTrue, reason: day(i));
        final was = before[day(i)]!;
        expect((row(day(i))['workout_name'], row(day(i))['week'], row(day(i))['workout_day_index']),
            (was['workout_name'], was['week'], was['workout_day_index']), reason: 'the same day of the split');
        expect(row(day(i))['exercises'], shown.firstWhere((r) => r['date'] == day(i))['exercises']);
      } else {
        expect(content(day(i)), before[day(i)], reason: day(i));
      }
    }
    expect((service.current()!.until, service.current()!.asks), (day(2), true));
    var pushes = 0;
    SwapService.debugOnPlanPushForTests = () => pushes++;
    expect(await sick.reconcile(), isFalse, reason: 'nothing left to do');
    expect(pushes, 1, reason: 'the first may have been offline');

    await service.gymAgain();
    expect(plan(), before);
    expect(service.current(), isNull);
  });

  test('the words of a day', () {
    expect(
        NoGymCopy.day('Monday', {
          'workout_name': 'Push',
          'exercises': [for (final n in ['A', 'B', 'C', 'D', 'E']) {'exercise_name': n}],
        }),
        'Monday: Push. A, B, C and 2 more.');
  });

  test('one day does not ask again; three more days on the last one', () async {
    await service.start(day(0), 1);
    expect(service.current()!.asks, isFalse);
    await service.start(day(0), 3);
    clock(day(2));
    await service.more();
    expect((service.current()!.from, service.current()!.until), (day(0), day(5)));
    expect([for (final d in workoutsIn(2, 6)) bodyweight(d)], everyElement(isTrue));
    clock(day(6));
    expect(service.current(), isNull);
    await service.more();
    expect(service.current(), isNull, reason: 'over is over');
  });

  test('a rebuild and a new phase during it are bodyweight inside and the plan outside', () async {
    await service.start(day(0), 9);
    await WorkoutScheduleReadService.instance.generateAndScheduleFromDate(
        goal: 'build_muscle', equipment: 'full_gym', daysPerWeek: 4, fromDate: nowWall());
    expect([for (final d in workoutsIn(0, 9)) bodyweight(d)], everyElement(isTrue));
    expect(workoutsIn(9, 28).where(bodyweight), isEmpty);
    await service.gymAgain();
    expect(workoutsIn(0, 28).where(bodyweight), isEmpty);
    expect(plan().values.where((r) => r.containsKey(kGymDayKey)), isEmpty);
  });

  test('a swap: the workout follows the day it lands on', () async {
    await service.start(day(0), 3);
    final inside = workoutsIn(0, 3).last;
    final outside = [for (var i = 3; i < 7; i++) if (row(day(i))['type'] == 'rest') day(i)].first;
    final name = row(inside)['workout_name'];
    // ignore: deprecated_member_use
    final r = await SwapService.instance
        .swapDays(dateA: inside, dateB: outside, origin: DaySwapOrigin.homePicker, isPro: true);
    expect(r, isA<DaySwapDone>());
    await sick.reconcile();
    expect((row(outside)['workout_name'], bodyweight(outside)), (name, false));
    expect(row(outside).containsKey(kGymDayKey), isFalse);
    expect((row(outside)['is_swapped'], row(outside)['original_date']), (true, inside), reason: 'still marked moved');
    expect(row(inside)['type'], 'rest');
  });

  test('sick on top of it: better brings the bodyweight workout, a gym again the gym one', () async {
    final before = plan();
    await service.start(day(0), 3);
    final d = workoutsIn(0, 3).first;
    clock(d);
    await sick.add(isPro: false);
    expect((row(d)['type'], row(d)['reason']), ('rest', 'sick'));
    await sick.better();
    expect(bodyweight(d), isTrue);
    await sick.add(isPro: false);
    await service.gymAgain();
    expect(row(d)['type'], 'rest');
    await sick.better();
    expect(content(d), before[d]);
  });

  test('own templates, a done day and the coach\'s hotel workout are left alone', () async {
    final days = workoutsIn(0, 7);
    await put({...row(days[0]), 'template_id': 'tmpl_1'});
    await put({...row(days[1]), 'status': 'completed'});
    await put({...row(days[2]), 'generated_via': 'ai_coach_hotel'});
    final before = {for (final d in days.take(3)) d: row(d)};
    expect([for (final r in service.preview(day(0), 7)) r['date']], [days[3]]);
    await service.start(day(0), 7);
    expect({for (final d in days.take(3)) d: row(d)}, before);
    expect(bodyweight(days[3]), isTrue);
  });

  test('done without a gym: it stays what was done, and later weeks copy the gym workout', () async {
    final before = plan();
    final peak = workoutsIn(14, 21).first;
    clock(day(14));
    await service.start(day(14), 7);
    await put({...row(peak), 'status': 'completed', 'completed_at': '${peak}T08:00:00'});
    await service.gymAgain();
    expect(bodyweight(peak), isTrue);
    final planned = sick.asPlanned(row(peak));
    expect(planned['exercises'], before[peak]!['exercises']);
    expect(planned['status'], 'completed');
    clock(day(28));
    expect(await WorkoutScheduleWriteService.instance.holdWeek(), HoldWeekOutcome.written);
    for (var i = 0; i < 7; i++) {
      expect(row(day(28 + i))['exercises'], before[day(14 + i)]!['exercises'], reason: day(28 + i));
      expect(row(day(28 + i)).containsKey(kGymDayKey), isFalse);
    }
  });

  test('only days from today on; a restored old copy is brought again', () async {
    final first = workoutsIn(0, 7).first;
    final before = content(first);
    clock(DaySwapRules.addDays(first, 1));
    await service.start(day(0), 7);
    expect(content(first), before);
    final later = workoutsIn(0, 7).last;
    await put({...row(later)[kGymDayKey] as Map<String, dynamic>, 'date': later, 'week': 1});
    expect(await sick.reconcile(), isTrue);
    expect(bodyweight(later), isTrue);
    final r = await WorkoutWriteService.instance.upsertScheduled(
        date: DaySwapRules.utcDate(later), entry: before, source: WriteSource.restore);
    expect(r.success, isTrue);
    expect(row(later)['exercises'], before['exercises'], reason: 'the restore replays as it is');
  });

  test('asked in the evening it starts tomorrow; what needs nothing and what was edited stay', () async {
    final days = workoutsIn(0, 7);
    clock(days[0], 21);
    final before = content(days[0]);
    await service.start(DaySwapRules.addDays(days[0], 1), 6);
    expect(content(days[0]), before);
    // An exercise with equipment put into the bodyweight workout by hand.
    final mine = row(days[1]);
    await put({
      ...mine,
      'exercises': [
        ...mine['exercises'] as List,
        {'exercise_name': 'Bar Curl', 'equipment_needed': ['barbell']},
      ],
    });
    expect(await sick.reconcile(), isFalse);
    await service.gymAgain();
    await put({
      ...row(days[1]),
      'exercises': [
        {'exercise_name': 'Push Up', 'equipment_needed': ['bodyweight']},
      ],
    });
    expect([for (final r in service.preview(days[1], 1)) r['date']], isEmpty);
    await service.start(days[0], 7);
    clock(DaySwapRules.addDays(days[0], 1));
    expect(service.onWrite(days[0], before), isNull, reason: 'a day gone by is not made another');
  });

  test('what needs a bar at home is taken out; the day of the split is found by its name too', () {
    expect(
        bareContent({
          'workout_name': 'Pull',
          'exercises': [
            {'exercise_name': 'Pull Up', 'equipment_needed': ['pull-up bar']},
            {'exercise_name': 'Superman', 'equipment_needed': ['bodyweight']},
          ],
        }),
        {
          'workout_name': 'Pull',
          'exercises': [
            {'exercise_name': 'Superman', 'equipment_needed': ['bodyweight']},
          ],
        });
    final last = workoutsIn(0, 7).last;
    final whole = service.preview(last, 1).single['exercises'];
    HiveService.instance.workoutBox.put('schedule_$last', row(last)..remove('workout_day_index'));
    expect(service.preview(last, 1).single['exercises'], whole);
    // The day of the split counts before a name that another day has too.
    HiveService.instance.workoutBox.put('schedule_$last', {...row(last), 'workout_day_index': 0});
    final first = workoutsIn(0, 7).first;
    expect(service.preview(last, 1).single['exercises'], service.preview(first, 1).single['exercises']);
    expect(service.preview(last, 1).single['exercises'], isNot(whole));
  });

  test('a sick day that stays a workout day belongs to the sick days', () async {
    final d = workoutsIn(0, 7).first;
    await service.start(day(0), 7);
    await put({...row(d), 'reason': 'sick'});
    final was = content(d);
    store.changeNoGym(null);
    await service.bring();
    expect(content(d), was);
    expect(bodyweight(workoutsIn(0, 7).last), isFalse);
  });

  test('switched off: nothing new is changed, and the gym workouts come back', () async {
    final before = plan();
    await service.start(day(0), 7);
    await HiveService.instance.configBox.put(NoGymService.killSwitch, true);
    await sick.reconcile();
    expect(plan(), before);
  });

  test('the same workouts while the profile stands, others for an injury', () async {
    final d = workoutsIn(0, 7);
    final a = service.preview(day(0), 7);
    expect(jsonEncode(service.preview(day(0), 7)), jsonEncode(a));
    await HiveService.instance.userBox.put('profile',
        {...HiveService.instance.userBox.get('profile') as Map, 'injuries': ['shoulder', 'knee', 'wrist']});
    expect(service.preview(day(0), 7), hasLength(d.length));
    expect(jsonEncode(service.preview(day(0), 7)), isNot(jsonEncode(a)));
  });

  test('the missed workout moves first: shown as it will be', () {
    final missed = workoutsIn(0, 7).first;
    final free = [for (var i = 0; i < 7; i++) if (row(day(i))['type'] == 'rest') day(i)].first;
    final shown = service.preview(free, 1, moved: (day: missed, to: free));
    expect(shown.single['workout_name'], row(missed)['workout_name']);
    expect(shown.single['date'], free);
    expect(service.preview(free, 1), isEmpty);
  });

  test('the period survives a sick-day change and the other way round', () async {
    store.changeSore({'knee': mon});
    await service.start(day(0), 3);
    expect(store.sore, {'knee': mon}, reason: 'what hurts is kept beside it');
    await sick.add(isPro: false);
    expect(store.noGym!.until, day(2));
    await service.more();
    expect(store.all().keys, hasLength(3));
  });

  test('the coach\'s travel workout keeps the rest days of a range (one asked day gets its workout)', () async {
    final planner = HotelWorkoutPlanner.instance;
    final out = await planner.plan(days: 7, startDate: mon);
    expect([for (final r in out.rawSchedules) r['date']], workoutsIn(0, 7));
    expect([for (final d in out.days) d.date], workoutsIn(0, 7));
    final free = [for (var i = 0; i < 7; i++) if (row(day(i))['type'] == 'rest') day(i)].first;
    expect((await planner.plan(days: 1, startDate: free)).rawSchedules.single['date'], free);
  });
}
