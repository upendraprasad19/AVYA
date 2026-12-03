// Behavioral regression — W2.6: informational bodyweight-trend nudge.
//
// Wires the previously-dead TrainingHistoryAnalyzer.bodyweightTrendSignal()
// (28d-vs-prior-28d mean) into PatternDetector as a LOW-severity insight. Pins:
//   • a meaningful trend on a non-conflict goal surfaces the nudge (low);
//   • DEDUP-ON-OUTCOME: when _weightTrendAlert (14-day, goal-conflict) fires,
//     the nudge does NOT (never two weight cards);
//   • flat / insufficient data → no nudge;
//   • kill-switch disable_bodyweight_trend_nudge → no nudge;
//   • GOAL COVERAGE: every FitnessGoals token (+ empty goal) yields a non-empty
//     message — the nudge is the sole weight signal for 3 of the 5 goals.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/pattern_detector.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testUser = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('test_bw_trend');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tempDir.path,
    );
    Hive.init(tempDir.path);
    GuardedBox.testBypassOwnership = true;
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  setUp(() async {
    for (final name in [
      HiveService.configBoxName,
      HiveService.migrationBoxName,
      'userBox_aaaaaaaa',
      'workoutBox_aaaaaaaa',
      'nutritionBox_aaaaaaaa',
      'healthBox_aaaaaaaa',
      'coachBox_aaaaaaaa',
    ]) {
      if (Hive.isBoxOpen(name)) await Hive.box(name).close();
      try {
        await Hive.deleteBoxFromDisk(name);
      } catch (_) {}
    }
    await Hive.openBox(HiveService.configBoxName);
    await Hive.openBox(HiveService.migrationBoxName);
    HiveService.instance.markInitializedForTests();
    await HiveUserSession.openForUser(testUser);
  });

  tearDown(() async {
    await HiveUserSession.closeAll();
  });

  // Seed healthBox weight rows: list of (daysAgo, kg). Feeds BOTH
  // bodyweightTrendSignal (28-day windows) and the weight alert (the dedup),
  // which read the same weigh-in list (deviceWeighIns).
  Future<void> seedWeights(List<List<num>> rows) async {
    final hb = HiveService.instance.healthBox;
    await hb.clear();
    final now = DateTime.now();
    for (final r in rows) {
      final date = now.subtract(Duration(days: r[0].toInt()));
      final iso = date.toIso8601String();
      await hb.put('weight_$iso', {'date': iso, 'weight_kg': r[1].toDouble()});
    }
  }

  Future<void> setGoal(String goal) async {
    await HiveService.instance.userBox.put('profile', {'primary_goal': goal});
  }

  List<CoachingInsight> nudges(List<CoachingInsight> all) =>
      all.where((i) => i.patternId.startsWith('bodyweight_trend')).toList();

  test('meaningful up-trend on a neutral goal surfaces a LOW nudge', () async {
    await setGoal('general_fitness');
    await seedWeights([
      [2, 71.2], [10, 71.2], // recent 28d mean 71.2
      [35, 70.0], [45, 70.0], // prior 28d mean 70.0  → +1.2
    ]);
    final got = nudges(PatternDetector.instance.analyze());
    expect(got, hasLength(1));
    expect(got.first.patternId, 'bodyweight_trend_up');
    expect(got.first.severity, InsightSeverity.low);
    expect(got.first.userMessage.trim(), isNotEmpty);
  });

  test('DEDUP: when _weightTrendAlert fires, the nudge does NOT', () async {
    await setGoal('lose_fat');
    await seedWeights([
      [1, 72.0], [13, 70.5], // 14d delta +1.5 → weight_trend_up fires (HIGH)
      [35, 70.0], [45, 70.0], // 28d mean still up → nudge WOULD be eligible
    ]);
    final all = PatternDetector.instance.analyze();
    expect(all.any((i) => i.patternId == 'weight_trend_up'), isTrue,
        reason: 'the existing goal-conflict alert must fire');
    expect(nudges(all), isEmpty,
        reason: 'the nudge must dedup on the alert outcome (no two weight cards)');
  });

  test('flat / insufficient trend → no nudge', () async {
    await setGoal('general_fitness');
    await seedWeights([
      [2, 70.0], [10, 70.0], [35, 70.0], [45, 70.0], // signal 0.0
    ]);
    expect(nudges(PatternDetector.instance.analyze()), isEmpty);
  });

  test('kill-switch disable_bodyweight_trend_nudge → no nudge', () async {
    await setGoal('general_fitness');
    await seedWeights([
      [2, 71.2], [10, 71.2], [35, 70.0], [45, 70.0],
    ]);
    await HiveService.instance.configBox
        .put('disable_bodyweight_trend_nudge', true);
    expect(nudges(PatternDetector.instance.analyze()), isEmpty);
  });

  test('GOAL COVERAGE: every FitnessGoals token + empty goal gets a message',
      () async {
    // Recent rows all equal (14d delta 0 → _weightTrendAlert never fires, so no
    // dedup interference) but +1.0 above the prior 28d mean → nudge eligible.
    final seed = [
      [2, 71.0], [8, 71.0], [12, 71.0],
      [35, 70.0], [45, 70.0],
    ];
    final messages = <String, String>{};
    for (final goal in [...FitnessGoals.tokens, '']) {
      await setGoal(goal);
      await seedWeights(seed);
      final got = nudges(PatternDetector.instance.analyze());
      expect(got, hasLength(1), reason: 'nudge missing for goal="$goal"');
      expect(got.first.userMessage.trim(), isNotEmpty,
          reason: 'empty message for goal="$goal"');
      expect(got.first.patternId, 'bodyweight_trend_up');
      messages[goal] = got.first.userMessage;
    }
    // The copy must be GOAL-AWARE, not one-size-fits-all: on the SAME up-trend a
    // surplus goal (on-track) reads differently from a deficit goal (review).
    expect(messages['build_muscle'], isNot(messages['lose_fat']),
        reason: 'goal-aware copy must branch on goal, not just interpolate kg');
    expect(messages['strength'], messages['build_muscle'],
        reason: 'surplus goals share the confirming up-trend copy');
  });

  // ── OI-538 4e-ii-a2-ii-a: the alert and the signal on the ONE weight rule ──
  //
  // The clock is pinned to a PAST instant inside each test only (d4c7a1: a
  // pinned FUTURE date lets a row pass a window either way), and every seed is
  // a DATE-ONLY key, as every production writer stores it.
  group('one weight rule (4e-ii-a2-ii-a)', () {
    const minus = '−';
    String day(int daysAgo) =>
        istDateStr(nowWall().subtract(Duration(days: daysAgo)));

    setUp(() {
      setTestClockTo(DateTime(2026, 11, 20, 12));
      addTearDown(resetTestClock);
    });

    // (daysAgo, kg) as date-only weigh-ins; a third element orders a same-day
    // pair (updated_at_ms).
    Future<void> seedDays(List<List<num>> rows) async {
      final hb = HiveService.instance.healthBox;
      await hb.clear();
      var i = 0;
      for (final r in rows) {
        final d = day(r[0].toInt());
        await hb.put('weight_${d}_${i++}', {
          'type': 'weight_log',
          'date': d,
          'weight_kg': r[1].toDouble(),
          'updated_at_ms': r.length > 2 ? r[2] : 0,
        });
      }
    }

    CoachingInsight? alert(List<CoachingInsight> all) {
      final a = all.where((i) => i.patternId.startsWith('weight_trend_'));
      return a.isEmpty ? null : a.single;
    }

    test('an anchor on today-14 fires, measured since that day', () async {
      await setGoal('lose_fat');
      await seedDays([
        [14, 70.0], [0, 71.2],
      ]);
      final a = alert(PatternDetector.instance.analyze());
      expect(a, isNotNull);
      expect(a!.patternId, 'weight_trend_up');
      expect(a.coachNotice,
          'Weight +1.2 kg since ${day(14)}. Opposite of fat loss goal.');
      expect(a.userMessage,
          'Weight +1.2 kg since ${day(14)}. Review calories and activity.');
    });

    test('an anchor on today-27 fires; the nudge is empty', () async {
      await setGoal('lose_fat');
      await seedDays([
        [27, 70.0], [0, 71.2],
      ]);
      final all = PatternDetector.instance.analyze();
      expect(alert(all)?.coachNotice,
          'Weight +1.2 kg since ${day(27)}. Opposite of fat loss goal.');
      expect(nudges(all), isEmpty);
    });

    test('today-28 is outside the lookback: no anchor, one weigh-in, no alert',
        () async {
      await setGoal('lose_fat');
      await seedDays([
        [28, 70.0], [0, 71.2],
      ]);
      expect(alert(PatternDetector.instance.analyze()), isNull);
    });

    test('today-13 is inside the period: first to last', () async {
      await setGoal('lose_fat');
      await seedDays([
        [13, 70.0], [0, 71.2],
      ]);
      expect(alert(PatternDetector.instance.analyze())?.coachNotice,
          'Weight +1.2 kg since ${day(13)}. Opposite of fat loss goal.');
    });

    test('today-14 is the anchor, not inside: an older weigh-in is not used',
        () async {
      await setGoal('lose_fat');
      // Period today-13..today holds only today's 71.2; the anchor is
      // today-14 (71.5): -0.3, no alert. Were today-14 inside, the anchor
      // would be today-20 (70.0) and +1.2 would fire.
      await seedDays([
        [20, 70.0], [14, 71.5], [0, 71.2],
      ]);
      expect(alert(PatternDetector.instance.analyze()), isNull);
    });

    test('two inside plus an anchor: the last inside minus the anchor',
        () async {
      await setGoal('lose_fat');
      await seedDays([
        [20, 70.0], [10, 72.0], [0, 71.2],
      ]);
      expect(alert(PatternDetector.instance.analyze())?.coachNotice,
          'Weight +1.2 kg since ${day(20)}. Opposite of fat loss goal.');
    });

    test('a stale anchor (before the lookback) plus two inside: first to last',
        () async {
      await setGoal('lose_fat');
      await seedDays([
        [40, 71.0], [10, 70.0], [0, 71.2],
      ]);
      expect(alert(PatternDetector.instance.analyze())?.coachNotice,
          'Weight +1.2 kg since ${day(10)}. Opposite of fat loss goal.');
    });

    test('fires on the ROUNDED change: raw +1.04 and +1.0 do not, +1.1 does',
        () async {
      await setGoal('lose_fat');
      await seedDays([
        [10, 70.0], [0, 71.04],
      ]);
      expect(alert(PatternDetector.instance.analyze()), isNull);
      await seedDays([
        [10, 71.0], [0, 72.0],
      ]);
      expect(alert(PatternDetector.instance.analyze()), isNull);
      await seedDays([
        [10, 71.0], [0, 72.1],
      ]);
      expect(alert(PatternDetector.instance.analyze())?.patternId,
          'weight_trend_up');
    });

    test('build_muscle: -1.04 does not fire, -1.1 does (U+2212 minus)',
        () async {
      await setGoal('build_muscle');
      await seedDays([
        [10, 72.0], [0, 70.96],
      ]);
      expect(alert(PatternDetector.instance.analyze()), isNull);
      await seedDays([
        [10, 72.0], [0, 70.9],
      ]);
      final a = alert(PatternDetector.instance.analyze());
      expect(a?.patternId, 'weight_trend_down');
      expect(a?.coachNotice,
          'Weight ${minus}1.1 kg since ${day(10)}. Opposite of muscle building goal.');
      expect(a?.userMessage,
          'Weight ${minus}1.1 kg since ${day(10)}. You may need to eat more.');
    });

    test('DEDUP with a prior-window row: the alert fires and hides the nudge',
        () async {
      await setGoal('lose_fat');
      // Alert: 72.2 - 71.0 (anchor today-27) = +1.2. Nudge: recent mean 71.6
      // vs prior 70.0 = +1.6, eligible; only the dedup line empties it.
      await seedDays([
        [40, 70.0], [27, 71.0], [0, 72.2],
      ]);
      expect(TrainingHistoryAnalyzer.bodyweightTrendSignal(), 1.6);
      final all = PatternDetector.instance.analyze();
      expect(alert(all)?.coachNotice,
          'Weight +1.2 kg since ${day(27)}. Opposite of fat loss goal.');
      expect(nudges(all), isEmpty);
    });

    test('a run straddling IST midnight judges the alert and the nudge at ONE '
        'instant (B-pass A-F2)', () async {
      await setGoal('lose_fat');
      // At the pinned Nov 20: the alert fires (72.2 - 71.0, anchor today-27)
      // and hides the nudge. One day later the anchor leaves the lookback (one
      // weigh-in inside: no alert) and the nudge would be eligible (recent 72.2
      // vs prior mean 70.5). A clock that moves past midnight after its first
      // read must not split the pair.
      await seedDays([
        [41, 70.0], [27, 71.0], [0, 72.2],
      ]);
      var reads = 0;
      final first = DateTime(2026, 11, 20, 23, 59, 59);
      final later = DateTime(2026, 11, 21, 0, 0, 1);
      setTestClock(() => reads++ == 0 ? first : later);
      final all = PatternDetector.instance.analyze();
      expect(alert(all)?.patternId, 'weight_trend_up');
      expect(nudges(all), isEmpty);
    });

    test('a run straddling IST midnight: the nudge signal reads the same day '
        '(B-pass A-F2)', () async {
      await setGoal('general_fitness');
      // At the pinned Nov 20 the today-55 row is in the prior window (signal
      // +1.0, a nudge); one day later it is out (no prior window, no nudge).
      await seedDays([
        [55, 70.0], [0, 71.0],
      ]);
      var reads = 0;
      final first = DateTime(2026, 11, 20, 23, 59, 59);
      final later = DateTime(2026, 11, 21, 0, 0, 1);
      setTestClock(() => reads++ == 0 ? first : later);
      expect(nudges(PatternDetector.instance.analyze()), hasLength(1));
    });

    test('signal: today-27 is recent, today-28 is prior', () async {
      await seedDays([
        [27, 72.0], [28, 70.0],
      ]);
      expect(TrainingHistoryAnalyzer.bodyweightTrendSignal(), 2.0);
    });

    test('signal: today-55 is prior, today-56 is out', () async {
      await seedDays([
        [0, 71.0], [55, 70.0], [56, 50.0],
      ]);
      expect(TrainingHistoryAnalyzer.bodyweightTrendSignal(), 1.0);
    });

    test('signal: a same-day pair counts once (the later write)', () async {
      await seedDays([
        [0, 71.0, 1], [0, 73.0, 2], [30, 70.0],
      ]);
      expect(TrainingHistoryAnalyzer.bodyweightTrendSignal(), 3.0);
    });

    test('signal: an unreadable or future date is dropped', () async {
      await seedDays([
        [0, 71.0], [30, 70.0],
      ]);
      final hb = HiveService.instance.healthBox;
      await hb.put('weight_garbage',
          {'type': 'weight_log', 'date': 'garbage-date', 'weight_kg': 99.0});
      await hb.put('weight_future',
          {'type': 'weight_log', 'date': day(-1), 'weight_kg': 99.0});
      expect(TrainingHistoryAnalyzer.bodyweightTrendSignal(), 1.0);
    });
  });

  test('no Dart file under lib/ declares or calls getWeightHistory '
      '(4e-ii-a2-ii-a pattern detector; 4e-ii-a2-ii-b snapshot, deleted)', () {
    final hits = <String>[
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('getWeightHistory'))
          f.path,
    ];
    expect(hits, isEmpty);
  });
}
