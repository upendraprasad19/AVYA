// AS6e-1d (plan docs/plans/athlete-state-as6e1b-review-app.md, section 5): the
// Progress Review screen with the real notifier; the facts and the server's
// answers are given.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/features/profile/services/progress_review_sections.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_news_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_provider.dart';
import 'package:icanbefitter/features/profile/providers/card_rights_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/repositories/progress_review_repository.dart';
import 'package:icanbefitter/features/profile/screens/progress_review_list_screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_review_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/progress_review_answer.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/profile/widgets/progress_review/review_doc_view.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../helpers/hive_test_setup.dart';

class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String t) => state = t;
}

class _Facts extends Notifier<ReviewInputs> {
  _Facts(this.first);
  final ReviewInputs first;
  @override
  ReviewInputs build() => first;
  void set(ReviewInputs i) => state = i;
}

class _Profile extends UserProfileNotifier {
  @override
  Map<String, dynamic> build() => {'units_system': 'metric'};
}

class _News extends ProgressReviewNewsNotifier {
  int reads = 0;
  @override
  bool build() => false;
  @override
  void markRead() => reads++;
}

/// Learns the day of the free review without the disk: a write under the fake
/// clock never ends.
class _Day extends FreeReviewOnNotifier {
  @override
  String? build() => null;
  @override
  void learn(ReviewDoc? doc) {
    if (doc?.periodKey == 'free_lifetime') state = '2026-12-24';
  }
}

/// Answers in turn, the last one again and again; [asked] = what was sent.
class _Server extends ProgressReviewRepository {
  _Server(this.answers);
  final List<ReviewAnswer> answers;
  final asked = <Object?>[];
  Completer<void>? hold;
  @override
  Future<ReviewAnswer> send(Map<String, Object> request) async {
    asked.add(request['ask']);
    final answer = answers.length > 1 ? answers.removeAt(0) : answers.single;
    await hold?.future;
    return answer;
  }
}

const _three = {ReviewPart.goal, ReviewPart.trainingDays, ReviewPart.lifts};
ReviewInputsRead _facts({
  Set<ReviewPart> parts = _three,
  List<String> flags = const [],
  bool gap = false,
  bool failed = false,
  String owner = kTestUserId,
}) =>
    ReviewInputsRead(
        owner: owner,
        material: (findings: const [], parts: parts, strong: false),
        flags: flags,
        gapSpot: gap ? 'date_of_birth' : null,
        partFailed: failed);

const _long = 'Dumbbell Over Bench Single Arm Neutral Grip Wrist Curl Slowly'; // 61
ReviewDoc _doc(
        {bool reduced = false,
        String? period,
        bool one = false,
        ReviewSince? since,
        List<ReviewSection> sections = const []}) =>
    ReviewDoc(
      reduced: reduced,
      since: since,
      sections: sections,
      wins: const [
        (
          code: 'lift_up',
          text: '{{lift}} improved, from {{from}} to {{to}}.',
          values: {
            'lift': _long,
            'from': {'kg': 60, 'reps': 8},
            'to': {'kg': 65, 'reps': 8},
          }
        ),
        (code: 'later', text: 'Up by {{new_thing}}.', values: {'new_thing': 3}),
      ],
      watchouts: one ? const [] : const [
        (
          code: 'protein_short',
          text: 'Your {{slot}} brings the least.',
          values: {'slot': 'breakfast'}
        ),
      ],
      notes: const [
        (
          code: 'weight_down',
          text: 'Your weight is going down by about {{per_week}} a week.',
          values: {'per_week': 0.33}
        ),
      ],
      next: const [(code: 'protein_short', text: 'Add a protein food.', values: {})],
      periodKey: period,
      createdAt: period == null ? null : DateTime.utc(2026, 12, 23, 20),
    );

final _log = CaptainsLog([
  CaptainsLogEntry(
      kind: CaptainsLogKind.trainingDays,
      state: CaptainsLogState.needsMore,
      progress: (have: 4, need: 6, slot: null),
      reading: TrainingSoFarReading(sessions: 4, spanDays: 16)),
  const CaptainsLogEntry(
      kind: CaptainsLogKind.loggingDays, state: CaptainsLogState.needsMore),
]);

void main() {
  // Before the Hive helper mocks path_provider, so outside the group.
  testWidgets('fonts first', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Material(
        child: Column(children: [
          for (final style in [
            AppTypography.body, AppTypography.bodyM, AppTypography.bodySm, //
            AppTypography.titleS, AppTypography.titleM, AppTypography.mono,
          ])
            Text('x', style: style),
          WardButton(label: 'x', onPressed: () {}),
          const WardChip(label: 'x', tone: WardChipTone.gold),
        ]),
      ),
    ));
  });

  group('the screen', _screen);

  test('one place makes the yes, and two sentences in the words name PRO', () {
    final sources = {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart')) f.path: f.readAsStringSync(),
    };
    expect([
      for (final e in sources.entries)
        if (RegExp(r'FreeReviewYes \w+ =').hasMatch(e.value)) e.key,
    ], [
      'lib/features/profile/widgets/progress_review/free_review_sheet.dart',
    ]);
    expect(
        RegExp(r'\bPRO\b')
            .allMatches(
                sources['lib/core/copy/progress_review_copy.dart']!.replaceAll(
                    RegExp(r"'[^']*PROFILE[^']*'"), ''))
            .length,
        2);
  });
}

