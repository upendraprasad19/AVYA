// What happens on the phone when the free weeks of AI are over (docs/plans/2026-12-30-free-ai-screens.md): the server's
// answers, the doors, and Home's card. Also a7c4e1: a refusal is not a reply of the coach.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/services/ai_service.dart';
import 'package:icanbefitter/core/services/coach_call_budget.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/user_config_migrator.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_suggested_actions.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/home/providers/free_ai_ending_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/services/custom_food_estimator.dart';
import 'package:icanbefitter/features/nutrition/services/food_text_usage_gate.dart';
import 'package:icanbefitter/features/nutrition/widgets/cart_auditor_section.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_food_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/scan_meal_section.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/train/providers/week_offer_provider.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException;

import '../helpers/hive_test_setup.dart';

const _other = '6f0a13b2-aaaa-bbbb-cccc-dddddddddddd';

/// Monday 25 January 2027, 00:00 in India.
final _endsAt = DateTime.utc(2027, 1, 24, 18, 30);

FunctionException _ended([Object details = const {'code': 'FREE_AI_ENDED'}, int status = 403]) =>
    FunctionException(status: status, details: details);

const _reply = AiChatResponse(
  reply: 'The AI coach is part of PRO now.',
  modelUsed: 'gated',
  tokensUsed: 0,
  hadHardFailure: true,
  refunded: true,
  freeAiEnded: true,
);

class _Ai implements AiService {
  @override
  Future<AiChatResponse> chat(String message, Map<String, dynamic> context,
          {List<Map<String, dynamic>>? history,
          String? clientKey,
          bool clientRetry = false,
          CoachCallBudget? budget}) async =>
      _reply;

