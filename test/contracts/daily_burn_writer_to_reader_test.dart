// AS4a-1: from meals and weigh-ins written by the real writers, through the
// boxes and `dailyBurnProvider`, to the words of the Captain's Log. Expected
// values are written out, never computed with the rule. Plan
// docs/plans/athlete-state-as4a1-daily-burn.md, D3, D4.
@Timeout(Duration(minutes: 3))
library;

import 'dart:collection';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/nutrition_write_source.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/daily_burn_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';

import '../helpers/captains_log_fixture.dart';
import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// The Monday of this week as the entry says it, from the calendar alone.
String get _monday {
  final t = DateTime.parse(todayKey);
  final m = DateTime(t.year, t.month, t.day - (t.weekday - 1));
  return '${m.day} ${_months[m.month - 1]}';
}

/// The weigh-ins, counting how often they are walked.
class _Counted extends ListBase<WeightEntryData> {
  _Counted(this._all);
  final List<WeightEntryData> _all;
  int walks = 0;

  @override
  Iterator<WeightEntryData> get iterator {
    walks++;
    return _all.iterator;
  }

  @override
  int get length => _all.length;
  @override
  set length(int _) => throw UnsupportedError('read only');
  @override
  WeightEntryData operator [](int i) => _all[i];
  @override
  void operator []=(int i, WeightEntryData v) => throw UnsupportedError('');
}

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

class _Today extends Notifier<String> {
  @override
  String build() => '2026-12-18'; // a Friday
  void set(String day) => state = day;
}

