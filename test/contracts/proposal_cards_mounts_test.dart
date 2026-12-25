// Where the suggestion cards stand (AS3a, for everyone since
// docs/plans/flip-suggestions.md). No test mounts all of Home: its line is held
// by a source pin, the Captain's Log screen is pumped with a provider observer.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/widgets/proposal_card.dart';

import '../helpers/hive_test_setup.dart';

final class _Created extends ProviderObserver {
  final List<ProviderBase<Object?>> providers = [];
  @override
  void didAddProvider(ProviderObserverContext context, Object? value) =>
      providers.add(context.provider);
  bool saw(ProviderBase<Object?> p) => providers.contains(p);
}

class _Week extends CalendarWeekNotifier {
  @override
  List<CalendarDayData> build() => <CalendarDayData>[];
}

String _src(String p) => File(p).readAsStringSync();

List<String> _libFilesContaining(String needle) => [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && f.readAsStringSync().contains(needle))
          f.path,
    ]..sort();

void main() {
  // First on purpose: every font of the screen and the card is drawn before
  // the Hive helper mocks path_provider.
  testWidgets('the fonts of the screen and the card', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [captainsLogProvider.overrideWith((ref) => null)],
      child: MaterialApp(
        home: Column(children: [
          const Expanded(child: CaptainsLogScreen()),
          Material(
            child: ProposalCard(
                proposal: const Proposal(
                    code: ProposalCode.fixture,
                    key: 'k',
                    reason: 'r',
                    fullChange: 'f'),
                onDecide: (_, _, _, {variant}) => true),
          ),
        ]),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const Key('proposal_not_now')));
    await tester.pumpAndSettle();
  });

  group('on real Hive', () {
    late Directory tmp;
    setUp(() async {
      tmp = await setUpHiveForTests();
    });
    tearDown(() => tearDownHiveForTests(tmp));

    Future<_Created> pumpLog(WidgetTester tester, {bool open = true}) async {
      final seen = _Created();
      await tester.pumpWidget(ProviderScope(
        observers: [seen],
        overrides: [
          captainsLogProvider.overrideWith((ref) => const CaptainsLog([])),
          calendarWeekProvider.overrideWith(_Week.new),
          if (open)
            proposalCandidatesProvider.overrideWith((_) => const [
                  Proposal(
                      code: ProposalCode.fixture,
                      key: 'k',
                      reason: 'r',
                      fullChange: 'f'),
                ]),
        ],
        child: const MaterialApp(home: CaptainsLogScreen()),
      ));
      await tester.pump();
      return seen;
    }

    testWidgets('nothing learned: no suggestion, in a debug build either',
        (tester) async {
      final seen = await pumpLog(tester, open: false);
      expect(seen.saw(proposalsProvider), isTrue);
      expect(find.text('SUGGESTION'), findsNothing);
    });

    testWidgets('the log screen draws the open ones', (tester) async {
      final seen = await pumpLog(tester);
      expect(seen.saw(proposalsProvider), isTrue);
      expect(seen.saw(stoppedProposalsProvider), isTrue);
      expect(find.text('SUGGESTION'), findsOneWidget);
    });
  });

  test('the retired switches are named nowhere in lib', () {
    for (final gone in [
      'enable_proposals', 'enable_learned_diet_plan', //
      'enable_learned_volume_step', 'ProposalsFlag', 'LearnedDietPlanFlag',
    ]) {
      expect(_libFilesContaining(gone), isEmpty, reason: gone);
    }
  });

  test('four mounts; Home below the quick actions', () {
    expect(_libFilesContaining('ProposalCards('), [
      'lib/features/ai_coach/widgets/coach_reply_suggestion.dart',
      'lib/features/home/screens/home_screen.dart',
      'lib/features/profile/screens/captains_log_screen.dart',
      'lib/features/profile/widgets/progress_review/review_cards.dart',
      'lib/features/profile/widgets/proposal_cards.dart',
    ]);
    // AS6e-3a: under a review that stays, and nowhere else.
    expect(_libFilesContaining('ReviewCards('), [
      'lib/features/profile/screens/progress_review_screen.dart',
      'lib/features/profile/widgets/progress_review/review_cards.dart',
    ]);
    expect(
        RegExp(r'if \(view\.stage == ReviewStage\.done\)'
                r'\s*const ReviewCards\(')
            .allMatches(
                _src('lib/features/profile/screens/progress_review_screen.dart'))
            .length,
        1);
    final home = _src('lib/features/home/screens/home_screen.dart');
    expect(
        RegExp(r'_buildQuickActions\(context\),\s*const SizedBox\(height: 10\),'
                r'\s*(?://[^\n]*\n\s*)*'
                r'const ProposalCards\(\s*limit: 1,[^;]*?\),\s*'
                r'const ProfileNudgeCard\(\),')
            .allMatches(home)
            .length,
        1);
    expect('ProposalCards('.allMatches(home).length, 1);
    expect(home, contains('oneADay: true'));
    // AS6b-1b: under a coach reply; drawn in coach_reply_suggestion_test.dart.
    expect(
        RegExp(r'\{\s*'
                r'final shown = ref\.watch\(coachShownSuggestionProvider\);\s*'
                r'if \(shown == null \|\| shown\.replyKey != replyKey\) return bubble;'
                r'\s*return Column\(\s*crossAxisAlignment: [\w.]+,\s*'
                r'children: \[\s*bubble,\s*ProposalCards\(\s*limit: 1,')
            .allMatches(
                _src('lib/features/ai_coach/widgets/coach_reply_suggestion.dart'))
            .length,
        1);
    final log = _src('lib/features/profile/screens/captains_log_screen.dart');
    expect(
        RegExp(r'\n            const ProposalCards\(limit: 3\),')
            .allMatches(log)
            .length,
        1);
    expect('ProposalCards('.allMatches(log).length, 1);
    // AS3b-2: the stopped ones, last on the same screen.
    expect(_libFilesContaining('StoppedProposals('), [
      'lib/features/profile/screens/captains_log_screen.dart',
      'lib/features/profile/widgets/stopped_proposals.dart',
    ]);
    expect(
        RegExp(r'\n            const StoppedProposals\(\),\s*\],')
            .allMatches(log)
            .length,
        1);
  });

  test('no rule raises the code of the tests, in a debug build either', () {
    // Where the code is refused, named and let through; a rule is none of them.
    expect(_libFilesContaining('ProposalCode.fixture'), [
      'lib/features/profile/services/proposal_catalogue.dart',
      'lib/features/profile/services/proposal_decision_store.dart',
      'lib/features/profile/services/proposal_name.dart',
    ]);
    expect(
        'ProposalCode.fixture'
            .allMatches(
                _src('lib/features/profile/services/proposal_catalogue.dart'))
            .length,
        2);
  });
}
