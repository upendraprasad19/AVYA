// The coach speaks first (docs/plans/coach-speaks-first.md): the words and
// their order, when they stand, the facts from Home's own providers over real
// Hive, what stays when the user answers in words, and each button.
// Week of Mon 9 to Sun 15 June 2031.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/ai_service.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/coach_chat_clear.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';
import 'package:icanbefitter/core/utils/part_of_day.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/coach_opening_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/pending_tool_intents_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_opening.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_opening_bubble.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/providers/missed_question_provider.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

const mon = '2031-06-09', tue = '2031-06-10', wed = '2031-06-11';
DateTime ist(String day, String hhmm) =>
    DateTime.parse('${day}T$hhmm:00+05:30');

Map<String, dynamic> workout(
  String date,
  String name, {
  int sets = 3,
  int count = 1,
}) => {
  'date': date,
  'type': 'workout',
  'status': 'planned',
  'workout_name': name,
  'exercises': [
    for (var i = 0; i < count; i++)
      {'exercise_id': 'E$i', 'exercise_name': 'Row $i', 'sets': sets},
  ],
};
Map<String, dynamic> rest(String date) => {
  'date': date,
  'type': 'rest',
  'status': 'rest',
  'workout_name': 'Rest Day',
  'exercises': <Map<String, dynamic>>[],
};

class _Ai implements AiService {
  List<Map<String, dynamic>>? history;
  @override
  Future<AiChatResponse> chat(
    String message,
    Map<String, dynamic> context, {
    List<Map<String, dynamic>>? history,
    String? clientKey,
    bool clientRetry = false,
    CoachCallBudget? budget,
  }) async {
    this.history = history;
    return const AiChatResponse(
      reply: 'Good.',
      modelUsed: 't',
      tokensUsed: 0,
      actions: [],
    );
  }

  @override
  Future<AiChatResponse> chatWithMedia(
    String message,
    String mediaUrl,
    String mediaType,
    Map<String, dynamic> context, {
    String? clientKey,
    CoachCallBudget? budget,
  }) => chat(message, context);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const a = CoachOpeningAction.values;
  CoachOpening? say({
    bool homeSpeaks = false,
    Map<String, dynamic>? row,
    int? minutes = 45,
    MissedToday? missed,
    bool putAway = false,
    bool hasTrained = true,
    ({int eaten, int target})? protein = (eaten: 40, target: 120),
    bool aiOpen = true,
    int hour = 17, // the same IST day under UTC too
  }) => coachOpeningOf(
    homeSpeaks: homeSpeaks,
    row: row,
    workout: '${row?['workout_name'] ?? 'Workout'}',
    rank: 'Petty Officer',
    now: DateTime(2031, 6, 10, hour),
    minutes: minutes,
    missed: missed,
    putAway: putAway,
    hasTrained: hasTrained,
    next: (date: DateTime(2031, 6, 11), name: 'Pull'),
    protein: protein,
    aiOpen: aiOpen,
  );
  const missed = (day: mon, yesterday: true, workout: 'Push');
  final push = workout(tue, 'Push day');
  final done = {...push, 'status': 'completed'};