void main() {
  late Directory tmp;
  final token = NotifierProvider<_Token, String>(_Token.new);
  final tick = NotifierProvider<_Tick, int>(_Tick.new);
  final today = NotifierProvider<_Today, String>(_Today.new);
  HiveService hive() => HiveService.instance;

  setUp(() async {
    tmp = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
  });
  tearDown(() async {
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(tmp);
  });

  DateTime ago(int days) => DateTime.now().subtract(Duration(days: days));

  Future<void> eat(int daysAgo, String meal, {double kcal = 1000}) async {
    final r = await NutritionWriteService.instance.logMeal(
      date: ago(daysAgo),
      mealType: meal,
      items: [
        FoodItem(
            name: 'Rice',
            quantityG: 100,
            calories: kcal,
            protein: 20,
            carbs: 10,
            fat: 3,
            fiber: 2),
      ],
      source: NutritionWriteSource.aiText,
    );
    expect(r.success, isTrue, reason: r.errorMessage);
  }

  Future<void> weigh(int daysAgo, double kg) async {
    final r = await HealthWriteService.instance.logWeight(
        date: ago(daysAgo), weightKg: kg, source: WriteSource.manual);
    expect(r.success, isTrue, reason: r.errorMessage);
  }

  Future<void> profile([Map<String, dynamic> more = const {}]) =>
      hive().userBox.put('profile', {
        'date_of_birth': '1996-05-01',
        'gender': 'male',
        'height_cm': 175.0,
        'current_weight_kg': 80.0,
        'target_weight_kg': 75.0,
        'primary_goal': 'lose_fat',
        ...more,
      });

  /// Ten weeks: 1,000 kcal at lunch and at dinner, 80 kg every morning but the
  /// one 20 days ago.
  Future<void> tenWeeks() async {
    for (var d = 70; d >= 1; d--) {
      await eat(d, 'lunch');
      await eat(d, 'dinner');
    }
    for (var d = 70; d >= 0; d--) {
      if (d != 20) await weigh(d, 80);
    }
    await profile();
  }

  ProviderContainer container(
      {bool ownToday = false, _Counted Function(List<WeightEntryData>)? count}) {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
      if (count != null)
        nutritionHistoryProvider.overrideWith((ref) => buildNutritionHistoryData(
              inputs: NutritionRepository.instance.loadHistoryInputs(),
              todayKey: todayKey,
              weights: count(ref.watch(weightHistoryProvider)),
            )),
      if (ownToday)
        nutritionHistoryProvider.overrideWith((ref) {
          ref.watch(dailyNutritionProvider);
          return buildNutritionHistoryData(
            inputs: NutritionRepository.instance.loadHistoryInputs(),
            todayKey: ref.watch(today),
            weights: ref.watch(weightHistoryProvider),
          );
        }),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  CaptainsLogText? burnOf(CaptainsLog? log) {
    final e = log!.entries.where((e) => e.kind == CaptainsLogKind.dailyBurn);
    return e.isEmpty ? null : captainsLogTextOf(e.single);
  }

  String detail(int food, int ins) =>
      'Worked out from $food good logging days and $ins weigh-in days in the 56 '
      'days up to $_monday. '
      'This is not your calorie target.';

  test('ten weeks of logs, and what changes them', () async {
    await tenWeeks();
    final c = container();
    final sub = c.listen(captainsLogProvider, (_, _) {});
    void says(String line, String? detail) {
      final t = burnOf(sub.read())!;
      expect((t.title, t.lines.single, t.detail), ('DAILY BURN', line, detail));
    }

    const range =
        'By your logs, your weight holds at about 1,800 to 2,200 kcal a day';
    says(range, detail(55, 55));
    expect(burnOf(sub.read())!.chip, 'GOOD READING');

    // The missing weigh-in.
    await weigh(20, 80);
    c.invalidate(weightHistoryProvider);
    await c.pump();
    says(range, detail(55, 56));

    // A dinner deleted: that day has one meal left.
    final dinner = hive().nutritionBox.keys.singleWhere((k) {
      final row = hive().nutritionBox.get(k);
      return row is Map &&
          row['meal_type'] == 'dinner' &&
          row['date'] == daysAgo(20);
    }) as String;
    final gone = await NutritionWriteService.instance.deleteLog(logKey: dinner);
    expect(gone.success, isTrue, reason: gone.errorMessage);
    c.invalidate(dailyNutritionProvider);
    await c.pump();
    says(range, detail(54, 56));

    // A meal logged for that day again.
    await eat(20, 'dinner');
    c.invalidate(dailyNutritionProvider);
    await c.pump();
    says(range, detail(55, 56));

    // A restore brings heavier earlier weeks: a kilo lost in four weeks.
    for (var d = 70; d >= 0; d--) {
      final day = daysAgo(d);
      await hive().healthBox.put('weight_$day', {
        'type': 'weight_log',
        'date': day,
        'weight_kg': 80 + d * 0.25 / 7,
      });
    }
    c.invalidate(weightHistoryProvider);
    c.read(tick.notifier).bump();
    await c.pump();
    // 0.25 kg a week is 275 kcal a day more than the 2,000 eaten.
    says('By your logs, your weight holds at about 2,000 to 2,500 kcal a day',
        detail(55, 56));

    // A day after today, from a wrong clock, cuts nothing off.
    await profile({'goal_changed_at': '2099-01-01T06:30:00.000Z'});
    c.invalidate(userProfileProvider);
    await c.pump();
    says('By your logs, your weight holds at about 2,000 to 2,500 kcal a day',
        detail(55, 56));

    // A goal set today counts from today: only a later day is a wrong clock's.
    await profile({'goal_changed_at': '${daysAgo(0)}T06:30:00.000Z'});
    c.invalidate(userProfileProvider);
    await c.pump();
    says(
        '0 of 14 food days and 1 of 8 weigh-ins.',
        'A food day has food at two or more different meals. Counts from the '
            'day your goal was last set.');

    // A goal set yesterday: nothing before it counts. Its day is in the window
    // from today's reading on.
    await profile({'goal_changed_at': '${daysAgo(1)}T06:30:00.000Z'});
    c.invalidate(userProfileProvider);
    await c.pump();
    says(
        '1 of 14 food days and 2 of 8 weigh-ins.',
        'A food day has food at two or more different meals. Counts from the '
            'day your goal was last set.');

    // What the target stands on until then, from the stored profile; it follows
    // a correction being accepted.
    expect(burnOf(sub.read())!.soFar, isNull);
    final yesterday = {'goal_changed_at': '${daysAgo(1)}T06:30:00.000Z'};
    await profile({...yesterday, 'tdee': 2684});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(burnOf(sub.read())!.soFar,
        startsWith('For now the app plans with about 2,700 kcal a day (an estimate).'));
    await profile({
      ...yesterday,
      'tdee': 2415,
      'lifestyle_activity': 'desk_job',
      'burn_correction_pct': -10,
      'burn_correction_basis': 'desk_job|light|mifflin',
    });
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(burnOf(sub.read())!.soFar,
        'For now the app plans with about 2,400 kcal a day (an estimate), '
        'learned from your earlier logs. Your target is 1,587, lower so that '
        'you lose weight.');

    // A restore writes the box and leaves the profile in memory as it was.
    await profile({...yesterday, 'tdee': 2210});
    c.read(tick.notifier).bump();
    await c.pump();
    expect(burnOf(sub.read())!.soFar, contains('about 2,200 kcal'));

    // Under 18: no such entry, not even its progress.
    await profile({'date_of_birth': '${DateTime.now().year - 17}-01-01'});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(burnOf(sub.read()), isNull);
    expect(sub.read()!.hasFailed, isFalse);
  });

  test('a profile write of something else computes nothing again', () async {
    await tenWeeks();
    late _Counted weights;
    final c = container(count: (w) => weights = _Counted(w));
    // Its own notifications say nothing: an equal answer notifies nobody.
    final sub = c.listen(dailyBurnProvider, (_, _) {});
    expect(sub.read()!.reading.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    final once = weights.walks;
    expect(once, greaterThan(0));
    await profile({'full_name': 'New Name', 'city': 'Pune'});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(c.read(userProfileProvider)['city'], 'Pune');
    expect(weights.walks, once);
    // What decides the answer does.
    await profile({'gender': 'female'});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(sub.read()!.floorKcal, 1200);
    expect(weights.walks, greaterThan(once));
  });

  test('who may see it: by the newest weight the app knows', () async {
    // 200 cm: 74 kg is a body mass index of 18.5.
    await tenWeeks();
    await profile({'height_cm': 200.0, 'current_weight_kg': 80.0});
    final c = container();
    final sub = c.listen(dailyBurnProvider, (_, _) {});
    expect(sub.read(), isNotNull);

    // A weigh-in from Health Connect does not reach the profile.
    Future<void> synced(double kg) async {
      await hive().healthBox.put('weight_$todayKey', {
        'type': 'weight_log',
        'date': todayKey,
        'weight_kg': kg,
        'source': 'health_connect',
      });
      c.invalidate(weightHistoryProvider);
      await c.pump();
    }

    await synced(73.9);
    expect(sub.read(), isNull, reason: 'underweight by now');
    await synced(74);
    expect(sub.read(), isNotNull);

    // The other way: the profile still says a weight that was too low.
    await profile({'height_cm': 200.0, 'current_weight_kg': 60.0});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(sub.read(), isNotNull);
    // Without a weigh-in of the last weeks the profile decides.
    await hive().healthBox.clear();
    c.invalidate(weightHistoryProvider);
    await c.pump();
    expect(sub.read(), isNull);
    await profile({'height_cm': 200.0, 'current_weight_kg': 75.0});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(sub.read(), isNotNull);
  });

  test('another account, and signed out', () async {
    await tenWeeks();
    final c = container();
    final sub = c.listen(dailyBurnProvider, (_, _) {});
    expect(sub.read()!.reading.kcal, moreOrLessEquals(2000, epsilon: 0.01));
    expect(sub.read()!.floorKcal, 1500);
    await HiveUserSession.openForUser(_otherUser);
    c.read(token.notifier).set(_otherUser);
    await c.pump();
    expect(sub.read(), isNull, reason: 'no profile there');
    await profile({'gender': 'female'});
    c.invalidate(userProfileProvider);
    await c.pump();
    expect(sub.read()!.reading.foodDays, 0);
    expect(sub.read()!.floorKcal, 1200);
    c.read(token.notifier).set('<anon>');
    await c.pump();
    expect(sub.read(), isNull);
  });

  test('a small woman who eats 1,100 a day: no number under the app\'s least',
      () async {
    for (var d = 70; d >= 1; d--) {
      await eat(d, 'lunch', kcal: 550);
      await eat(d, 'dinner', kcal: 550);
      await weigh(d, 50);
    }
    await profile(
        {'gender': 'female', 'height_cm': 157.0, 'current_weight_kg': 50.0});
    final t = burnOf(container().read(captainsLogProvider))!;
    expect(t.lines,
        ['By your logs, your weight holds at about 1,200 kcal a day or less']);
    expect(
        t.detail,
        endsWith('up to $_monday. This is not your calorie target, and not a '
            'limit on what to eat. Food or drinks that were not logged make '
            'this number too low.'));
    expect(t.chip, 'GOOD READING');
  });

  test('signed out, and a closing session: no source is read', () async {
    await tenWeeks();
    final out = container();
    out.read(token.notifier).set('<anon>');
    expect(out.read(dailyBurnProvider), isNull);
    expect(out.exists(userProfileProvider), isFalse);
    await HiveUserSession.closeAll();
    final c = container();
    expect(c.read(dailyBurnProvider), isNull);
    expect(c.exists(nutritionHistoryProvider), isFalse);
  });

  test('from Friday to Monday the entry changes once, on Monday', () async {
    // 2,000 a day up to Sunday the 13th of December, 3,000 from the 14th on.
    for (var d = 0; d < 70; d++) {
      final day = istDateStr(DateTime.utc(2026, 12, 21 - d, 6));
      final kcal = day.compareTo('2026-12-14') < 0 ? 1000.0 : 1500.0;
      await hive().nutritionBox.put(
          'nlog_l_$d', mealRow(day, 'lunch', ['Rice'], kcal: kcal));
      await hive().nutritionBox.put(
          'nlog_d_$d', mealRow(day, 'dinner', ['Roti'], kcal: kcal));
      await hive().healthBox.put('weight_$day',
          {'type': 'weight_log', 'date': day, 'weight_kg': 80.0});
    }
    await profile();
    final c = container(ownToday: true);
    final seen = <String>[];
    void look() {
      final t = burnOf(c.read(captainsLogProvider))!;
      seen.add('${t.lines.single} | ${t.detail!.split(' up to ').last}');
    }

    c.listen(captainsLogProvider, (_, _) {});
    for (final day in ['2026-12-18', '2026-12-19', '2026-12-20', '2026-12-21']) {
      c.read(today.notifier).set(day);
      await c.pump();
      look();
    }
    const before =
        'By your logs, your weight holds at about 1,800 to 2,200 kcal a day | '
        '14 Dec. This is not your calorie target.';
    expect(seen.take(3), [before, before, before]);
    // Seven of 55 food days, 5 of 39 weekdays and 2 of 16 weekend days, hold
    // 1,000 more: about 130 on the middle.
    expect(
        seen.last,
        'By your logs, your weight holds at about 1,900 to 2,300 kcal a day | '
        '21 Dec. This is not your calorie target.');
  });
}