  @override
  Future<AiChatResponse> chatWithMedia(String message, String mediaUrl,
          String mediaType, Map<String, dynamic> context,
          {String? clientKey, CoachCallBudget? budget}) async =>
      _reply;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Eaten extends NutritionSummaryNotifier {
  @override
  NutritionSummaryData build() => const NutritionSummaryData();
}

class _Sent extends SendMessageNotifier {
  static final sent = <String>[];
  @override
  bool build() => false;
  @override
  Future<void> send(String message, {String? existingCoachKey, String? opening}) async =>
      sent.add(message);
}

void main() {
  test('only the food door\'s own 403 is the end of the free AI', () {
    expect(isFreeAiEnded(_ended()), isTrue);
    expect(isFreeAiEnded(_ended('{"error":"x","code":"FREE_AI_ENDED"}')), isTrue);
    expect(isFreeAiEnded(_ended(const {'code': 'pro_required'})), isFalse);
    expect(isFreeAiEnded(_ended('jwt expired')), isFalse);
    expect(isFreeAiEnded(_ended(const {'code': 'FREE_AI_ENDED'}, 429)), isFalse);
    expect(isFreeAiEnded(StateError('FREE_AI_ENDED')), isFalse);
  });

  group('with the phone\'s boxes', () {
    late Directory dir;
    final window = FreeAiWindow.instance;
    late int rechecked;
    final events = <String>[];

    setUp(() async {
      dir = await setUpHiveForTests();
      window.reset();
      rechecked = 0;
      FreeAiWindow.recheckPro = () async => rechecked++;
      FreeAiWindow.signedIn = () => HiveUserSession.currentOwnerFullId;
      setTestClockTo(DateTime.utc(2027, 1, 10, 6));
      SyncService.pausedForSimulation = true;
      events.clear();
      ErrorTelemetry.debugOnLogEventForTests =
          (op, {String? message}) => events.add(op);
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (e, st, {required String reason, Map<String, String>? extra}) =>
              events.add('nonfatal:$reason');
    });
    tearDown(() async {
      ErrorTelemetry.debugOnLogEventForTests = null;
      ErrorTelemetry.debugOnRecordNonFatalForTests = null;
      ScanMealNotifier.throwBeforeScanForTest = null;
      CartAuditorNotifier.throwBeforeAnalyseForTest = null;
      SyncService.pausedForSimulation = false;
      resetTestClock();
      window.reset();
      await tearDownHiveForTests(dir);
    });

    group('the server said it has ended', () {
      test('the end is now, until the server names the day; null takes it away',
          () async {
        for (final held in [null, _endsAt]) {
          held == null
              ? await MigratedKey.delete(FreeAiWindow.endsAtKey)
              : await MigratedKey.write(
                  FreeAiWindow.endsAtKey, held.toIso8601String());
          final seen = window.revision.value;
          await window.serverSaidEnded(kTestUserId);
          expect(window.endsAt, DateTime.utc(2027, 1, 10, 6));
          expect(window.revision.value, seen + 1);
        }
        expect(rechecked, 2, reason: 'a lapsed PRO is asked for first');
        FreeAiWindow.ask = () async => null;
        await window.refresh();
        expect(window.endsAt, isNull);
      });

      test('someone whose payment is being confirmed is not offered PRO again',
          () async {
        await MigratedKey.write(
            FreeAiWindow.endsAtKey, DateTime.utc(2027).toIso8601String());
        final c = ProviderContainer(overrides: [
          authStateProvider.overrideWith((ref) => const Stream.empty()),
          authUserIdTokenProvider.overrideWithValue(kTestUserId),
        ]);
        addTearDown(c.dispose);
        expect(c.read(freeAiStateProvider), FreeAiState.ended);
        await SubscriptionService.instance.markPaymentInFlight(orderId: 'o1');
        c.invalidate(subscriptionInfoProvider);
        expect(c.read(freeAiStateProvider), FreeAiState.open);
        await SubscriptionService.instance.clearPaymentInFlight();
        c.invalidate(subscriptionInfoProvider);
        expect(c.read(freeAiStateProvider), FreeAiState.ended);
      });

      test('an answer asked for before it does not take it away', () async {
        final asked = Completer<String?>();
        FreeAiWindow.ask = () => asked.future;
        final older = window.refresh();
        await pumpEventQueue();
        await window.serverSaidEnded(kTestUserId);
        asked.complete(null);
        await older;
        expect(window.endsAt, DateTime.utc(2027, 1, 10, 6));
      });

      test('an earlier end stays', () async {
        final early = DateTime.utc(2027, 1, 3, 18, 30);
        await MigratedKey.write(
            FreeAiWindow.endsAtKey, early.toIso8601String());
        await window.serverSaidEnded(kTestUserId);
        expect(window.endsAt, early);
      });

      test('another account by now: nothing, also when it changes while PRO is '
          'asked for', () async {
        await window.serverSaidEnded(_other);
        await window.serverSaidEnded(null);
        expect([window.endsAt, rechecked], [null, 0]);
        FreeAiWindow.recheckPro = () => HiveUserSession.openForUser(_other);
        await window.serverSaidEnded(kTestUserId);
        expect(HiveUserSession.currentOwnerFullId, _other);
        expect(window.endsAt, isNull);
      });
    });

    group('in the chat', () {
      ProviderContainer container() {
        final c = ProviderContainer(overrides: [
          authStateProvider.overrideWith((ref) => const Stream.empty()),
          aiServiceProvider.overrideWithValue(_Ai()),
        ]);
        addTearDown(c.dispose);
        c.listen(chatHistoryProvider, (_, _) {});
        return c;
      }

      final repo = CoachInteractionRepository.instance;
      List<Map> rows() => [
            for (final v in HiveService.instance.coachBox.values)
              if (v is Map && v['user_message'] != null) v
          ];

      test('a message: the answer is shown, not counted, never sent back',
          () async {
        final c = container();
        final before = c.read(messageLimitProvider);
        await c.read(sendMessageProvider.notifier).send('hello');
        await pumpEventQueue();
        expect(c.read(chatHistoryProvider).last.text, _reply.reply);
        expect(c.read(messageLimitProvider), before);
        expect(repo.getTodayUserMessageCount(), 0);
        expect(repo.recentHistoryExchanges(), isEmpty);
        expect(window.endsAt, isNotNull);
      });

      test('a refusal restored without its flags took no message of the day',
          () async {
        Map<String, dynamic> row(String model) => {
              'user_message': 'hello',
              'ai_response': 'x',
              'model_used': model,
              'created_at': DateTime.now().toUtc().toIso8601String(),
            };
        final box = HiveService.instance.coachBox;
        await box.put('coach_1', row('gated'));
        await box.put('coach_2', row('paywall'));
        expect(repo.getTodayUserMessageCount(), 0);
        await box.put('coach_3', row('gemini'));
        expect(repo.getTodayUserMessageCount(), 1);
      });

      test('a photo: no question to keep it, now and after a rebuild (a7c4e1)',
          () async {
        final c = container();
        await c.read(sendMessageProvider.notifier).sendWithMedia('look',
            mediaUrl: 'https://x/a.jpg',
            mediaType: 'image',
            mediaStoragePath: 'u/a.jpg');
        await pumpEventQueue();
        bool asks() => c
            .read(chatHistoryProvider)
            .singleWhere((m) => m.isUser)
            .mediaAnalysisComplete;
        expect(asks(), isFalse);
        c.invalidate(chatHistoryProvider);
        expect(asks(), isFalse);
        expect(window.endsAt, isNotNull);
        // The same turn with a real answer does ask.
        final key = HiveService.instance.coachBox.keys
            .firstWhere((k) => '$k'.startsWith('coach_'));
        await HiveService.instance.coachBox
            .put(key, {...rows().single, 'model_used': 'gemini'});
        c.invalidate(chatHistoryProvider);
        expect(asks(), isTrue);
      });
    });

    group('at the food doors: the words, one line in the log, no fault', () {
      void calm() {
        expect(events.where((e) => e.startsWith('nonfatal:')), isEmpty);
        expect(events, contains('free_ai_ended_answer'));
        expect(window.endsAt, isNotNull);
      }

      test('scan', () async {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        ScanMealNotifier.throwBeforeScanForTest = _ended();
        await c.read(scanMealProvider.notifier).scanImage([1]);
        await pumpEventQueue();
        expect(c.read(scanMealProvider).error, PurchaseCopy.freeAiEnded);
        calm();
      });

      test('cart', () async {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        CartAuditorNotifier.throwBeforeAnalyseForTest = _ended();
        await c.read(cartAuditorProvider.notifier).analyseCart([1]);
        await pumpEventQueue();
        expect(c.read(cartAuditorProvider).error, PurchaseCopy.freeAiEnded);
        calm();
      });

      test('estimate: and the session is left alone', () async {
        var refreshed = 0;
        final r = await CustomFoodEstimator(
          caller: (_) async => throw _ended(),
          refreshSession: () async => refreshed++,
        ).estimate('poha', amount: 100);
        await pumpEventQueue();
        expect((r as EstimateFailed).kind, EstimateFailure.freeAiEnded);
        expect(r.message, PurchaseCopy.freeAiEnded);
        expect(refreshed, 0);
        calm();
      });

      test('food text: before the session refresh and the pause after three '
          'failures (source)', () {
        final src = File(
                'lib/features/nutrition/providers/nutrition_provider.dart')
            .readAsStringSync();
        final from = src.indexOf('Future<void> analyse(String text)');
        final owner = src.indexOf('final owner =', from);
        final caught = src.indexOf('} catch (e, stack) {', from);
        final note = src.indexOf('if (noteFreeAiEnded(e, owner)) {', caught);
        expect(owner, greaterThan(from));
        expect(note, greaterThan(caught));
        for (final later in [
          'nutrition_ai_text_analyse_failed',
          'serviceFailCounts[text] =',
          'refreshSession()',
        ]) {
          expect(src.indexOf(later, caught), greaterThan(note), reason: later);
        }
      });
    });

    group('Home from Wednesday of week 4', () {
      Map<String, dynamic> meal(String source, [String date = '2027-01-10']) =>
          {'date': date, 'source': source};

      test('the number: AI meals of the four weeks, three or more', () {
        final four = [for (final s in ['aiText', 'scan', 'cart', 'aiCoachTool']) meal(s)];
        expect(aiMealsInFreeWeeks(four, _endsAt), 4);
        expect(aiMealsInFreeWeeks(four.take(3), _endsAt), 3);
        expect(aiMealsInFreeWeeks(four.take(2), _endsAt), isNull);
        expect(aiMealsInFreeWeeks([...four, meal('manualSearch'), meal('mealRelog')], _endsAt), 4);
        // 28 December is the first of the 28 days.
        expect(aiMealsInFreeWeeks([...four, meal('scan', '2026-12-28')], _endsAt), 5);
        expect(aiMealsInFreeWeeks([...four, meal('scan', '2026-12-27')], _endsAt), 4);
        expect(aiMealsInFreeWeeks([...four, {...meal('scan'), 'is_saved_meal': true}], _endsAt), 4);
      });

      test('a row that lost its source: no number, unless it is older', () {
        final four = [for (var i = 0; i < 4; i++) meal('scan')];
        expect(aiMealsInFreeWeeks([...four, meal('cloud_restore')], _endsAt), isNull);
        expect(aiMealsInFreeWeeks([...four, meal('cloud_pull')], _endsAt), isNull);
        expect(aiMealsInFreeWeeks([...four, meal('cloud_restore', '2026-12-27')], _endsAt), 4);
      });

      Future<({int? meals})?> card(FreeAiState state,
          {DateTime? offer, bool booked = false}) async {
        final c = ProviderContainer(overrides: [
          freeAiStateProvider.overrideWithValue(state),
          weekOfferProvider.overrideWithValue(offer),
          weekBookedShownProvider.overrideWith((ref, _) => booked),
          nutritionSummaryProvider.overrideWith(_Eaten.new),
        ]);
        addTearDown(c.dispose);
        c.listen(freeAiEndingProvider, (_, _) {});
        return c.read(freeAiEndingProvider);
      }

      test('only in those days, and never beside the extra week card',
          () async {
        await MigratedKey.write(
            FreeAiWindow.endsAtKey, _endsAt.toIso8601String());
        expect(await card(FreeAiState.open), isNull);
        expect(await card(FreeAiState.ended), isNull);
        expect(await card(FreeAiState.endsSoon), (meals: null));
        expect(await card(FreeAiState.endsSoon, offer: DateTime(2027, 1, 25)), isNull);
        expect(await card(FreeAiState.endsSoon, booked: true), isNull);
        for (var i = 0; i < 3; i++) {
          await HiveService.instance.nutritionBox.put('nlog_$i', meal('scan'));
        }
        expect(await card(FreeAiState.endsSoon), (meals: 3));
      });

      test('closed: gone for this end date, back for another', () async {
        await MigratedKey.write(
            FreeAiWindow.endsAtKey, _endsAt.toIso8601String());
        final c = ProviderContainer(overrides: [
          freeAiStateProvider.overrideWithValue(FreeAiState.endsSoon),
          weekOfferProvider.overrideWithValue(null),
          weekBookedShownProvider.overrideWith((ref, _) => false),
          nutritionSummaryProvider.overrideWith(_Eaten.new),
        ]);
        addTearDown(c.dispose);
        c.listen(freeAiEndingProvider, (_, _) {});
        expect(c.read(freeAiEndingProvider), isNotNull);
        await c.read(freeAiEndingProvider.notifier).close();
        expect(c.read(freeAiEndingProvider), isNull);
        await MigratedKey.write(FreeAiWindow.endsAtKey,
            _endsAt.add(const Duration(days: 7)).toIso8601String());
        c.invalidate(freeAiEndingProvider);
        expect(c.read(freeAiEndingProvider), isNotNull);
        expect(UserConfigMigrator.userScopedKeys,
            contains(FreeAiEnding.closedKey));
      });
    });
  });

  group('the doors', () {
    Future<void> pump(WidgetTester tester, FreeAiState state, Widget child) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _Sent.sent.clear();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          freeAiStateProvider.overrideWithValue(state),
          sendMessageProvider.overrideWith(_Sent.new),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      ));
      await tester.pump();
    }