  group('the words', () {
    test('a workout, by the part of the day, with its minutes', () {
      expect(
        say(row: push)!.text,
        "Evening, Petty Officer. Push day is on today's orders. "
        'About 45 minutes.',
      );
      expect(say(row: push)!.actions, [a[0], a[1]]);
      expect(say(row: push, hour: 8)!.text, startsWith('Morning, '));
      expect(say(row: push, hour: 13)!.text, startsWith('Afternoon, '));
      expect(say(row: push, minutes: 40)!.actions, [CoachOpeningAction.start]);
      final untold = say(row: push, minutes: null)!;
      expect(untold.text, endsWith("today's orders."));
      expect(untold.actions, [CoachOpeningAction.start]);
    });

    test('Home speaks: nothing, whatever the day', () {
      for (final row in [push, done, rest(tue), null]) {
        expect(say(homeSpeaks: true, row: row, missed: missed), isNull);
      }
    });

    test('done, missed, put away: in this order', () {
      final d = say(row: done, missed: missed, putAway: true)!;
      expect(d.text, 'Push day carried out. Well done, Petty Officer.');
      expect(d.actions, [CoachOpeningAction.askFood]);
      expect(say(row: done, aiOpen: false)!.actions, isEmpty);
      expect(say(row: done, protein: null)!.actions, isEmpty);
      expect(say(row: {'status': 'completed', 'type': 'logged'}), isNotNull);

      final m = say(row: rest(tue), missed: missed)!;
      expect(
        m.text,
        "Yesterday's Push is still on the orders. Carry it out today?",
      );
      expect(m.actions, [
        CoachOpeningAction.carryOut,
        CoachOpeningAction.leave,
      ]);
      expect(
        say(
          row: rest(wed),
          missed: (day: mon, yesterday: false, workout: 'Push'),
        )!.text,
        startsWith("Monday's Push"),
      );
      expect(say(row: push, missed: missed, putAway: true), isNull);
      expect(say(row: rest(tue), putAway: true), isNull);
    });

    test('a planned rest day; food only when it may be spoken of', () {
      final r = say(row: rest(tue))!;
      expect(
        r.text,
        'Shore leave today, Petty Officer. Protein stands at 40 of 120 g. '
        'Pull is next, tomorrow.',
      );
      expect(r.actions, [CoachOpeningAction.logMeal]);
      final plain = say(row: rest(tue), protein: null)!;
      expect(
        plain.text,
        'Shore leave today, Petty Officer. Pull is next, tomorrow.',
      );
      expect(plain.actions, isEmpty);
    });

    test('no workout and no planned rest: Home\'s own sentence', () {
      expect(say()!.text, startsWith('No workout scheduled for today.'));
      expect(
        say(row: rest(tue), hasTrained: false)!.text,
        'Your first workout is tomorrow: Pull.',
      );
      expect(say()!.actions, isEmpty);
    });

    test('a skipped day, a moved day: nothing', () {
      expect(say(row: {...push, 'status': 'skipped'}), isNull);
      expect(say(row: {...push, 'status': 'moved'}), isNull);
    });
  });

