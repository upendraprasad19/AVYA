// AS6e-3b (plan docs/plans/athlete-state-as6e3b-review-news.md): Home says once
// that a Progress Review can be written. On real Hive, with the server's answers
// given.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/home/widgets/progress_review_news_slot.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_news_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_review_repository.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/free_review_window.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/profile/services/progress_review_flag.dart';
import 'package:icanbefitter/features/profile/services/review_news.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';
const _free = ReviewStanding();
const _pro = ReviewStanding(period: 'pro_2026-12');

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

class _Tier extends SubscriptionInfoNotifier {
  @override
  SubscriptionInfoData build() => const SubscriptionInfoData();
  void pro(bool v) => state = SubscriptionInfoData(isPro: v);
}

class _Facts extends Notifier<ReviewInputs> {
  @override
  ReviewInputs build() => _ready;
  void set(ReviewInputs v) => state = v;
}

class _Looks extends ProgressReviewNewsNotifier {
  int count = 0;
  @override
  bool build() => false;
  @override
  Future<void> check() async => count++;
}

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void back() => state++;
}

class _Server extends ProgressReviewRepository {
  ReviewAnswer answer = _free;
  final asked = <Map<String, Object>>[];
  Completer<void>? hold;
  bool breaks = false;
  @override
  Future<ReviewAnswer> send(Map<String, Object> request) async {
    asked.add(request);
    if (breaks) throw StateError('no such thing');
    final now = answer;
    await hold?.future;
    return now;
  }
}

ReviewInputsRead _facts({
  Set<ReviewPart> parts = const {
    ReviewPart.lifts, ReviewPart.foodLog, ReviewPart.goal, //
  },
  List<String> flags = const [],
  bool failed = false,
  String owner = kTestUserId,
}) =>
    ReviewInputsRead(
        owner: owner,
        material: (findings: const [], parts: parts, strong: false),
        flags: flags,
        profileGap: false,
        partFailed: failed);
final _ready = _facts();

final _review = ReviewDoc(
    reduced: false,
    wins: const [(code: 'goal_held', text: 'Good.', values: {})],
    watchouts: const [],
    notes: const [],
    next: const [],
    periodKey: 'free_lifetime',
    createdAt: DateTime.utc(2026, 12, 20, 8));

const _card = ValueKey('progress-review-news');