    Future<void> offered(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PaywallSheet), findsOneWidget);
      expect(find.text('AI coaching is a PRO feature'), findsOneWidget);
      expect(find.text(PurchaseCopy.freeAiEnded), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('the sheet of the last free days does not say it is over',
        (tester) async {
      await pump(tester, FreeAiState.endsSoon,
          const PaywallSheet(feature: PurchaseCopy.freeAiEndedFeature));
      expect(find.text(PurchaseCopy.freeAiEndsTitle), findsOneWidget);
      expect(find.text(PurchaseCopy.freeAiEndsSoon), findsOneWidget);
      expect(find.text(PurchaseCopy.freeAiEnded), findsNothing);
      expect(find.text('AI coaching is a PRO feature'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('food text, its mic and the estimate: asked before the cap',
        (tester) async {
      bool? may;
      Widget door() => Consumer(
          builder: (context, ref, _) => TextButton(
              onPressed: () async => may = await passesFoodTextUsageGate(
                  context, ref, isPro: false, onMessage: (_) {}),
              child: const Text('GO')));
      await pump(tester, FreeAiState.ended, door());
      await tester.tap(find.text('GO'));
      await tester.pump();
      expect(may, isFalse);
      await offered(tester);
      await pump(tester, FreeAiState.endsSoon, door());
      await tester.tap(find.text('GO'));
      await tester.pump();
      expect(may, isTrue);
    });

    testWidgets('a suggested action', (tester) async {
      await pump(tester, FreeAiState.ended,
          const SingleChildScrollView(child: CoachSuggestedActions()));
      await tester.tap(find.textContaining('APPLY').first);
      await tester.pump();
      expect(_Sent.sent, isEmpty);
      await offered(tester);
      await pump(tester, FreeAiState.open,
          const SingleChildScrollView(child: CoachSuggestedActions()));
      await tester.tap(find.textContaining('APPLY').first);
      await tester.pump();
      expect(_Sent.sent, hasLength(1));
    });

    testWidgets('scan and cart: before the camera', (tester) async {
      for (final (child, word) in const [
        (ScanMealSection(), 'TAKE PHOTO'),
        (CartAuditorSection(), 'UPLOAD SCREENSHOT'),
      ]) {
        await pump(tester, FreeAiState.ended, SingleChildScrollView(child: child));
        expect(find.textContaining('/'), findsNothing, reason: 'no day count');
        await tester.tap(find.text(word));
        await tester.pump();
        expect(find.text('SCAN YOUR MEAL'), findsNothing);
        await offered(tester);
      }
    });

    testWidgets('Log Food opens on SEARCH when ended, on AI before',
        (tester) async {
      for (final (state, mode) in [
        (FreeAiState.ended, 'SearchModeBody'),
        (FreeAiState.endsSoon, 'AiModeBody'),
      ]) {
        await pump(tester, state, const LogFoodSheet());
        await tester.pump(const Duration(milliseconds: 100));
        expect(
            find.byWidgetPredicate((w) => '${w.runtimeType}' == mode),
            findsOneWidget,
            reason: '$state');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    });
  });
}