  group('when it stands', () {
    final now = ist(wed, '18:00');
    CoachTurn turn(String day, String at, String text, {bool user = true}) =>
        (at: ist(day, at), user: user, text: text);
    bool stands(List<CoachTurn> turns, {DateTime? finished}) => openingStands(
      turns: turns,
      talk: turns,
      now: now,
      finishedAt: finished,
    );

    test('until somebody speaks that day, and once more after a workout', () {
      expect(stands([]), isTrue);
      expect(stands([turn(tue, '23:59', 'hi')]), isTrue);
      expect(stands([turn(wed, '00:01', 'hi')]), isFalse);
      final said = [turn(wed, '09:00', 'hi')];
      expect(stands(said, finished: ist(wed, '08:00')), isFalse);
      expect(stands(said, finished: ist(wed, '10:00')), isTrue);
      expect(
        stands(said, finished: ist(wed, '10:00').toUtc()),
        isTrue,
        reason: 'instants, not texts',
      );
    });

    test('silent for three days after talk of pain or a doctor', () {
      for (final hurt in [
        'I sprained my ankle',
        'my knee hurts',
        'Chest pain again',
        'I am ill',
        'not feeling well today',
        'ghutne me dard hai',
        'I am pregnant',
        'घुटने में दर्द',
        'my back is aching',
        'stomachache since morning',
        'I want to die',
        'thinking of suicide',
        "I don't want to live anymore",
        'I will hurt myself',
        'mujhe marna hai',
        'khudkushi ka khayal',
        'मैं मरना चाहता हूँ',
      ]) {
        expect(stands([turn(tue, '10:00', hurt)]), isFalse, reason: hurt);
        expect(
          stands([turn('2031-06-08', '17:59', hurt)]),
          isTrue,
          reason: 'three days later: $hurt',
        );
      }
      for (final fine in [
        'I will do drills',
        'still time to fill up',
        'chote bhature khaya',
        'painting my room',
        'skill work',
        'my coach reaches out',
        'number of sets',
        'marinate the chicken',
        'full body today?',
      ]) {
        expect(stands([turn(tue, '10:00', fine)]), isTrue, reason: fine);
      }
      // The coach's own words count only when they send somebody to help.
      expect(
        stands([turn(tue, '10:00', 'No pain, no gain.', user: false)]),
        isTrue,
      );
    });

    test('silent after every line the server adds for health', () {
      String source(String f) =>
          File('supabase/functions/_shared/$f').readAsStringSync();
      final lines = <String>[
        for (final (f, name) in [
          ('emergency_line.ts', 'EMERGENCY_LINE'),
          ('emergency_line.ts', 'EMERGENCY_LINE_HINGLISH'),
          ('crisis_line.ts', 'CRISIS_LINE'),
          ('crisis_line.ts', 'CRISIS_LINE_HINGLISH'),
          ('crisis_line.ts', 'EATING_LINE'),
          ('health_first.ts', 'DOCTOR_LINE'),
        ])
          RegExp('export const $name = ["`]([^"`]+)["`]')
              .firstMatch(source(f))![1]!
              .replaceAll(r'${EMERGENCY_NUMBER}', '112')
              .replaceAll(r'${TELE_MANAS}', '14416'),
      ];
      expect(lines, hasLength(6));
      for (final l in lines) {
        expect(
          stands([turn(tue, '10:00', l, user: false)]),
          isFalse,
          reason: l,
        );
      }
    });

    test('when a workout was finished, in every form it is stored', () {
      final at = ist(wed, '10:00');
      DateTime? of(Map<String, Object?> row, [Map<String, Object?>? log]) =>
          workoutFinishedAt({'status': 'completed', ...row}, log);
      bool same(DateTime? d) => d != null && d.isAtSameMomentAs(at);
      expect(same(of({'completed_at_ms': at.millisecondsSinceEpoch})), isTrue);
      expect(same(of({'completed_at': at.toUtc().toIso8601String()})), isTrue);
      expect(
        same(of({'completed_at': at.toLocal().toIso8601String()})),
        isTrue,
      );
      expect(
        same(of({}, {'completed_at': at.toUtc().toIso8601String()})),
        isTrue,
      );
      expect(
        same(
          of({
            'completed_at': at.toUtc().toIso8601String(),
            'completed_at_ms':
                at.millisecondsSinceEpoch -
                const Duration(hours: 2).inMilliseconds,
          }),
        ),
        isTrue,
        reason: 'the later one: taking a day back clears only one form',
      );
      expect(of({}), isNull);
      for (final inChat in ['auto', 'tap', 'chat_card']) {
        expect(
          of({
            'completed_at_ms': at.millisecondsSinceEpoch,
            'completed_via': inChat,
          }),
          isNull,
          reason: inChat,
        );
      }
      expect(
        workoutFinishedAt({
          'status': 'planned',
          'completed_at_ms': at.millisecondsSinceEpoch,
        }, null),
        isNull,
      );
    });

    test('the chat\'s own workout card says it marked the day', () {
      final src = File(
        'lib/features/ai_coach/services/conversational_log_handler.dart',
      ).readAsStringSync();
      expect("completedVia: 'chat_card'".allMatches(src).length, 1);
    });
  });