void main() {
  // First on purpose: the fonts before the Hive helper mocks path_provider.
  testWidgets('the fonts of the notice', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Column(children: [
      for (final s in [AppTypography.mono, AppTypography.body])
        Text('a', style: s),
    ])));
    await tester.pump(const Duration(seconds: 1));
  });

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer c;
    late _Server server;
    var factsRead = 0;
    final token = NotifierProvider<_Token, String>(_Token.new);
    final facts = NotifierProvider<_Facts, ReviewInputs>(_Facts.new);

    void pro(bool v) =>
        (c.read(subscriptionInfoProvider.notifier) as _Tier).pro(v);
    void onDay(String key) =>
        setTestClockTo(DateTime.parse('${key}T06:30:00Z'));

    setUp(() async {
      tmp = await setUpHiveForTests();
      onDay('2026-12-24');
      SyncService.pausedForSimulation = true;
      HiveUserSession.debugCurrentUidResolverForTests =
          () => HiveUserSession.currentOwnerFullId;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await CaptainsLogFlag.debugSet(true);
      await ProgressReviewFlag.debugSet(true);
      server = _Server();
      c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
        subscriptionInfoProvider.overrideWith(_Tier.new),
        progressReviewInputsProvider.overrideWith((ref) {
          factsRead++;
          return ref.watch(facts);
        }),
        progressReviewRepositoryProvider.overrideWithValue(server),
      ]);
    });
    tearDown(() async {
      c.dispose();
      resetTestClock();
      SyncService.pausedForSimulation = false;
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      HiveUserSession.debugCurrentUidResolverForTests = null;
      await tearDownHiveForTests(tmp);
    });

    /// Another run of the app: what is stored stays, what was looked at does not.
    Future<bool> run() async {
      c.invalidate(progressReviewInputsProvider);
      c.invalidate(progressReviewNewsProvider);
      await c.read(progressReviewNewsProvider.notifier).check();
      return c.read(progressReviewNewsProvider);
    }

    Object? stored() => HiveService.instance.userBox.get(ReviewNewsStore.key);

    test('told once, for three days, and the server is asked once', () async {
      expect(await run(), isTrue);
      expect(server.asked.single['ask'], 'status');
      expect(server.asked.single['for_user'], kTestUserId);
      expect(server.asked.single['findings'], isEmpty);
      expect(stored(), {'for': 'free_lifetime', 'on': '2026-12-24'});
      onDay('2026-12-26');
      expect(await run(), isTrue);
      onDay('2026-12-27');
      expect(await run(), isFalse);
      onDay('2027-03-01');
      expect(await run(), isFalse);
      expect(server.asked, hasLength(1));
    });

    test('put away, or the review opened: gone for this period', () async {
      await run();
      c.read(progressReviewNewsProvider.notifier).markRead();
      expect(c.read(progressReviewNewsProvider), isFalse);
      expect(stored(), {'for': 'free_lifetime', 'on': 'read'});
      // Four weeks of logs are not worked out for a notice that is over.
      final reads = factsRead;
      expect(await run(), isFalse);
      expect(factsRead, reads);
      expect(server.asked, hasLength(1));
    });

    test('the screen opened before anything was told: nothing is stored, and '
        'the notice comes when it is due', () async {
      c.read(progressReviewNewsProvider.notifier).markRead();
      expect(stored(), isNull);
      expect(await run(), isTrue);
    });

    test('the screen opened while the server is asked: nobody is told about what '
        'they have just seen', () async {
      server.hold = Completer();
      final notifier = c.read(progressReviewNewsProvider.notifier);
      final look = notifier.check();
      notifier.markRead();
      server.hold!.complete();
      await look;
      expect(c.read(progressReviewNewsProvider), isFalse);
      expect(stored(), {'for': 'free_lifetime', 'on': 'read'});
    });

    test('the second and the third day are judged again: a flag that came up, '
        'or logs that grew thin, take the notice away', () async {
      expect(await run(), isTrue);
      for (final f in [
        _facts(flags: const ['rapid_loss']),
        _facts(parts: const {ReviewPart.lifts, ReviewPart.goal}),
        const ReviewInputsFailed(),
      ]) {
        onDay('2026-12-25');
        c.read(facts.notifier).set(f);
        expect(await run(), isFalse);
      }
      c.read(facts.notifier).set(_ready);
      onDay('2026-12-26');
      expect(await run(), isTrue);
      expect(stored(), {'for': 'free_lifetime', 'on': '2026-12-24'});
      expect(server.asked, hasLength(1));
      // Home stays open over a midnight: the next trigger judges anew.
      onDay('2026-12-27');
      await c.read(progressReviewNewsProvider.notifier).check();
      expect(c.read(progressReviewNewsProvider), isFalse);
    });

    test('written already, on another phone: silence, and the fourteen days '
        'are known here too', () async {
      server.answer = ReviewStanding(done: true, review: _review);
      expect(await run(), isFalse);
      expect(stored(), {'for': 'free_lifetime', 'on': 'read'});
      expect(HiveService.instance.userBox.get(FreeReviewDay.key), '2026-12-20');
      expect(await run(), isFalse);
      expect(server.asked, hasLength(1));
    });

    test('PRO: once in each month; bought and ended', () async {
      expect(await run(), isTrue); // free
      pro(true);
      server.answer = _pro;
      onDay('2026-12-28');
      expect(await run(), isTrue);
      expect(stored(), {'for': 'pro_2026-12', 'on': '2026-12-28'});
      onDay('2026-12-31');
      expect(await run(), isFalse);
      onDay('2027-01-01');
      server.answer = const ReviewStanding(period: 'pro_2027-01');
      expect(await run(), isTrue);
      expect(server.asked, hasLength(3));
      // It ends, and the free one was used before.
      pro(false);
      server.answer = ReviewStanding(done: true, review: _review);
      expect(await run(), isFalse);
      expect(stored(), {'for': 'free_lifetime', 'on': 'read'});
    });

    test('the phone holds a PRO user for free at the start: one request too '
        'many, no second notice', () async {
      pro(true);
      server.answer = _pro;
      await run();
      c.read(progressReviewNewsProvider.notifier).markRead();
      pro(false);
      expect(await run(), isFalse);
      expect(server.asked, hasLength(2));
      expect(stored(), {'for': 'pro_2026-12', 'on': 'read'});
    });

    test('a record of another period shows nothing before the server has '
        'answered, and nothing when it does not', () async {
      for (final (before, answer, shown) in [
        ('free_lifetime', _pro, true), // PRO since today
        ('free_lifetime', const ReviewNone(ReviewProblem.unreachable), false),
        // The server's tier was ahead, the notice of yesterday stands on.
        ('pro_2026-12', _pro, true),
      ]) {
        await HiveService.instance.userBox
            .put(ReviewNewsStore.key, {'for': before, 'on': '2026-12-23'});
        pro(before == 'free_lifetime');
        server
          ..answer = answer
          ..hold = Completer();
        c.invalidate(progressReviewNewsProvider);
        final look = c.read(progressReviewNewsProvider.notifier).check();
        expect(c.read(progressReviewNewsProvider), isFalse, reason: before);
        server.hold!.complete();
        await look;
        expect(c.read(progressReviewNewsProvider), shown, reason: '$answer');
      }
      expect(stored(), {'for': 'pro_2026-12', 'on': '2026-12-23'});
    });

    test('an answer after midnight: told today, for three days', () async {
      server.hold = Completer();
      final look = c.read(progressReviewNewsProvider.notifier).check();
      onDay('2026-12-25');
      server.hold!.complete();
      await look;
      expect(stored(), {'for': 'free_lifetime', 'on': '2026-12-25'});
    });

    test('the switch goes off, or the logs are away again, while the answer is '
        'on its way: nothing is stored or shown', () async {
      for (final stop in [
        () => ProgressReviewFlag.debugSet(false),
        () async =>
            SyncService.instance.debugSetRestoreSettledUserIdForTest(null),
        () async => SyncService.instance
            .debugSetRestoreSettledUserIdForTest(kTestUserId, ownLogs: false),
      ]) {
        await ProgressReviewFlag.debugSet(true);
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        server.hold = Completer();
        c.invalidate(progressReviewNewsProvider);
        final look = c.read(progressReviewNewsProvider.notifier).check();
        await stop();
        server.hold!.complete();
        await look;
        expect(stored(), isNull);
        expect(c.read(progressReviewNewsProvider), isFalse);
      }
      expect(server.asked, hasLength(3));
    });

    test('not enough, a part that failed, a flag of the phone: nobody is asked; '
        'the logs not back: the next trigger looks again', () async {
      for (final f in <ReviewInputs>[
        _facts(parts: const {ReviewPart.lifts, ReviewPart.goal}),
        _facts(failed: true),
        _facts(flags: const ['minor']),
        _facts(owner: _other),
        const ReviewInputsFailed(),
      ]) {
        c.read(facts.notifier).set(f);
        expect(await run(), isFalse);
      }
      // What cannot be read is reported where it is read: once a day, not at
      // every trigger.
      c.read(facts.notifier).set(_ready);
      await c.read(progressReviewNewsProvider.notifier).check();
      expect(server.asked, isEmpty);
      expect(stored(), isNull);
      c.read(facts.notifier).set(const ReviewInputsWaiting());
      c.invalidate(progressReviewNewsProvider);
      final notifier = c.read(progressReviewNewsProvider.notifier);
      await notifier.check();
      c.read(facts.notifier).set(_ready);
      await notifier.check();
      expect(c.read(progressReviewNewsProvider), isTrue);
    });

    test('no answer, paused, reduced: nothing stored, one request a day however '
        'often the app comes back', () async {
      final notifier = c.read(progressReviewNewsProvider.notifier);
      var requests = 0;
      for (final (day, answer) in [
        ('2026-12-24', const ReviewNone(ReviewProblem.unreachable)),
        ('2026-12-25', const ReviewNone(ReviewProblem.paused)),
        ('2026-12-26', const ReviewStanding(reduced: true)),
      ]) {
        onDay(day);
        server
          ..answer = answer
          ..hold = Completer();
        final looks = [for (var i = 0; i < 10; i++) notifier.check()];
        server.hold!.complete();
        await Future.wait(looks);
        await notifier.check();
        expect(server.asked, hasLength(++requests), reason: day);
        expect(stored(), isNull, reason: day);
        expect(c.read(progressReviewNewsProvider), isFalse);
      }
    });

    test('another account, or nobody, while the answer is on its way: nothing '
        'is stored for them', () async {
      for (final next in [_other, '<anon>']) {
        server.hold = Completer();
        c.read(token.notifier).set(kTestUserId);
        await HiveUserSession.openForUser(kTestUserId);
        // A change of account clears the switches and the restore marker.
        await CaptainsLogFlag.debugSet(true);
        await ProgressReviewFlag.debugSet(true);
        SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
        c.invalidate(progressReviewNewsProvider);
        final look = c.read(progressReviewNewsProvider.notifier).check();
        if (next == _other) {
          await HiveUserSession.openForUser(_other);
          await CaptainsLogFlag.debugSet(true);
          await ProgressReviewFlag.debugSet(true);
          SyncService.instance.debugSetRestoreSettledUserIdForTest(_other);
        }
        c.read(token.notifier).set(next);
        // The new account's own frame.
        expect(c.read(progressReviewNewsProvider), isFalse);
        server.hold!.complete();
        await look;
        expect(stored(), isNull, reason: next);
        expect(c.read(progressReviewNewsProvider), isFalse);
      }
      expect(server.asked, hasLength(2));
    });

    test('signed out and in again while the answer is on its way: told once, '
        'and the new session looks for itself', () async {
      server.hold = Completer();
      final look = c.read(progressReviewNewsProvider.notifier).check();
      c.read(token.notifier).set('<anon>');
      expect(c.read(progressReviewNewsProvider), isFalse);
      c.read(token.notifier).set(kTestUserId);
      expect(c.read(progressReviewNewsProvider), isFalse);
      final again = c.read(progressReviewNewsProvider.notifier).check();
      server.hold!.complete();
      await Future.wait([look, again]);
      expect(c.read(progressReviewNewsProvider), isTrue);
      expect(stored(), {'for': 'free_lifetime', 'on': '2026-12-24'});
      expect(server.asked, hasLength(2));
    });

    test('something breaks: it is reported, and Home goes on', () async {
      final reasons = <String?>[];
      ErrorTelemetry.debugOnRecordNonFatalForTests =
          (_, _, {required reason, extra}) => reasons.add(reason);
      addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
      server.breaks = true;
      expect(await run(), isFalse);
      expect(reasons, ['progress_review_news']);
      expect(stored(), isNull);
    });

    test('the boxes of one and the token of the other: nothing is asked, '
        'nothing is written', () async {
      final notifier = c.read(progressReviewNewsProvider.notifier);
      // Signed out a moment ago: the boxes are still open, and no frame has
      // built the new state yet.
      c.read(token.notifier).set('<anon>');
      await notifier.check();
      expect(server.asked, isEmpty);
      c.read(token.notifier).set(kTestUserId);
      expect(c.read(progressReviewNewsProvider), isFalse);
      await HiveUserSession.openForUser(_other);
      await CaptainsLogFlag.debugSet(true);
      await ProgressReviewFlag.debugSet(true);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(_other);
      const told = {'for': 'free_lifetime', 'on': '2026-12-24'};
      await HiveService.instance.userBox.put(ReviewNewsStore.key, told);
      await notifier.check();
      notifier.markRead();
      expect(c.read(progressReviewNewsProvider), isFalse);
      expect(server.asked, isEmpty);
      expect(stored(), told);
    });

    test('the restore has not settled, the switch is off: nothing is asked, '
        'shown or stored', () async {
      await run();
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      expect(await run(), isFalse);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
      await ProgressReviewFlag.debugSet(false);
      expect(await run(), isFalse);
      c.read(progressReviewNewsProvider.notifier).markRead();
      expect(stored(), {'for': 'free_lifetime', 'on': '2026-12-24'});
      expect(server.asked, hasLength(1));
    });

    test('a record nobody can read: silence, and it is left as it is', () async {
      for (final odd in [
        'x', {'for': 'free_lifetime'}, {'for': 1, 'on': 'read'}, //
        {'for': 'free_lifetime', 'on': 'soon'},
      ]) {
        await HiveService.instance.userBox.put(ReviewNewsStore.key, odd);
        expect(await run(), isFalse);
        expect(stored(), odd);
      }
      expect(server.asked, isEmpty);
    });

    testWidgets('on Home: a tap opens the review, the X puts it away',
        (tester) async {
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
                body: ListView(children: const [ProgressReviewNewsSlot()]))),
        GoRoute(
            path: '/profile/progress-review',
            builder: (_, _) => const Text('REVIEW')),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: c, child: MaterialApp.router(routerConfig: router)));
      // The disk and the fake clock take turns; closing a busy box hangs.
      Future<void> settle() async {
        await tester.pumpAndSettle();
        for (var i = 0; i < 100; i++) {
          await tester.pump();
          final done = await tester.runAsync(() => HiveService.instance.userBox
              .flush()
              .then((_) => true)
              .timeout(const Duration(milliseconds: 100),
                  onTimeout: () => false));
          if (done == true) return;
        }
        fail('the write never finished');
      }

      await settle();
      expect(find.byKey(_card), findsOneWidget);
      expect(find.text('PROGRESS REVIEW'), findsOneWidget);
      expect(
          find.text(
              'Your logs are enough for a review. Open it to see what is ready.'),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('progress-review-news-open')));
      await settle();
      expect(find.text('REVIEW'), findsOneWidget);
      expect(stored(), {'for': 'free_lifetime', 'on': 'read'});
      router.go('/');
      await tester.pumpAndSettle();
      expect(find.byKey(_card), findsNothing);
      await tester.runAsync(() => HiveService.instance.userBox
          .delete(ReviewNewsStore.key));
      onDay('2026-12-25');
      await tester.runAsync(
          () => c.read(progressReviewNewsProvider.notifier).check());
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey('progress-review-news-dismiss')));
      await settle();
      expect(find.byKey(_card), findsNothing);
      expect(find.text('REVIEW'), findsNothing);
      expect(stored(), {'for': 'free_lifetime', 'on': 'read'});
    });

    testWidgets('Home looks at its first frame, at each return of the app and '
        'when the logs are back', (tester) async {
      final looks = _Looks();
      final tick = NotifierProvider<_Tick, int>(_Tick.new);
      final home = ProviderContainer(overrides: [
        progressReviewNewsProvider.overrideWith(() => looks),
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(tick)),
      ]);
      addTearDown(home.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: home,
          child: const MaterialApp(home: ProgressReviewNewsSlot())));
      expect(looks.count, 1);
      for (final s in [
        AppLifecycleState.inactive, AppLifecycleState.hidden,
        AppLifecycleState.paused, AppLifecycleState.hidden,
        AppLifecycleState.inactive, AppLifecycleState.resumed, //
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      expect(looks.count, 2);
      home.read(tick.notifier).back();
      await tester.pump();
      expect(looks.count, 3);
      // a start without a network: the restore gave up, no other tick follows
      SyncService.instance.restoreGaveUpTick.value++;
      await tester.pump(const Duration(milliseconds: 1)); // riverpod's zero timer
      expect(looks.count, 4);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
