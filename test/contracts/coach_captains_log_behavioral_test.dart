// AS6a (OI-299): the coach reads four entries of the Captain's Log, in the words
// of its screen. Plan docs/plans/athlete-state-as6a-coach-reads-log.md.
// AS6b-1: and the suggestion Home shows, in the words of its card. Plan
// docs/plans/athlete-state-as6b1-open-suggestion.md.
//
// Writer: coachBlockOf and openSuggestionOf (profile/services/coach_block.dart)
//   through coachLogForTurn, coachSuggestionForTurn and AiSnapshotBuilder, in
//   SendMessageNotifier.send and its re-send.
// Reader: ai-proxy puts the whole snapshot into the prompt and
//   captainsLogAddendumFor and openSuggestionAddendumFor
//   (_shared/captains_log_prompt.ts) say how to use them.
// The Deno half (captains_log_prompt_test.ts) reads the same fixture.
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/ai_service.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart' show WeightMovement;
import 'package:icanbefitter/features/ai_coach/providers/coach_shown_suggestion_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/ai_coach_repository.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/ai_coach/services/coach_log_for_turn.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_reply_suggestion.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/coach_athlete_state_flag.dart';
import 'package:icanbefitter/features/profile/services/coach_block.dart';
import 'package:icanbefitter/features/profile/services/daily_burn.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

import '../helpers/captains_log_fixture.dart';
import '../helpers/hive_test_setup.dart';

const _fixture = 'supabase/functions/_shared/testdata/coach_captains_log.json';
const _prompt = 'supabase/functions/_shared/captains_log_prompt.ts';

Map<String, dynamic> _wanted([String key = 'captains_log']) =>
    (jsonDecode(File(_fixture).readAsStringSync()) as Map)[key]
        as Map<String, dynamic>;

/// The suggestion of the fixture, from the card's own copy.
final _calories = Proposal(
  code: ProposalCode.n2,
  key: 'n2:2026-12-21:-10',
  reason: ProposalCopy.calorieReason(
      weeks: 8, higher: true, burn: 2300, assumed: 2600),
  fullChange: ProposalCopy.calorieChange(2300, 2100, least: false),
  gentleChange: ProposalCopy.calorieChange(2300, 2200, least: false),
  note: ProposalCopy.calorieNote(lower: true, free: false),
  payload: const {'pct': -10},
);

/// An ask: its new value stands on the button alone.
final _time = Proposal(
  code: ProposalCode.r1,
  key: 'r1:19:00',
  reason: ProposalCopy.r1Reason('7:00 PM'),
  fullChange: ProposalCopy.r1Change(null),
  askLabel: ProposalCopy.r1Ask('7:00 PM'),
);

CaptainsLogEntry _known(CaptainsLogKind kind, CaptainsLogReading reading) =>
    CaptainsLogEntry(
        kind: kind,
        state: CaptainsLogState.known,
        confidence: FactConfidence.medium,
        reading: reading);

BestSet _set(double kg, int reps) =>
    (weight: kg, reps: reps, e1rm: kg, heaviest: kg, fromSets: true);

({String name, LiftProgress progress}) _lift(
        String name, LiftMovement movement, BestSet early, BestSet late) =>
    (
      name: name,
      progress: (
        confidence: FactConfidence.medium,
        early: early,
        late: late,
        movement: movement,
        change: 0,
        loggedDays: 4,
        lastDay: '2026-12-20',
      ),
    );