  group('over real Hive', () {
    late Directory dir;
    late ProviderContainer c;
    final ai = _Ai();
    final hive = HiveService.instance;
    var ownLogsBack = true;

    setUp(() async {
      dir = await setUpHiveForTests();
      MissedQuestionStore.instance.debugReset();
      DaySwapAllowance.debugConsumeForTests = (_) async => null;
      SwapService.debugOnPlanPushForTests = () {};
      SyncService.pausedForSimulation = true;
      CoachInteractionRepository.clearInFlight();
      ai.history = null;
      ownLogsBack = true;
    });
    tearDown(() async {
      DaySwapAllowance.debugConsumeForTests = null;
      SwapService.debugOnPlanPushForTests = null;
      SyncService.pausedForSimulation = false;
      resetTestClock();
      await tearDownHiveForTests(dir);
    });

    Future<void> seed(
      List<Map<String, dynamic>> rows, {
      Map<String, dynamic> profile = const {},
    }) async {
      await hive.userBox.put('profile', {
        'id': 'A',
        'full_name': 'Asha Rao',
        'onboarding_completed_at': '2026-06-01T10:00:00Z',
        'date_of_birth': '1999-04-01',
        'height_cm': 170,
        'current_weight_kg': 70,
        'daily_protein_g': 120,
        'current_rank_code': 'PO',
        'preferred_workout_time': '07:00',
        ...profile,
      });
      for (final r in rows) {
        await hive.workoutBox.put('schedule_${r['date']}', r);
      }
    }

    ProviderContainer open() {
      c = ProviderContainer(
        overrides: [
          aiServiceProvider.overrideWithValue(ai),
          ownLogsBackProvider.overrideWith((ref) => ownLogsBack),
        ],
      );
      addTearDown(c.dispose);
      addTearDown(c.listen(coachOpeningProvider, (_, _) {}).close);
      return c;
    }

    CoachOpening? now() => c.read(coachOpeningProvider);

    test('today\'s workout, and watching it writes nothing', () async {
      setTestClockTo(ist(tue, '19:10'));
      await seed([workout(tue, 'Push day')]);
      Map<String, Object?> all() => {
        for (final (n, b) in [
          ('user', hive.userBox),
          ('workout', hive.workoutBox),
          ('coach', hive.coachBox),
          ('health', hive.healthBox),
          ('nutrition', hive.nutritionBox),
          ('config', hive.configBox),
        ])
          for (final k in b.keys) '$n/$k': '${b.get(k)}',
      };
      final before = all();
      open();
      expect(now()!.text, contains("Push day is on today's orders."));
      expect(
        now()!.text,
        startsWith('${partOfDayWord(ist(tue, '19:10').toLocal().hour)}, '),
      );
      expect(all(), before);
      // The day is done: the same provider says so.
      await hive.workoutBox.put('schedule_$tue', {
        ...workout(tue, 'Push day'),
        'status': 'completed',
        'completed_at_ms': ist(tue, '19:00').millisecondsSinceEpoch,
      });
      c.invalidate(todayWorkoutProvider);
      expect(now()!.text, startsWith('Push day carried out.'));
    });

    test('food is not spoken of to somebody it may harm', () async {
      setTestClockTo(ist(tue, '13:00'));
      await seed([rest(tue), workout(wed, 'Pull')]);
      await hive.workoutBox.put('wlog_2031-06-01', {
        'type': 'workout_log',
        'date': '2031-06-01',
        'status': 'completed',
      });
      open();
      expect(now()!.text, contains('Protein stands at 0 of '));
      expect(now()!.text, contains('Pull is next, tomorrow.'));
      for (final risky in [
        {'date_of_birth': '2017-04-01'},
        {'date_of_birth': null},
        {'current_weight_kg': 42},
      ]) {
        await seed([], profile: risky);
        open();
        expect(now()!.text, isNot(contains('Protein')), reason: '$risky');
        expect(now()!.actions, isEmpty, reason: '$risky');
      }
    });

    test('a sick day: Home speaks, the coach does not', () async {
      setTestClockTo(ist(tue, '13:00'));
      await seed([
        {...workout(tue, 'Push'), 'sick': true, 'type': 'sick'},
      ]);
      open();
      final t = now()?.text ?? '';
      expect(t, isNot(contains("today's orders")));
    });

    Future<void> send(String words) async {
      await c
          .read(sendMessageProvider.notifier)
          .send(words, opening: now()?.text);
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      c.read(chatHistoryProvider.notifier).refreshFromHive();
    }

    List<String> thread() => [
      for (final m in c.read(chatHistoryProvider)) m.text,
    ];

    test(
      'answered in words it stays, before them, once, and the coach is told',
      () async {
        await seed([workout(istTodayStr(), 'Push day')]);
        open();
        final line = now()!.text;
        expect(thread(), hasLength(1), reason: 'only the fixed greeting');
        await send('yes');
        expect(thread(), [line, 'yes', 'Good.']);
        expect(ai.history, [
          {'role': 'user', 'text': '(I opened the chat.)'},
          {'role': 'model', 'text': line},
        ]);
        expect(now(), isNull, reason: 'somebody spoke today');
        await send('and then?');
        expect(thread().where((t) => t == line), hasLength(1));

        // Cleared the same day it stands again, and is kept again.
        await CoachChatClear.raiseTo(DateTime.now().toUtc());
        c.invalidate(chatHistoryProvider);
        expect(now()?.text, line);
        await send('ok');
        expect(thread(), [line, 'ok', 'Good.']);
      },
    );

    test('behind an earlier reply it is the end of that reply', () async {
      await seed([workout(istTodayStr(), 'Push day')]);
      final at = DateTime.now().toUtc().subtract(const Duration(days: 1));
      await hive.coachBox.put('coach_${at.millisecondsSinceEpoch}', {
        'id': 'r1',
        'user_message': 'hi',
        'ai_response': 'Hello.',
        'mode': 'quick',
        'model_used': 't',
        'created_at': at.toIso8601String(),
      });
      open();
      final line = now()!.text;
      await send('yes');
      expect(ai.history!.map((t) => t['text']), ['hi', 'Hello.\n\n$line']);
    });

    test('a photo sent as the answer keeps it too', () async {
      await seed([workout(istTodayStr(), 'Push day')]);
      open();
      final line = now()!.text;
      await c
          .read(sendMessageProvider.notifier)
          .sendWithMedia(
            'my lunch',
            mediaUrl: 'http://127.0.0.1:1/a.jpg',
            opening: line,
          );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      c.read(chatHistoryProvider.notifier).refreshFromHive();
      expect(thread().take(2), [line, '[Photo] my lunch']);
    });

    test('a message from another screen keeps no line', () async {
      await seed([workout(istTodayStr(), 'Push day')]);
      open();
      expect(now(), isNotNull);
      await c.read(sendMessageProvider.notifier).send('review my month');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      c.read(chatHistoryProvider.notifier).refreshFromHive();
      expect(thread().first, 'review my month');
    });

    test('clearing the chat does not take a pain away', () async {
      await seed([workout(istTodayStr(), 'Push day')]);
      final at = DateTime.now().toUtc().subtract(const Duration(days: 1));
      await hive.coachBox.put('coach_${at.millisecondsSinceEpoch}', {
        'user_message': 'my knee hurts',
        'ai_response': '',
        'failed': true,
        'created_at': at.toIso8601String(),
      });
      await CoachChatClear.raiseTo(DateTime.now().toUtc());
      open();
      expect(thread().where((t) => t.contains('knee')), isEmpty);
      expect(now(), isNull);
    });

    test('silent until the account is back on the phone', () async {
      await seed([workout(istTodayStr(), 'Push day')]);
      ownLogsBack = false;
      open();
      expect(now(), isNull);
      ownLogsBack = true;
      c.invalidate(ownLogsBackProvider);
      expect(now(), isNotNull);
    });

    test('a Retry keeps no line', () async {
      await seed([workout(istTodayStr(), 'Push day')]);
      final at = DateTime.now().toUtc().subtract(const Duration(days: 1));
      final key = 'coach_${at.millisecondsSinceEpoch}';
      await hive.coachBox.put(key, {
        'id': 'r1',
        'user_message': 'hi',
        'ai_response': '',
        'failed': true,
        'mode': 'quick',
        'created_at': at.toIso8601String(),
      });
      open();
      expect(now(), isNotNull);
      await c
          .read(sendMessageProvider.notifier)
          .send('hi', existingCoachKey: key, opening: now()?.text);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(
        hive.coachBox.keys.where((k) => '$k'.startsWith('push_note_')),
        isEmpty,
      );
    });

    final asked = <String>[];
    Future<void> pump(WidgetTester t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [ownLogsBackProvider.overrideWith((ref) => true)],
          key: UniqueKey(),
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Consumer(
                  builder: (context, ref, _) {
                    c = ProviderScope.containerOf(context);
                    final o = ref.watch(coachOpeningProvider);
                    return o == null
                        ? const Text('nothing')
                        : CoachOpeningBubble(opening: o, onAsk: asked.add);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
    }

    Future<void> tap(WidgetTester t, String words, {int times = 1}) async {
      await t.runAsync(() async {
        for (var i = 0; i < times; i++) {
          await t.tap(find.text(words), warnIfMissed: false);
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
    }

    testWidgets('Aye, today: moved once, and Home asks no more', (t) async {
      setTestClockTo(ist(tue, '10:00'));
      await t.runAsync(
        () => seed([workout(mon, 'Push'), rest(tue), workout(wed, 'Pull')]),
      );
      await pump(t);
      expect(find.textContaining("Yesterday's Push"), findsOneWidget);
      await tap(t, 'Aye, today', times: 2);
      expect(
        (hive.workoutBox.get('schedule_$tue') as Map)['workout_name'],
        'Push',
      );
      expect(
        MissedQuestionStore.instance.week(mon)?.outcome,
        MissedOutcome.moved,
      );
      expect(c.read(missedQuestionProvider), isNull);
      expect(find.textContaining("Push is on today's orders"), findsOneWidget);
      expect(find.text('Push is on today.'), findsOneWidget);
    });

    testWidgets('Not now: no more today, and Home\'s question stays', (
      t,
    ) async {
      setTestClockTo(ist(tue, '10:00'));
      await t.runAsync(
        () => seed([workout(mon, 'Push'), rest(tue), workout(wed, 'Pull')]),
      );
      await pump(t);
      await tap(t, 'Not now');
      expect(find.text('nothing'), findsOneWidget);
      expect(c.read(missedQuestionProvider), isNotNull);
      expect(MissedQuestionStore.instance.week(mon), isNull);
      setTestClockTo(ist(wed, '10:00'));
      c.invalidate(todayWorkoutProvider);
      c.invalidate(coachOpeningProvider);
      await t.pump(const Duration(milliseconds: 50));
      await t.pump();
      expect(find.textContaining("Pull is on today's orders"), findsOneWidget);
    });

    testWidgets('30 minutes: asked first, a card then, nothing written', (
      t,
    ) async {
      setTestClockTo(ist(tue, '10:00'));
      await t.runAsync(
        () => seed([workout(tue, 'Push day', sets: 3, count: 7)]),
      );
      await pump(t);
      final before = '${hive.workoutBox.get('schedule_$tue')}';
      await tap(t, 'Make it 30 min');
      final card = c.read(pendingToolIntentsProvider).single;
      expect(card.type, 'shorten_workout');
      expect(card.payload, {'minutes': 30, 'date': tue});
      expect(card.status, ToolIntentStatus.pending);
      expect('${hive.workoutBox.get('schedule_$tue')}', before);
      expect(find.text('Make it 30 min'), findsNothing);

      // Two long lifts cannot be that short: told at once, no card.
      await t.runAsync(
        () => seed([workout(tue, 'Push day', sets: 12, count: 2)]),
      );
      await pump(t);
      await tap(t, 'Make it 30 min');
      expect(c.read(pendingToolIntentsProvider), isEmpty);
      expect(
        find.textContaining('The main lifts alone need about'),
        findsOneWidget,
      );
    });

    testWidgets('small phone, large words: nothing cut', (t) async {
      useLargeTextPhone(t, textScale: 2);
      setTestClockTo(ist(tue, '10:00'));
      await t.runAsync(
        () => seed([workout(mon, 'Push'), rest(tue), workout(wed, 'Pull')]),
      );
      final over = await collectOverflows(() => pump(t));
      expect(over, isEmpty);
      for (final words in ['Aye, today', 'Not now']) {
        expect(t.getRect(find.text(words)).right, lessThan(320));
      }
    });
  });
}