void _screen() {
  late Directory tmp;
  setUp(() async => tmp = await setUpHiveForTests());
  tearDown(() => tearDownHiveForTests(tmp));
  final token = NotifierProvider<_Token, String>(_Token.new);
  late NotifierProvider<_Facts, ReviewInputs> facts;
  late ProviderContainer c;
  late GoRouter router;
  late _News news;
  var logBuilds = 0;

  Future<void> pump(WidgetTester tester, ReviewInputs inputs, _Server server,
      {double scale = 1,
      Size size = const Size(390, 4000),
      Future<void> Function()? photos,
      bool suggests = false}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    facts = NotifierProvider<_Facts, ReviewInputs>(() => _Facts(inputs));
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(token)),
      progressReviewInputsProvider.overrideWith((ref) => ref.watch(facts)),
      progressReviewRepositoryProvider.overrideWithValue(server),
      reviewPhotosProvider.overrideWithValue(photos ?? () async {}),
      captainsLogProvider.overrideWith((ref) {
        logBuilds++;
        return _log;
      }),
      userProfileProvider.overrideWith(_Profile.new),
      freeReviewOnProvider.overrideWith(_Day.new),
      progressReviewNewsProvider.overrideWith(() => news = _News()),
      proposalsProvider.overrideWith((ref) => [
            if (suggests)
              const Proposal(
                  code: ProposalCode.n4,
                  key: 'n4',
                  reason: 'You often eat paneer.',
                  fullChange: 'Plans use it.',
                  askLabel: 'USE MY FOODS'),
          ]),
    ]);
    addTearDown(c.dispose);
    router = GoRouter(initialLocation: '/profile/captains-log/progress-review', routes: [
      GoRoute(
          path: '/profile',
          builder: (_, _) => const Text('PROFILE'),
          routes: [
            GoRoute(
                path: 'captains-log',
                builder: (context, _) => TextButton(
                    onPressed: () =>
                        context.go('/profile/captains-log/progress-review'),
                    child: const Text('THE LOG')),
                routes: [
                  GoRoute(
                      path: 'progress-review',
                      builder: (_, _) => const ProgressReviewScreen(),
                      routes: [
                        GoRoute(
                            path: 'all',
                            builder: (_, _) =>
                                const ProgressReviewListScreen()),
                      ]),
                ]),
            GoRoute(
                path: 'edit',
                builder: (context, _) => TextButton(
                    onPressed: () => context.pop(), child: const Text('SAVED'))),
          ]),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  List<String> texts(WidgetTester tester) => [
        for (final t in tester.widgetList<Text>(find.descendant(
            of: find.byType(SingleChildScrollView), matching: find.byType(Text))))
          t.data!,
      ];

  /// What a screen reader says by itself when it changes.
  Finder spoken(Finder text) => find.ancestor(
      of: text,
      matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true));

  Finder button(String key) => find.byKey(Key('review_$key'));
  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  const bar =
      'A review opens when three of these are ready, or two when one of them is '
      "a strong reading in your Captain's Log.";
  const reduced =
      'This review does not cover goal, weight or food. It reads only what you '
      'log: on a day you log food, log every meal. For questions about your '
      'weight or your eating, ask a doctor.';
  const standing =
      'This is no medical advice. If you are pregnant, have a condition or take '
      'medicine, ask your doctor before you change how you eat or train.';
  const review = [
    'Written on 24 Dec 2026, from your logs.', // 23 December in UTC
    'WHAT WENT WELL',
    '$_long improved, from 60 kg × 8 to 65 kg × 8.',
    'WHAT TO WATCH',
    'Your breakfast brings the least.',
    'ALSO NOTED',
    'Your weight is going down by about 0.3 kg a week.',
    'NEXT FOUR WEEKS',
    'Add a protein food.',
  ];

  group('the six sections', () {
    final shared = jsonDecode(File(
            'supabase/functions/_shared/testdata/progress_review_sections.json')
        .readAsStringSync()) as Map<String, dynamic>;
    final behind = (shared['codes'] as Map)['muscle_behind'] as Map;

    /// As the server stores them, read by the app's own reader.
    ReviewDoc stored(
            {bool reduced = false,
            bool missing = false,
            List<Map<String, Object?>>? of}) =>
        ReviewDoc.of({
          'contract_version': 1,
          'reduced': reduced,
          'findings': [
            {'id': 'f1', 'code': 'protein_even', 'values': <String, Object>{}},
          ],
          'wins': [
            {'finding_id': 'f1', 'text': 'The summary.'},
          ],
          'watchouts': <Object>[],
          'notes': <Object>[],
          'next_four_weeks': [
            {'finding_id': 'f1', 'text': 'The old step.'},
          ],
          'period_key': 'free_lifetime',
          'created_at': '2026-12-23T20:00:00Z',
          'sections': of ??
              [
                for (final id in shared['sections'] as List)
                  {
                    'id': id,
                    'lines': [
                      if (missing)
                        {
                          'code': '${id}_missing',
                          'text': (shared['missing'] as Map)[id],
                          'values': <String, Object>{},
                        }
                      else if (id == 'next')
                        {
                          'code': 'muscle_behind',
                          'text': behind['next'],
                          'why': behind['text'],
                          'values': (shared['examples'] as Map)['muscle_behind'],
                        }
                      else
                        for (final e in (shared['codes'] as Map).entries)
                          if ((e.value as Map)['section'] == id)
                            {
                              'code': e.key,
                              'text': (e.value as Map)['text'],
                              'values': (shared['examples'] as Map)[e.key],
                            },
                    ],
                  },
              ],
        })!;
    Future<void> show(WidgetTester tester, ReviewDoc doc,
            {double scale = 1, Size size = const Size(390, 6000)}) =>
        pump(tester, _facts(), _Server([ReviewStanding(done: true, review: doc)]),
            scale: scale, size: size);

    testWidgets('below the summary, in their order; the steps stand once, with '
        'their reason', (tester) async {
      await show(tester, stored());
      final all = texts(tester);
      final titles = ProgressReviewCopy.sections.values.toList();
      expect([for (final t in all) if (titles.contains(t)) t], titles);
      expect(all.indexOf('The summary.'), lessThan(all.indexOf('TRAINING')));
      expect(all, isNot(contains('NEXT FOUR WEEKS')));
      expect(all, isNot(contains('The old step.')));
      final step = all.indexOf(
          'Do the Calves sets of your plan first, while you are fresh.');
      expect(all[step + 1],
          'Furthest behind your plan: Calves, 2 of 6 sets a week.');
      // The muscles are rows, not one long sentence.
      expect(all, containsAllInOrder(['Chest', '11 of 12', 'Calves', '0 of 6']));
      expect(all.where((t) => t.contains('done and planned')), isEmpty);
      expect(all, contains('Body fat: 22.5%, from the tape on 3 Dec 2026.'));
    });

    testWidgets('a photo that is not on this phone: words, and no other photo',
        (tester) async {
      await show(tester, stored());
      expect(find.text(ProgressReviewCopy.photoGone), findsNWidgets(2));
      expect(find.byType(Image), findsNothing);
      expect(texts(tester), containsAll(['1 Jul 2026', '20 Dec 2026']));
    });

    testWidgets('a section without data says what is missing', (tester) async {
      await show(tester, stored(missing: true));
      expect(texts(tester),
          containsAll((shared['missing'] as Map).values.cast<String>()));
      expect(texts(tester), isNot(contains('The old step.')));
    });

    testWidgets('a review from before them is the review of then', (tester) async {
      await show(tester, stored(of: const []));
      expect(texts(tester), containsAllInOrder(['NEXT FOUR WEEKS', 'The old step.']));
      for (final t in ProgressReviewCopy.sections.values) {
        expect(find.text(t), findsNothing);
      }
    });

    testWidgets('reduced: nothing of body and food, whatever the server sent',
        (tester) async {
      await pump(
          tester,
          _facts(flags: ['minor']),
          _Server([ReviewWritten(stored(reduced: true), stored: false)]));
      await tap(tester, button('ask'));
      final all = texts(tester);
      expect(all, containsAll(['TRAINING', 'STRENGTH', 'MUSCLE BALANCE']));
      expect(all, isNot(contains('BODY')));
      expect(all, isNot(contains('FOOD')));
      expect(all.where((t) => RegExp(r'kcal|Weight:|Waist|Body fat').hasMatch(t)),
          isEmpty);
    });

    testWidgets('what a newer server adds is left out, the rest is there',
        (tester) async {
      await show(
          tester,
          stored(of: [
            {'id': 'later', 'lines': [{'code': 'x', 'text': 'New.', 'values': {}}]},
            {'id': 'training', 'lines': [
              {'code': 'x', 'text': '{{later}} days.', 'values': {'later': 3}},
              {'code': 'train_missing', 'text': 'Old.', 'values': {}},
              'junk',
            ]},
            {'id': 'food', 'lines': 'junk'},
          ]));
      final all = texts(tester);
      expect(all, containsAllInOrder(['TRAINING', 'Old.']));
      expect(all, isNot(contains('New.')));
      expect(all, isNot(contains('FOOD')));
    });

    testWidgets('a small screen with large text: nothing runs over',
        (tester) async {
      await show(tester, stored(), scale: 2, size: const Size(320, 9000));
      expect(tester.takeException(), isNull);
      expect(find.text('MUSCLE BALANCE'), findsOneWidget);
    });

    testWidgets('the list of photos is asked for when the screen opens, and '
        'nothing is written before it is there', (tester) async {
      final list = Completer<void>();
      var asked = 0;
      final server = _Server([const ReviewStanding()]);
      await pump(tester, _facts(), server, photos: () {
        asked++;
        return list.future;
      });
      expect(asked, 1);
      await tester.tap(button('ask'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(ProgressReviewCopy.freeTitle), findsNothing);
      // The button says that it heard the tap; a second one is no second ask.
      expect(find.text(ProgressReviewCopy.preparing), findsOneWidget);
      await tester.tap(button('ask'));
      await tester.pump();
      list.complete();
      await tester.pumpAndSettle();
      expect(find.text(ProgressReviewCopy.freeTitle), findsOneWidget);
      expect(find.text(ProgressReviewCopy.preparing), findsNothing);
      expect(asked, 1);
      expect(server.asked, ['status']);
      // The list of all reviews draws the same photos and asks on its own.
      await tap(tester, find.byKey(const Key('free_review_no')));
      expect(find.text(ProgressReviewCopy.freeTitle), findsNothing);
      router.go('/profile/captains-log/progress-review/all');
      await tester.pumpAndSettle();
      expect(asked, 2);
    });

    testWidgets('the sheet says how many sections have data', (tester) async {
      final read = ReviewInputsRead(
          owner: kTestUserId,
          material: (findings: const [], parts: _three, strong: false),
          flags: const [],
          gapSpot: null,
          partFailed: false,
          sections: const [
            (section: ReviewSectionId.training, code: 'a', values: {}),
            (section: ReviewSectionId.training, code: 'b', values: {}),
            (section: ReviewSectionId.food, code: 'c', values: {}),
          ]);
      await pump(tester, read, _Server([const ReviewStanding()]));
      await tap(tester, button('ask'));
      expect(
          find.text('Below the summary, 2 of 5 sections about training, '
              'strength, muscles, body and food can be filled today.'),
          findsOneWidget);
    });
  });

  testWidgets('day 1: the parts with what each one needs, no button; the way to '
      'the log', (tester) async {
    await pump(tester, _facts(parts: {}), _Server([const ReviewStanding()]));
    expect(texts(tester), [
      bar,
      'WHAT A REVIEW READS',
      'Goal',
      'Lifts',
      CaptainsLogCopy.liftsNeedsMore,
      'Training days',
      '4 of 6 training days, covering 16 of 21 days.',
      'Food logging',
      'Shows once you have two weeks of history.',
      'Protein by meal',
      "OPEN CAPTAIN'S LOG",
    ]);
    expect(news.reads, greaterThan(0), reason: "Home's notice has done its work");
    await tap(tester, button('open_log'));
    // Up to the log, not a second log on top of the review.
    expect(router.state.uri.path, '/profile/captains-log');
    expect(router.canPop(), isTrue);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('PROFILE'), findsOneWidget);
    router.go('/profile/captains-log');
    await tester.pumpAndSettle();
    await tap(tester, find.text('THE LOG')); // and back
    expect(button('open_log'), findsOneWidget);
  });

  testWidgets('a free user: the sheet, NOT YET sends nothing, WRITE IT sends '
      'the yes once; the review stays, no word about PRO', (tester) async {
    final server = _Server([
      const ReviewStanding(),
      ReviewWritten(_doc(period: 'free_lifetime'), stored: true),
    ]);
    await pump(tester, _facts(), server);
    expect(texts(tester).take(8), [
      '3 of 5 parts are ready. What is not ready is left out.',
      'WHAT A REVIEW READS', 'Goal', 'READY', 'Lifts', 'READY', //
      'Training days', 'READY',
    ]);
    expect(spoken(find.text('WRITE MY REVIEW')), findsNothing,
        reason: 'an idle button is not announced');
    await tap(tester, button('ask'));
    expect(
        find.text('This is your one free review. 3 of 5 parts are ready today; '
            'what is not ready is left out.'),
        findsOneWidget);
    await tap(tester, find.byKey(const Key('free_review_no')));
    expect(server.asked, ['status']);
    await tap(tester, button('ask'));
    server.hold = Completer();
    await tester.tap(find.byKey(const Key('free_review_yes')));
    await tester.pumpAndSettle();
    expect(find.text('WRITING'), findsOneWidget);
    expect(spoken(find.text('WRITING')), findsOneWidget);
    expect(tester.widget<WardButton>(find.byType(WardButton).first).onPressed,
        isNull);
    await tester.tap(button('ask'));
    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(server.asked, ['status', 'free_review']);
    expect(texts(tester), [
      ...review,
      'This was your one free review. It stays here.',
      standing,
    ]);
    expect(spoken(find.text(review.first)), findsOneWidget);
  });

  testWidgets('the sheet says what the review opens, '
      'and they stand under a review that stays, not under another one',
      (tester) async {
    const opens =
        'For 14 days it also opens the diet plan suggestions of PRO, when your '
        'food log supports one.';
    final cards = find.byKey(const ValueKey('proposal_n4'));
    await pump(
        tester,
        _facts(),
        _Server([
          const ReviewStanding(),
          ReviewWritten(_doc(period: 'free_lifetime'), stored: true),
        ]),
        suggests: true);
    expect(cards, findsNothing);
    await tap(tester, button('ask'));
    expect(find.text(opens), findsOneWidget);
    await tap(tester, find.byKey(const Key('free_review_yes')));
    expect(cards, findsOneWidget);
    final line = find.byKey(const Key('review_opened'));
    expect(tester.getTopLeft(line).dy,
        greaterThan(tester.getTopLeft(find.text(standing)).dy));
    expect(tester.getTopLeft(cards).dy, greaterThan(tester.getTopLeft(line).dy));
    for (final (name, answer) in [
      ('an older one', ReviewStanding(
          period: 'pro_2026-12', review: _doc(period: 'pro_2026-11'))),
      ('a flagged user', const ReviewStanding(reduced: true)),
      ('none', const ReviewStanding()),
    ]) {
      await pump(tester, _facts(), _Server([answer]), suggests: true);
      expect(cards, findsNothing, reason: name);
    }
    // What the cards watched is let go of on a timer.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('the parts change under the open sheet: it says the new number, '
      'and the yes is to that', (tester) async {
    final server = _Server([
      const ReviewStanding(),
      ReviewWritten(_doc(period: 'free_lifetime'), stored: true),
    ]);
    await pump(tester, _facts(), server);
    await tap(tester, button('ask'));
    c.read(facts.notifier).set(_facts(parts: {..._three, ReviewPart.protein}));
    await tester.pump();
    expect(find.textContaining('4 of 5 parts are ready today'), findsOneWidget);
    await tap(tester, find.byKey(const Key('free_review_yes')));
    expect(server.asked, ['status', 'free_review']);
  });

  testWidgets('a flag, or too little left, under the open sheet: it goes on the '
      'next frame, and nothing is sent that nobody asked for', (tester) async {
    for (final (why, now) in <(String, ReviewInputs)>[
      ('a flag', _facts(flags: ['minor'])),
      ('two parts', _facts(parts: {ReviewPart.goal, ReviewPart.lifts})),
      ('a part that failed', _facts(failed: true)),
      ('the logs away', const ReviewInputsWaiting()),
    ]) {
      final server = _Server([const ReviewStanding()]);
      await pump(tester, _facts(), server);
      await tap(tester, button('ask'));
      expect(find.byKey(const Key('free_review_yes')), findsOneWidget);
      c.read(facts.notifier).set(now);
      await tester.pump();
      expect(find.byKey(const Key('free_review_yes')), findsNothing,
          reason: why);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(server.asked, ['status']);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the screen is left with the sheet open: nothing is sent',
      (tester) async {
    final server = _Server([const ReviewStanding()]);
    await pump(tester, _facts(), server);
    await tap(tester, button('ask'));
    router.go('/profile');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('free_review_yes')), findsNothing);
    expect(find.text('PROFILE'), findsOneWidget);
    expect(server.asked, ['status']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what the server said before is not drawn: opened again, the logs '
      'away and back, a flag that came and went', (tester) async {
    final done =
        ReviewStanding(done: true, review: _doc(period: 'free_lifetime'));
    final server = _Server([done]);
    await pump(tester, _facts(), server);
    expect(texts(tester), containsAll(review));
    void none(String why) {
      for (final line in review) {
        expect(find.text(line), findsNothing, reason: why);
      }
    }

    for (final (why, away) in <(String, ReviewInputs?)>[
      ('opened again', null),
      ('the logs were away', const ReviewInputsWaiting()),
      ('a flag', _facts(flags: ['minor'])),
    ]) {
      final before = server.asked.length;
      server.hold = Completer();
      if (away == null) {
        router.go('/profile');
        await tester.pumpAndSettle();
        router.go('/profile/captains-log/progress-review');
      } else {
        c.read(facts.notifier).set(away);
        await tester.pumpAndSettle();
        none(why);
        c.read(facts.notifier).set(_facts());
      }
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump();
        none('$why, frame $frame');
      }
      expect(find.byKey(const Key('review_checking')), findsOneWidget);
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(server.asked.skip(before), ['status'], reason: why);
      expect(texts(tester), containsAll(review), reason: why);
    }
    // Opened while the logs were away.
    router.go('/profile');
    await tester.pumpAndSettle();
    c.read(facts.notifier).set(const ReviewInputsWaiting());
    router.go('/profile/captains-log/progress-review');
    await tester.pumpAndSettle();
    final before = server.asked.length;
    server.hold = Completer();
    c.read(facts.notifier).set(_facts());
    await tester.pump();
    none('opened without logs');
    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(server.asked.skip(before), ['status']);
    expect(texts(tester), containsAll(review));
  });

  testWidgets('closed while a review is being written, and opened again: it is '
      'shown when it is there', (tester) async {
    final server = _Server([
      const ReviewStanding(),
      ReviewWritten(_doc(period: 'free_lifetime'), stored: true),
    ]);
    await pump(tester, _facts(), server);
    await tap(tester, button('ask'));
    server.hold = Completer();
    await tap(tester, find.byKey(const Key('free_review_yes')));
    router.go('/profile');
    await tester.pumpAndSettle();
    router.go('/profile/captains-log/progress-review');
    await tester.pump();
    await tester.pump();
    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(server.asked, ['status', 'free_review']);
    expect(texts(tester), containsAll(review));
  });

  testWidgets('another account under the open sheet: it closes, and theirs is '
      'asked', (tester) async {
    final server = _Server([const ReviewStanding()]);
    await pump(tester, _facts(), server);
    await tap(tester, button('ask'));
    c.read(token.notifier).set('<anon>');
    await tester.pumpAndSettle(const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.byKey(const Key('free_review_yes')), findsNothing);
    expect(server.asked, ['status']);
    c.read(token.notifier).set(kTestUserId);
    await tester.pumpAndSettle();
    expect(server.asked, ['status', 'status']);
  });

  testWidgets('a PRO user: no sheet; the next one from the 1st',
      (tester) async {
    final server = _Server([
      const ReviewStanding(period: 'pro_2026-12'),
      ReviewWritten(_doc(period: 'pro_2026-12'), stored: true),
    ]);
    await pump(tester, _facts(), server);
    await tap(tester, button('ask'));
    expect(server.asked, ['status', 'review']);
    expect(texts(tester).skip(review.length), [
      'With PRO, the next one can be written from 1 Jan 2027.', standing, //
    ]);
    expect(button('ask'), findsNothing);
  });

  testWidgets('an older review stands above what the next one would read',
      (tester) async {
    await pump(
        tester,
        _facts(),
        _Server([
          ReviewStanding(
              period: 'pro_2026-12', review: _doc(period: 'pro_2026-11')),
        ]));
    expect(texts(tester).skip(review.length).take(2), [
      'This is your last review. Below is what the next one would read.',
      '3 of 5 parts are ready. What is not ready is left out.',
    ]);
    expect(button('ask'), findsOneWidget);
  });

  testWidgets('a review that was not saved can be asked for again',
      (tester) async {
    await pump(
        tester,
        _facts(),
        _Server([
          const ReviewStanding(period: 'pro_2026-12'),
          ReviewWritten(_doc(one: true), stored: false),
        ]));
    await tap(tester, button('ask'));
    expect(button('wins'), findsOneWidget);
    expect(button('watchouts'), findsNothing); // no empty card
    expect(texts(tester), contains(ProgressReviewCopy.notSaved));
    expect(button('ask'), findsOneWidget);
  });

  testWidgets('a flagged user: the two parts and the same lines whatever the '
      'flag; the gap in the profile, and asked again after it is filled',
      (tester) async {
    final server = _Server([const ReviewStanding()]);
    await pump(tester, _facts(flags: ['minor']), server);
    final shown = texts(tester);
    expect(shown, [
      'A review can say how your training is going.',
      'WHAT A REVIEW READS', 'Lifts', 'READY', 'Training days', 'READY', //
      'WRITE MY REVIEW', "OPEN CAPTAIN'S LOG", reduced,
    ]);
    expect(server.asked, isEmpty);
    for (final flag in ['very_low_intake', 'underweight_now', 'rapid_loss']) {
      c.read(facts.notifier).set(_facts(flags: [flag]));
      await tester.pump();
      expect(texts(tester), shown, reason: flag);
    }
    c.read(facts.notifier).set(_facts(flags: ['age_unknown'], gap: true));
    await tester.pump();
    expect(texts(tester).skip(shown.length), [
      'Your date of birth, height or weight is missing in your profile. Add it '
          'and ask again.',
      'EDIT PROFILE',
    ]);
    await tap(tester, button('edit_profile'));
    c.read(facts.notifier).set(_facts());
    await tap(tester, find.text('SAVED'));
    expect(server.asked, isNotEmpty);
    expect(texts(tester).first,
        '3 of 5 parts are ready. What is not ready is left out.');
  });

  testWidgets('the gap in the profile is filled after a reduced review: the '
      'server is asked again, or the user would stay flagged', (tester) async {
    final server = _Server([
      ReviewWritten(_doc(reduced: true), stored: false),
      const ReviewStanding(),
    ]);
    await pump(tester, _facts(flags: ['age_unknown'], gap: true), server);
    await tap(tester, button('ask'));
    // Not kept by design: no line says that a part was left out.
    expect(texts(tester), contains(reduced));
    expect(texts(tester), isNot(contains(ProgressReviewCopy.notSaved)));
    await tap(tester, button('edit_profile'));
    c.read(facts.notifier).set(_facts());
    await tap(tester, find.text('SAVED'));
    expect(server.asked, ['review', 'status']);
    expect(texts(tester), contains('Goal'));
  });

  testWidgets('a sentence nobody can fill is left out, and reported once by its '
      'code alone', (tester) async {
    ReviewDocView.debugResetReports();
    final sent = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, _, {required reason, extra}) => sent.add('$reason $e $extra');
    addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
    await pump(
        tester,
        _facts(),
        _Server([
          ReviewStanding(done: true, review: _doc(period: 'free_lifetime')),
        ]));
    c.read(facts.notifier).set(_facts(parts: ReviewPart.values.toSet()));
    await tester.pump();
    expect(texts(tester), containsAll(review));
    expect(find.textContaining('Up by'), findsNothing);
    expect(sent, [
      'progress_review_sentence Bad state: no words for later null',
    ]);
  });

  testWidgets('a review of which nothing can be said: one line, not an empty '
      'review', (tester) async {
    await pump(
        tester,
        _facts(),
        _Server([
          ReviewStanding(
              done: true,
              review: ReviewDoc(
                  reduced: false,
                  wins: const [(code: 'later', text: '{{x}}', values: {})],
                  watchouts: const [],
                  notes: const [],
                  next: const [],
                  periodKey: 'free_lifetime',
                  createdAt: DateTime.utc(2026, 12, 23, 20))),
        ]));
    expect(texts(tester).take(2), [
      'This version of the app cannot show your review. Update the app to read '
          'it.',
      'This was your one free review. It stays here.',
    ]);
    expect(find.textContaining('Written on'), findsNothing);
  });

  testWidgets("the way back is the Captain's Log", (tester) async {
    await pump(tester, _facts(), _Server([const ReviewStanding()]));
    await tap(tester, find.byKey(const Key('progress_review_back')));
    expect(find.text('THE LOG'), findsOneWidget);
  });

  testWidgets('flagged by the server alone: the same lines', (tester) async {
    await pump(
        tester, _facts(), _Server([const ReviewStanding(reduced: true)]));
    expect(texts(tester).last, reduced);
    expect(texts(tester), isNot(contains('Goal')));
  });

  testWidgets('a flag that appears takes the review away on the next frame',
      (tester) async {
    await pump(
        tester,
        _facts(),
        _Server([
          ReviewStanding(done: true, review: _doc(period: 'free_lifetime')),
        ]));
    expect(texts(tester), containsAll(review));
    c.read(facts.notifier).set(_facts(flags: ['rapid_loss']));
    await tester.pump();
    for (final line in review) {
      expect(find.text(line), findsNothing);
    }
    expect(find.text(reduced), findsOneWidget);
  });

  testWidgets('before the server has answered: no part is named',
      (tester) async {
    final server = _Server([const ReviewStanding()])..hold = Completer();
    await pump(tester, _facts(), server);
    expect(find.byKey(const Key('review_checking')), findsOneWidget);
    expect(find.bySemanticsLabel('Looking up your review'), findsOneWidget);
    expect(spoken(find.byKey(const Key('review_checking'))), findsOneWidget);
    expect(texts(tester), isEmpty);
    server.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('review_checking')), findsNothing);
    expect(server.asked, ['status']);
  });

  testWidgets('the logs come back while the screen is open: it asks then',
      (tester) async {
    final server = _Server([const ReviewStanding()]);
    await pump(tester, const ReviewInputsWaiting(), server);
    expect(texts(tester), [ProgressReviewCopy.waiting]);
    expect(server.asked, isEmpty);
    c.read(facts.notifier).set(_facts());
    await tester.pumpAndSettle();
    expect(server.asked, ['status']);
    expect(button('ask'), findsOneWidget);
  });

  testWidgets('a part of the log, or all of it, cannot be read: TRY AGAIN, no '
      'review', (tester) async {
    await pump(tester, const ReviewInputsFailed(), _Server([const ReviewStanding()]));
    expect(texts(tester), [ProgressReviewCopy.failed, 'TRY AGAIN']);
    c.read(facts.notifier).set(_facts(failed: true));
    await tester.pumpAndSettle();
    expect(button('ask'), findsNothing);
    expect(texts(tester), isNot(contains(bar)));
    final built = logBuilds;
    await tap(tester, button('retry_log'));
    expect(logBuilds, greaterThan(built));
  });

  testWidgets('each way a review does not come has its own line; only the lost '
      'one is tried again', (tester) async {
    for (final (problem, line) in [
      (ReviewProblem.unreachable, 'The review could not be reached just now.'),
      (ReviewProblem.refused, 'This review cannot be written right now.'),
      (ReviewProblem.update, 'Update the app to get your review.'),
      (ReviewProblem.signIn, 'Sign in again to get your review.'),
      (ReviewProblem.paused, 'Reviews are paused for now.'),
    ]) {
      final server = _Server([ReviewNone(problem), const ReviewStanding()]);
      await pump(tester, _facts(), server);
      final again = problem == ReviewProblem.unreachable;
      expect(texts(tester), [line, if (again) 'TRY AGAIN'], reason: line);
      expect(spoken(find.text(line)), findsOneWidget, reason: line);
      if (again) {
        await tap(tester, button('open'));
        expect(server.asked, ['status', 'status']);
        expect(button('ask'), findsOneWidget);
      }
      // A flagged user sees the line too, above the reduced ones.
      c.read(progressReviewProvider.notifier);
      await tester.pumpWidget(const SizedBox());
    }
    final server = _Server([const ReviewNone(ReviewProblem.unreachable)]);
    await pump(tester, _facts(flags: ['minor']), server);
    await tap(tester, button('ask'));
    expect(texts(tester), [
      'The review could not be reached just now.', 'TRY AGAIN', reduced, //
    ]);
    await tap(tester, button('open'));
    expect(button('ask'), findsOneWidget);
  });

  testWidgets('twice the text size on a narrow phone, and what a screen reader '
      'is told', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(
        tester,
        _facts(),
        _Server([
          ReviewStanding(
              period: 'pro_2026-12', review: _doc(period: 'pro_2026-11')),
        ]),
        scale: 2,
        size: const Size(320, 6000));
    expect(tester.takeException(), isNull);
    for (final heading in ['WHAT WENT WELL', 'WHAT A REVIEW READS']) {
      expect(tester.getSemantics(find.text(heading)),
          isSemantics(label: heading, isHeader: true));
    }
    expect(
        tester.getSemantics(find.byKey(const Key('review_part_goal'))),
        isSemantics(label: 'Goal\nREADY'));
    for (final b in tester.widgetList<WardButton>(find.byType(WardButton))) {
      expect(tester.getSize(find.byWidget(b)).height, greaterThanOrEqualTo(48));
    }
    handle.dispose();
  });

  const since = (
    day: '2026-10-05',
    lines: [
      (
        code: 'since_lift',
        text: '{{lift}}: {{before}} at that review, {{now}} now.',
        values: <String, Object?>{
          'lift': _long,
          'before': {'kg': 40, 'reps': 8},
          'now': {'kg': 65, 'reps': 8},
        }
      ),
      (code: 'later', text: '{{x}}', values: <String, Object?>{}),
      (code: 'since_protein_enough', text: 'Now they bring enough.', values: <String, Object?>{}),
    ],
  );

  testWidgets('what changed since an earlier review stands first, under the day '
      'of this one; without a line that can be said there is no card',
      (tester) async {
    Future<void> of(ReviewSince? since) => pump(
        tester,
        _facts(),
        _Server([
          ReviewStanding(
              done: true, review: _doc(period: 'free_lifetime', since: since)),
        ]));
    await of(since);
    expect(texts(tester).take(5), [
      review.first,
      'SINCE YOUR REVIEW OF 5 OCT 2026',
      '$_long: 40 kg × 8 at that review, 65 kg × 8 now.',
      'Now they bring enough.',
      'WHAT WENT WELL',
    ]);
    expect(button('all'), findsNothing);
    for (final none in [null, (day: since.day, lines: [since.lines[1]])]) {
      await of(none);
      expect(texts(tester).take(2), [review.first, 'WHAT WENT WELL']);
      expect(button('since'), findsNothing);
    }
    // What the cards below watched is let go of on a timer.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  group('all reviews', () {
    final jan = (
      at: DateTime.utc(2027, 1, 4, 20), // 5 January in India
      doc: _doc(period: 'pro_2027-01', since: since)
    );
    final dec = (
      at: DateTime.utc(2026, 12, 23, 20),
      doc: _doc(period: 'pro_2026-12', one: true)
    );
    final newer = (at: DateTime.utc(2026, 11, 3), doc: null);
    final list = ReviewList([jan, dec, newer]);
    Finder row(StoredReview r) =>
        find.byKey(Key('review_row_${r.at.toIso8601String()}'));

    Future<_Server> page(WidgetTester tester, List<ReviewAnswer> answers,
        {ReviewInputs? inputs,
        double scale = 1,
        Size size = const Size(390, 4000)}) async {
      final server = _Server(answers);
      await pump(tester, inputs ?? _facts(), server, scale: scale, size: size);
      router.go('/profile/captains-log/progress-review/all');
      server.asked.clear();
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('from the button to a review and back: one open at a time, the '
        'one this app cannot read says so', (tester) async {
      final server = _Server([
        ReviewStanding(
            period: 'pro_2027-01', done: true, review: jan.doc, several: true),
        list,
      ]);
      await pump(tester, _facts(), server);
      await tap(tester, button('all'));
      expect(server.asked, ['status', 'list']);
      const days = ['5 Jan 2027', '24 Dec 2026', '3 Nov 2026'];
      expect(texts(tester), [...days, standing]);
      await tap(tester, row(jan));
      expect(texts(tester).take(3), [
        days[0], 'Written on 24 Dec 2026, from your logs.', //
        'SINCE YOUR REVIEW OF 5 OCT 2026',
      ]);
      expect(find.text(days[1]), findsOneWidget);
      await tap(tester, row(dec));
      expect(button('since'), findsNothing, reason: 'the first one closed');
      expect(button('wins'), findsOneWidget);
      await tap(tester, row(newer));
      expect(texts(tester), [...days, ProgressReviewCopy.unreadable, standing]);
      await tap(tester, row(newer));
      expect(texts(tester), [...days, standing]);
      await tap(tester, find.byKey(const Key('progress_review_list_back')));
      expect(find.byType(ProgressReviewScreen), findsOneWidget);
      expect(find.byType(ProgressReviewListScreen), findsNothing);
      // The next visit asks again.
      await tap(tester, button('all'));
      expect(server.asked.last, 'list');
    });

    testWidgets('the button stands above the parts of the next one too',
        (tester) async {
      await pump(
          tester,
          _facts(),
          _Server([
            ReviewStanding(
                period: 'pro_2027-01', review: dec.doc, several: true),
          ]));
      expect(tester.getTopLeft(button('all')).dy,
          lessThan(tester.getTopLeft(button('ask')).dy));
    });

    testWidgets('a flag takes them away on the next frame, and they do not come '
        'back from the old answer when it goes', (tester) async {
      final server = await page(tester, [list]);
      await tap(tester, row(jan));
      expect(button('since'), findsOneWidget);
      c.read(facts.notifier).set(_facts(flags: ['rapid_loss']));
      await tester.pump();
      expect(texts(tester), [ProgressReviewCopy.listReduced]);
      await tester.pumpAndSettle();
      final before = server.asked.length;
      server.hold = Completer();
      c.read(facts.notifier).set(_facts());
      for (var i = 0; i < 4; i++) {
        await tester.pump();
        expect(row(jan), findsNothing, reason: 'frame $i');
      }
      expect(find.byKey(const Key('review_checking')), findsOneWidget);
      server.hold!.complete();
      await tester.pumpAndSettle();
      expect(row(jan), findsOneWidget);
      expect(server.asked.length, before + 1);
    });

    testWidgets('another account: nothing of the first one', (tester) async {
      final server = await page(tester, [list]);
      await tap(tester, row(jan));
      // Their facts are there the moment the first ones are gone, or later.
      for (final gap in [false, true]) {
        if (gap) {
          c.read(facts.notifier).set(const ReviewInputsWaiting());
          await tester.pump();
          expect(texts(tester), [ProgressReviewCopy.waiting]);
        }
        final before = server.asked.length;
        server.hold = Completer();
        c.read(facts.notifier).set(_facts(owner: 'other $gap'));
        for (var i = 0; i < 4; i++) {
          await tester.pump();
          expect(row(jan), findsNothing);
          expect(button('since'), findsNothing);
        }
        server.hold!.complete();
        await tester.pumpAndSettle();
        expect(server.asked.length, before + 1);
      }
    });

    testWidgets('opened by its address: flagged, without the logs, with a log '
        'that cannot be read, and with nothing stored', (tester) async {
      for (final (inputs, says) in <(ReviewInputs, List<String>)>[
        (_facts(flags: ['minor']), [ProgressReviewCopy.listReduced]),
        (const ReviewInputsWaiting(), [ProgressReviewCopy.waiting]),
        (const ReviewInputsFailed(), [ProgressReviewCopy.failed, 'TRY AGAIN']),
      ]) {
        final server = await page(tester, [list], inputs: inputs);
        expect(texts(tester), says);
        expect(server.asked, isEmpty);
        await tester.pumpWidget(const SizedBox());
      }
      await page(tester, [list], inputs: const ReviewInputsFailed());
      // As the facts do, which are given here.
      c.listen(captainsLogProvider, (_, _) {});
      final built = logBuilds;
      await tap(tester, find.byKey(const Key('review_list_try_again')));
      expect(logBuilds, greaterThan(built));
      await tester.pumpWidget(const SizedBox());
      await page(tester, [const ReviewList([])]);
      expect(texts(tester), ['No review of yours is stored yet.']);
    });

    testWidgets('each way they do not come has its own line; only the lost one '
        'is tried again', (tester) async {
      for (final (answer, line) in <(ReviewAnswer, String)>[
        (const ReviewNone(ReviewProblem.unreachable),
          'Your reviews could not be reached just now.'),
        (const ReviewNone(ReviewProblem.refused),
          'Your reviews cannot be shown right now.'),
        (const ReviewNone(ReviewProblem.update),
          'Update the app to read your reviews.'),
        (const ReviewNone(ReviewProblem.signIn),
          'Sign in again to read your reviews.'),
        (const ReviewNone(ReviewProblem.paused), 'Reviews are paused for now.'),
        (const ReviewStanding(reduced: true),
          'Your stored reviews are not shown right now.'),
      ]) {
        final server = await page(tester, [answer]);
        final again = line.contains('reached');
        expect(texts(tester), [line, if (again) 'TRY AGAIN']);
        if (answer is ReviewNone) {
          expect(spoken(find.text(line)), findsOneWidget, reason: line);
        }
        if (again) {
          server.answers[0] = list;
          server.hold = Completer();
          await tester.tap(find.byKey(const Key('review_list_try_again')));
          await tester.pump();
          expect(find.text(line), findsNothing, reason: 'it is asked again');
          expect(find.byKey(const Key('review_checking')), findsOneWidget);
          server.hold!.complete();
          await tester.pumpAndSettle();
          expect(row(jan), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('twice the text size on a narrow phone, and what a screen reader '
        'is told', (tester) async {
      final handle = tester.ensureSemantics();
      await page(tester, [list], scale: 2, size: const Size(320, 8000));
      Matcher says({required bool open}) => isSemantics(
          label: 'Review of 5 Jan 2027',
          isButton: true,
          hasTapAction: true,
          hasExpandedState: true,
          isExpanded: open);
      expect(tester.getSemantics(row(jan)), says(open: false));
      expect(tester.getSize(row(jan)).height, greaterThanOrEqualTo(48));
      await tap(tester, row(jan));
      expect(tester.takeException(), isNull);
      expect(tester.getSemantics(row(jan)), says(open: true));
      handle.dispose();
    });
  });
}