/// All nine entries known, in the order of the screen.
final _full = CaptainsLog([
  _known(CaptainsLogKind.trainingDays,
      const TrainingDaysReading(weekdays: [1, 3, 5], hour: 19)),
  _known(
      CaptainsLogKind.liftProgress,
      LiftProgressReading(lifts: [
        _lift('Bench Press', LiftMovement.up, _set(60, 10), _set(62.5, 10)),
        _lift('Barbell Row', LiftMovement.steady, _set(50, 8), _set(50, 8)),
      ])),
  _known(
      CaptainsLogKind.weightDirection,
      const WeightDirectionReading(
          movement: WeightMovement.down,
          perWeek: 0.4,
          metric: true,
          windowDays: 28)),
  _known(
      CaptainsLogKind.dailyBurn,
      const DailyBurnReading(
          state: DailyBurnState.known,
          missing: null,
          fromKcal: 2100,
          toKcal: 2700,
          foodDays: 41,
          weighInDays: 38,
          windowDays: 56,
          asOfKey: '2026-12-21',
          lowDaysWiden: false)),
  _known(CaptainsLogKind.loggingDays,
      const LoggingDaysReading(goodDays: 22, windowDays: 28)),
  _known(CaptainsLogKind.proteinMeal, const ProteinMealReading(sentence: 'x')),
  _known(
      CaptainsLogKind.favouriteFoods,
      const FavouriteFoodsReading(windowDays: 28, meals: [
        (slot: 'breakfast', foods: ['Poha', 'Boiled eggs']),
        (slot: 'dinner', foods: ['Roti', 'Dal']),
      ])),
  _known(CaptainsLogKind.usualSleep,
      const UsualSleepReading(minutes: 410, nights: 19)),
  _known(CaptainsLogKind.usualSteps,
      const UsualStepsReading(steps: 7400, days: 12)),
]);

class _Call {
  _Call(this.context, this.bare);
  final String context;

  /// What the turn sends without the log, built in the same instant.
  final String bare;
  final done = Completer<AiChatResponse>();
}

class _Ai implements AiService {
  final calls = <_Call>[];

  @override
  Future<AiChatResponse> chat(String message, Map<String, dynamic> context,
      {List<Map<String, dynamic>>? history,
      String? clientKey,
      bool clientRetry = false,
      CoachCallBudget? budget}) {
    final repo = AiCoachRepository.instance;
    final c = _Call(jsonEncode(context),
        jsonEncode(repo.enrichContextForQuery(message, repo.buildAiContext())));
    calls.add(c);
    return c.done.future;
  }

  @override
  Future<AiChatResponse> chatWithMedia(String message, String mediaUrl,
      String mediaType, Map<String, dynamic> context,
      {String? clientKey, CoachCallBudget? budget}) {
    final c = _Call(jsonEncode(context), '');
    calls.add(c);
    return c.done.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ProSub implements SubscriptionService {
  @override
  bool isPro() => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('the block', () {
    test('four of nine entries, in the words of the screen (the shared fixture)',
        () {
      expect(coachBlockOf(_full), _wanted());
      expect(coachBlockOf(_full).keys, _wanted().keys, reason: 'the order');
    });

    test('an entry that says nothing yet, found no pattern or failed is not in '
        'it, nor one that is not in the log', () {
      for (final state in CaptainsLogState.values) {
        final log = CaptainsLog([
          for (final e in _full.entries)
            if (e.kind == CaptainsLogKind.favouriteFoods)
              CaptainsLogEntry(kind: e.kind, state: state, reading: e.reading)
            else if (e.kind != CaptainsLogKind.dailyBurn)
              e,
        ]);
        expect(coachBlockOf(log).keys, [
          'TRAINING DAYS',
          'LIFT PROGRESS',
          if (state == CaptainsLogState.known) 'USUAL FOODS',
        ]);
      }
      expect(coachBlockOf(const CaptainsLog([])), isEmpty);
    });

    test('the server text names the entries by the titles of the screen', () {
      final text = File(_prompt).readAsStringSync();
      for (final title in [
        CaptainsLogCopy.trainingTitle,
        CaptainsLogCopy.liftsTitle,
        CaptainsLogCopy.burnTitle,
      ]) {
        expect(text, contains('- $title '), reason: title);
        expect(_wanted().keys, contains(title));
      }
      expect(text, contains('snapshot.$kCaptainsLogSnapshotKey is'));
      // Presence only; the text itself is tested on the server's side.
      expect(File('supabase/functions/ai-proxy/index.ts').readAsStringSync(),
          contains('systemPrompt += captainsLogAddendumFor(shownSnapshot);'));
    });
  });

  group('the open suggestion', () {
    test('in the words of its card (the shared fixture); no key, no payload', () {
      expect(openSuggestionOf(_calories), _wanted('open_suggestion'));
      expect(openSuggestionOf(_time), {
        'about': 'Usual training time',
        'why': 'You usually start training around 7:00 PM.',
        'change': 'Your profile has no set time for it. Your coach reads it, '
            'and so does the workout reminder.',
        'button': 'SET IT TO 7:00 PM',
      });
    });

    test('the way back for someone light for their height is not told', () {
      Proposal back(String reason) => Proposal(
          code: ProposalCode.n5,
          key: 'n5:2026-12-21:0',
          reason: reason,
          fullChange: ProposalCopy.calorieChange(1700, 1900, least: false));
      expect(openSuggestionOf(back(ProposalCopy.calorieNotForThem)), isNull);
      expect(openSuggestionOf(back(_calories.reason)), isNotNull);
    });

    test('the sentence that points to the card: the server\'s, word for word; '
        'the whole of it, spacing and case aside', () {
      final prompt = File(_prompt).readAsStringSync();
      expect('Then say: "$kSuggestionPointer"'.allMatches(prompt), hasLength(1));
      for (final yes in [
        kSuggestionPointer,
        'So: 2,100 kcal. THE CARD IS ON YOUR HOME SCREEN. YOUR CALL. Anything else?',
        'The card is on your\n Home screen.  Your call.',
      ]) {
        expect(pointsToCard(yes), isTrue, reason: yes);
      }
      for (final no in [
        '',
        'The card is on your Home screen.',
        'Your call.',
        // The answer when a health reason was named.
        'The app does not know this. Ask your doctor; you can tap NOT NOW on '
            'the card on your Home screen.',
      ]) {
        expect(pointsToCard(no), isFalse, reason: no);
      }
    });

    test('the server text: the card\'s button, the key, tools that exist', () {
      final text = File(_prompt).readAsStringSync();
      final from = text.indexOf('OPEN SUGGESTION:');
      final rule = text.substring(from, text.indexOf('`;', from));
      expect(rule, contains('can tap ${ProposalCopy.notNow} '));
      expect(rule, contains('snapshot.$kOpenSuggestionSnapshotKey is'));
      final registry =
          File('supabase/functions/_shared/tools/registry.ts').readAsStringSync();
      final tools = RegExp(r'not (\w+), (\w+), (\w+) or any other')
          .firstMatch(rule)!
          .groups([1, 2, 3]);
      expect(tools.toSet(), hasLength(3));
      for (final tool in tools) {
        expect(registry, contains(tool), reason: tool);
      }
      // Presence only; the text itself is tested on the server's side.
      expect(File('supabase/functions/ai-proxy/index.ts').readAsStringSync(),
          contains('systemPrompt += openSuggestionAddendumFor(shownSnapshot);'));
    });
  });

  group('the room', () {
    // The longest whole a turn may send (AiService: 9,500).
    Map<String, dynamic> contextOf(int length) {
      final bare = jsonEncode({'pad': ''}).length;
      return {'pad': 'x' * (length - bare)};
    }

    final block = {
      'A': ['one'],
      'B': ['a much longer sentence than the others, which does not fit'],
      'C': ['two'],
    };
    Map<String, dynamic>? added(int length) {
      final context = contextOf(length);
      final out = AiSnapshotBuilder.withCaptainsLog(context, block);
      expect(out['pad'], context['pad'], reason: 'no other key loses anything');
      expect(context.keys, ['pad'], reason: 'the argument is left as it was');
      if (length <= 9500) expect(AiService.snapshotFits(out), isTrue);
      return out['captains_log'] as Map<String, dynamic>?;
    }

    test('all of it, a part of it, none of it', () {
      final one = ',"captains_log":{"A":["one"]}'.length;
      final two = ',"captains_log":{"A":["one"],"C":["two"]}'.length;
      expect(added(5000), block);
      expect(added(9500 - two), {'A': ['one'], 'C': ['two']},
          reason: 'the long one is left out, the next one still fits');
      expect(added(9500 - two + 1), {'A': ['one']});
      expect(added(9500 - one), {'A': ['one']});
      expect(added(9500 - one + 1), isNull);
      expect(added(9500), isNull);
      expect(added(9900), isNull);
    });

    test('measured as the server measures: a separator character counts six',
        () {
      final sep = String.fromCharCode(0x2028);
      final odd = {
        'A': ['one$sep'],
      };
      final size = ',"captains_log":{"A":["one"]}'.length + 6;
      Map<String, dynamic> at(int length) =>
          AiSnapshotBuilder.withCaptainsLog(contextOf(length), odd);
      expect(at(9500 - size).containsKey('captains_log'), isTrue);
      expect(at(9500 - size + 1).containsKey('captains_log'), isFalse);
    });

    test('the suggestion: whole or not at all, then the log in what is left',
        () {
      final suggestion = {'about': 'a', 'why': 'b', 'change': 'c'};
      final size =
          ',"open_suggestion":{"about":"a","why":"b","change":"c"}'.length;
      Map<String, dynamic> both(int length) => AiSnapshotBuilder.withCaptainsLog(
          AiSnapshotBuilder.withOpenSuggestion(contextOf(length), suggestion),
          block)
        ..remove('pad');
      final one = ',"captains_log":{"A":["one"]}'.length;
      expect(both(5000), {'open_suggestion': suggestion, 'captains_log': block});
      expect(both(9500 - size - one), {
        'open_suggestion': suggestion,
        'captains_log': {'A': ['one']},
      });
      expect(both(9500 - size), {'open_suggestion': suggestion});
      expect(both(9500 - size + 1), {
        'captains_log': {'A': ['one'], 'C': ['two']},
      }, reason: 'too long for the suggestion, not for the log');
    });

    test('nothing to add: the same map', () {
      final context = contextOf(100);
      expect(AiSnapshotBuilder.withCaptainsLog(context, null), same(context));
      expect(AiSnapshotBuilder.withCaptainsLog(context, {}), same(context));
      expect(AiSnapshotBuilder.withOpenSuggestion(context, null), same(context));
    });
  });

  group('a turn', () {
    late Directory tmp;
    late _Ai ai;
    late CaptainsLog? Function() log;
    late List<Proposal> Function() open;
    final reports = <String>[];

    setUp(() async {
      tmp = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      debugResetCoachLogReport();
      log = () => _full;
      open = () => const [];
      reports.clear();
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (e, st, {required reason, extra}) => reports.add(reason);
      await CoachAthleteStateFlag.debugSet(true);
    });

    tearDown(() async {
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
      SendMessageNotifier.refreshSessionOverride = null;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tmp);
    });

    ProviderContainer container({String token = kTestUserId, bool real = false}) {
      ai = _Ai();
      final c = ProviderContainer(overrides: [
        authStateProvider.overrideWith((ref) => const Stream.empty()),
        authUserIdTokenProvider.overrideWithValue(token),
        aiServiceProvider.overrideWithValue(ai),
        subscriptionServiceProvider.overrideWithValue(_ProSub()),
        if (!real) captainsLogProvider.overrideWith((ref) => log()),
        // What Home and the Captain's Log draw their cards from.
        proposalsProvider.overrideWith((ref) => open()),
      ]);
      addTearDown(c.dispose);
      for (final sub in [
        c.listen(chatHistoryProvider, (_, _) {}),
        c.listen(messageLimitProvider, (_, _) {}),
        c.listen(sendMessageProvider, (_, _) {}),
      ]) {
        addTearDown(sub.close);
      }
      return c;
    }

    Future<void> untilCalls(int n) async {
      for (var i = 0; i < 400 && ai.calls.length < n; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(ai.calls.length, n, reason: 'the model call was reached');
    }

    /// Sends one message, answers call [answered], and gives every call back.
    Future<List<_Call>> turn(ProviderContainer c,
        {String message = 'what should I do today',
        bool authErrorFirst = false,
        String reply = 'ok',
        String? bubble,
        String? retryOf}) async {
      final before = c.read(messageLimitProvider);
      final f = c
          .read(sendMessageProvider.notifier)
          .send(message, existingCoachKey: retryOf);
      await untilCalls(1);
      if (authErrorFirst) {
        ai.calls[0].done.completeError(Exception('401 unauthorized'));
        await untilCalls(2);
      }
      ai.calls.last.done.complete(
          AiChatResponse(reply: reply, modelUsed: 'test', tokensUsed: 0));
      await f;
      // The turn ends with an unawaited limit increment.
      for (var i = 0; i < 200 && c.read(messageLimitProvider) == before; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(c.read(chatHistoryProvider).last.text, bubble ?? reply);
      return ai.calls;
    }

    Object? sentLog(_Call call) =>
        (jsonDecode(call.context) as Map)['captains_log'];

    test('the four entries, and nothing else changed',
        () async {
      final call = (await turn(container())).single;
      expect(sentLog(call), _wanted());
      final rest = (jsonDecode(call.context) as Map)..remove('captains_log');
      expect(rest, jsonDecode(call.bare));
    });

    test('an open suggestion: the first one, before the log, and nothing else '
        'changed', () async {
      open = () => [_calories, _time];
      final call = (await turn(container())).single;
      final sent = jsonDecode(call.context) as Map<String, dynamic>;
      expect(sent['open_suggestion'], _wanted('open_suggestion'));
      expect(sent['captains_log'], _wanted());
      expect(sent.keys.toList().indexOf('open_suggestion'),
          sent.length - 2, reason: 'before the log');
      expect(sent..remove('captains_log')..remove('open_suggestion'),
          jsonDecode(call.bare));
      open = () => [_time, _calories];
      expect(
          (jsonDecode((await turn(container())).single.context)
              as Map)['open_suggestion'],
          openSuggestionOf(_time));
    });

    test('no suggestion, the coach\'s switch off, the logs not back, another '
        'user: no such key', () async {
      var built = 0;
      open = () {
        built++;
        return [_calories];
      };
      Future<void> none(String why,
          {bool log = true, String token = kTestUserId}) async {
        final call = (await turn(container(token: token))).single;
        final sent = jsonDecode(call.context) as Map;
        expect(sent.containsKey('open_suggestion'), isFalse, reason: why);
        expect(sent.containsKey('captains_log'), log, reason: why);
      }

      open = () => [_calories, _time];
      await CoachAthleteStateFlag.debugSet(false);
      await none('the coach reads nothing', log: false);
      await CoachAthleteStateFlag.debugSet(true);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      await none('the restore has not settled', log: false);
      SyncService.instance
          .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
      await none('food or weigh-ins did not come back (OI-744)', log: false);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await none('another user\'s boxes are open',
          log: false, token: '7a1b2c3d-1111-2222-3333-444444444444');
      expect(built, 0, reason: 'the suggestions are not even worked out');
      open = () => const [];
      await none('none is open');
      expect(reports, isEmpty);
    });

    test('suggestions that throw cost the suggestion, not the log; one report',
        () async {
      open = () => [_calories, _time];
      open = () => throw StateError('test');
      for (var i = 0; i < 2; i++) {
        final call = (await turn(container())).single;
        expect(sentLog(call), _wanted());
        expect(call.context.contains('open_suggestion'), isFalse);
      }
      expect(reports, ['coach_open_suggestion']);
      // The log has its own report.
      log = () => throw StateError('test');
      await turn(container());
      expect(reports, ['coach_open_suggestion', 'coach_captains_log']);
    });

    test('from stored logs, through the real log', () async {
      final rows = eightWeeks();
      final hive = HiveService.instance;
      await hive.nutritionBox.putAll(rows.food);
      await hive.workoutBox.putAll(rows.workouts);
      await hive.userBox.put('target_history', kTargets);
      final call = (await turn(container(real: true))).single;
      expect(sentLog(call), {
        'TRAINING DAYS': [
          CaptainsLogCopy.trainingDays(eightWeeksWeekdays()),
          'You usually log the finish around 7 pm.',
        ],
        'USUAL FOODS': [
          'Lunch: Rajma, Rice',
          'Dinner: Roti',
          'Each logged on three or more of the 28 days before today.',
        ],
      });
      expect(reports, isEmpty);
    });

    test('either switch off, another user, the logs not back, no log: the '
        'request is the one without it', () async {
      Future<void> bare(String why, {String token = kTestUserId}) async {
        final call = (await turn(container(token: token))).single;
        expect(call.context, call.bare, reason: why);
        expect(call.context.contains('captains_log'), isFalse, reason: why);
      }

      var built = 0;
      log = () {
        built++;
        return _full;
      };
      await CoachAthleteStateFlag.debugSet(false);
      await bare('its own switch');
      await CoachAthleteStateFlag.debugSet(true);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      await bare('the restore has not settled');
      SyncService.instance
          .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false);
      await bare('food or weigh-ins did not come back (OI-744)');
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await bare('another user\'s boxes are open',
          token: '7a1b2c3d-1111-2222-3333-444444444444');
      expect(built, 0, reason: 'the log is not even computed');
      log = () => null;
      await bare('no log');
      log = () => const CaptainsLog([]);
      await bare('an empty log');
      expect(reports, isEmpty);
      // The positive case, so that none of the above is quiet for another reason.
      log = () => _full;
      expect(sentLog((await turn(container())).single), _wanted());
    });

    test('a log that throws costs the log, not the message; one report', () async {
      log = () => throw StateError('test');
      for (var i = 0; i < 2; i++) {
        final call = (await turn(container())).single;
        expect(call.context, call.bare);
      }
      expect(reports, ['coach_captains_log']);
    });

    test('the re-send after a refreshed session carries it too', () async {
      SendMessageNotifier.refreshSessionOverride = () async {};
      open = () => [_calories, _time];
      final calls = await turn(container(), authErrorFirst: true);
      expect(calls, hasLength(2));
      for (final call in calls) {
        expect(sentLog(call), _wanted());
        expect((jsonDecode(call.context) as Map)['open_suggestion'],
            _wanted('open_suggestion'));
      }
    });

    test('the re-send reads again: what may no longer be told is not sent',
        () async {
      open = () => [_calories, _time];
      // Another account settles while the session is refreshed.
      SendMessageNotifier.refreshSessionOverride = () async =>
          SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      final calls = await turn(container(), authErrorFirst: true);
      expect(calls, hasLength(2));
      expect(sentLog(calls.first), _wanted());
      expect(calls.last.context, calls.last.bare);
    });

    group('the card under the reply (AS6b-1b)', () {
      const pointing = 'The app suggests 2,100 kcal a day.\n\n'
          'The card is on your\nHome screen. Your call.';
      setUp(() => open = () => [_calories, _time]);

      test('the suggestion of the request, under the reply that points to it',
          () async {
        final c = container();
        await turn(c, reply: pointing);
        final bubble = c.read(chatHistoryProvider).last;
        expect(bubble.replyKey, isNotNull);
        expect(c.read(coachShownSuggestionProvider), (
          replyKey: bubble.replyKey!,
          code: ProposalCode.n2,
          key: 'n2:2026-12-21:-10',
        ));
      });

      test('after an answer of today Home shows none, so the coach is told of '
          'none', () async {
        ProposalDecisionStore.resetForTests();
        final c = container();
        expect(c.read(homeProposalProvider)?.code, ProposalCode.n2);
        expect(
            c.read(proposalDecisionsProvider.notifier).decide(
                ProposalCode.t1, 't1:135', ProposalDecisionKind.notNow),
            isTrue);
        expect(c.read(proposalsProvider), hasLength(2), reason: 'the log lists');
        expect(c.read(homeProposalProvider), isNull);
        final calls = await turn(c, reply: pointing);
        expect(calls.single.context.contains('open_suggestion'), isFalse);
        expect(c.read(coachShownSuggestionProvider), isNull);
        await HiveService.instance.userBox.flush();
      });

      test('it is there when the bubble is first drawn', () async {
        final c = container();
        final seen = <(String, bool)>[];
        c.listen(chatHistoryProvider, (_, h) {
          final last = h.last;
          if (!last.isUser && !last.isLoading) {
            seen.add((last.text, c.read(coachShownSuggestionProvider) != null));
          }
        });
        await turn(c, reply: pointing);
        expect(seen, isNotEmpty);
        expect(seen.first, (pointing, true));
      });

      test('nothing without the sentence, without a suggestion, or when it did '
          'not go with the request', () async {
        final c = container();
        await turn(c, reply: 'The app suggests 2,100 kcal a day.');
        expect(c.read(coachShownSuggestionProvider), isNull);
        open = () => const [];
        final none = container();
        await turn(none, reply: pointing);
        expect(none.read(coachShownSuggestionProvider), isNull);
        // Too long for the room that is left: not sent, so nothing to show.
        open = () => [
              Proposal(
                  code: ProposalCode.n2,
                  key: 'n2:x',
                  reason: 'x' * 9500,
                  fullChange: 'y'),
            ];
        final d = container();
        final call = (await turn(d, reply: pointing)).single;
        expect(call.context.contains('open_suggestion'), isFalse);
        expect(d.read(coachShownSuggestionProvider), isNull);
      });

      test('the next message clears it, before its reply is there; a Retry too',
          () async {
        final c = container();
        await turn(c, reply: pointing);
        final key = c.read(chatHistoryProvider).last.replyKey!;
        final states = <Object?>[];
        c.listen(coachShownSuggestionProvider, (_, s) => states.add(s));
        ai.calls.clear();
        await turn(c, message: 'and my protein?');
        expect(states, [null]);
        ai.calls.clear();
        await turn(c, reply: pointing, message: 'again');
        expect(states, hasLength(2));
        ai.calls.clear();
        // A Retry may be answered with the finished reply of the first request.
        await turn(c,
            message: 'what should I do today', retryOf: key, reply: pointing);
        expect(states, hasLength(3));
        expect(states.last, isNull);
        ai.calls.clear();
        SendMessageNotifier.refreshSessionOverride = () async {};
        await turn(c,
            message: 'what should I do today',
            retryOf: key,
            reply: pointing,
            authErrorFirst: true);
        expect(c.read(coachShownSuggestionProvider), isNull);
      });

      test('the same words twice within a minute: two bubbles, one key, and the '
          'card stands under the newest only', () async {
        final c = container();
        await turn(c, reply: pointing);
        ai.calls.clear();
        await turn(c, reply: pointing);
        final h = c.read(chatHistoryProvider);
        final keys = [for (final m in h) if (m.replyKey != null) m.replyKey];
        expect(keys, hasLength(2));
        expect(keys.toSet(), hasLength(1));
        expect([
          for (var i = 0; i < h.length; i++)
            if (suggestionKeyAt(h, i) != null) i,
        ], [
          h.length - 1,
        ]);
      });

      test('the text of the bubble counts, not the reply it is cut from',
          () async {
        final c = container();
        const raw = '{"text": "Fine.", "note": "$kSuggestionPointer"}';
        expect(pointsToCard(raw), isTrue);
        await turn(c, reply: raw, bubble: 'Fine.');
        expect(c.read(coachShownSuggestionProvider), isNull);
      });

      test('the re-send after a refreshed session shows its own', () async {
        final c = container();
        SendMessageNotifier.refreshSessionOverride = () async {
          open = () => [_time];
          // The app's provider follows its inputs; this one is told.
          c.invalidate(proposalsProvider);
        };
        await turn(c, authErrorFirst: true, reply: pointing);
        expect(c.read(coachShownSuggestionProvider)?.code, ProposalCode.r1);
      });
    });

    test('a photo turn and the daily push never carry either', () async {
      open = () => [_calories, _time];
      final c = container();
      final before = c.read(messageLimitProvider);
      c.read(coachShownSuggestionProvider.notifier).show('older', _calories);
      final f = c.read(sendMessageProvider.notifier).sendWithMedia('my squat',
          mediaUrl:
              'https://x.supabase.co/storage/v1/object/chat-media/u/a.jpg');
      await untilCalls(1);
      expect(ai.calls.single.context.contains('captains_log'), isFalse);
      expect(ai.calls.single.context.contains('open_suggestion'), isFalse);
      // AS6b-1b: a photo reply shows no card, whatever it says, and clears one.
      expect(c.read(coachShownSuggestionProvider), isNull);
      ai.calls.single.done.complete(AiChatResponse(
          reply: kSuggestionPointer, modelUsed: 'test', tokensUsed: 0));
      await f;
      for (var i = 0; i < 200 && c.read(messageLimitProvider) == before; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(c.read(coachShownSuggestionProvider), isNull);
      expect(coachBlockOf(_full), isNotEmpty);
      final push = jsonEncode(SyncService.instance.compileDailySnapshot());
      expect(push.contains('captains_log'), isFalse);
      expect(push.contains('open_suggestion'), isFalse);
    });
  });
}
