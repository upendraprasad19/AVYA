// AS3a: `enable_proposals` OFF changes nothing (plan
// docs/plans/athlete-state-as3a-proposals.md, D6 and D7). No test mounts all
// of Home: its line is held by a source pin, the Captain's Log screen is
// pumped with a provider observer.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/providers/proposals_provider.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_flag.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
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
      await CaptainsLogFlag.debugSet(true);
    });
    tearDown(() => tearDownHiveForTests(tmp));

    Future<_Created> pumpLog(WidgetTester tester) async {
      final seen = _Created();
      await tester.pumpWidget(ProviderScope(
        observers: [seen],
        overrides: [
          captainsLogProvider.overrideWith((ref) => const CaptainsLog([])),
          calendarWeekProvider.overrideWith(_Week.new),
        ],
        child: const MaterialApp(home: CaptainsLogScreen()),
      ));
      await tester.pump();
      return seen;
    }

    testWidgets('OFF: the log screen creates neither provider and draws no '
        'card; ON (the control): both, and the debug fixture', (tester) async {
      final off = await pumpLog(tester);
      expect(off.saw(proposalsProvider), isFalse);
      expect(off.saw(proposalDecisionsProvider), isFalse);
      expect(off.saw(stoppedProposalsProvider), isFalse);
      expect(off.saw(proposalCandidatesProvider), isFalse);
      expect(find.text('SUGGESTION'), findsNothing);

      await tester.runAsync(() => ProposalsFlag.debugSet(true));
      await tester.pumpWidget(const SizedBox());
      final on = await pumpLog(tester);
      expect(on.saw(proposalsProvider), isTrue);
      expect(on.saw(proposalDecisionsProvider), isTrue);
      expect(on.saw(stoppedProposalsProvider), isTrue);
      expect(on.saw(proposalCandidatesProvider), isTrue);
      expect(find.text('SUGGESTION'), findsOneWidget);
    });

    test('ON only for a stored true, and only with the Captain\'s Log ON',
        () async {
      final box = HiveService.instance.configBox;
      expect(ProposalsFlag.enabled, isFalse, reason: 'absent');
      for (final v in [false, 'true', 1, null]) {
        await box.put(kProposalsFlag, v);
        expect(ProposalsFlag.enabled, isFalse, reason: '$v');
      }
      await ProposalsFlag.debugSet(true);
      expect(box.get(kProposalsFlag), true);
      expect(ProposalsFlag.enabled, isTrue);
      await CaptainsLogFlag.debugSet(false);
      expect(ProposalsFlag.enabled, isFalse, reason: 'needs the log');
      await CaptainsLogFlag.debugSet(true);
      await ProposalsFlag.debugSet(false);
      expect(box.containsKey(kProposalsFlag), isFalse);
      expect(ProposalsFlag.enabled, isFalse);
    });

    test('stored: the switch alone, whatever the Captain\'s Log says (the dev '
        'panel clears it by this)', () async {
      final box = HiveService.instance.configBox;
      expect(ProposalsFlag.stored, isFalse, reason: 'absent');
      for (final v in [false, 'true', 1, null]) {
        await box.put(kProposalsFlag, v);
        expect(ProposalsFlag.stored, isFalse, reason: '$v');
      }
      await CaptainsLogFlag.debugSet(false);
      await ProposalsFlag.debugSet(true);
      expect(ProposalsFlag.stored, isTrue, reason: 'log OFF, key stored');
      expect(ProposalsFlag.enabled, isFalse);
      await CaptainsLogFlag.debugSet(true);
      expect(ProposalsFlag.stored, isTrue);
      expect(ProposalsFlag.enabled, isTrue);
      await ProposalsFlag.debugSet(false);
      expect(ProposalsFlag.stored, isFalse);
    });
  });

  test('without Hive it reads OFF', () {
    expect(ProposalsFlag.enabled, isFalse);
    expect(ProposalsFlag.stored, isFalse);
  });

  test('the key is named by one lib file; the dev panel is the only writer',
      () {
    expect(kProposalsFlag, 'enable_proposals');
    expect(_libFilesContaining("'enable_proposals'"),
        ['lib/features/profile/services/proposals_flag.dart']);
    expect(_libFilesContaining('ProposalsFlag.debugSet('),
        ['lib/features/dev/dev_panel_screen.dart']);
  });

  test('four mounts, each behind the flag; Home below the quick actions', () {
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
        RegExp(r'if \(view\.stage == ReviewStage\.done && ProposalsFlag\.enabled\)'
                r'\s*const ReviewCards\(')
            .allMatches(
                _src('lib/features/profile/screens/progress_review_screen.dart'))
            .length,
        1);
    final home = _src('lib/features/home/screens/home_screen.dart');
    expect(
        RegExp(r'_buildQuickActions\(context\),\s*const SizedBox\(height: 10\),'
                r'\s*(?://[^\n]*\n\s*)*if \(ProposalsFlag\.enabled\)\s*'
                r'const ProposalCards\(\s*limit: 1,[^;]*?\),\s*'
                r'const ProfileNudgeCard\(\),')
            .allMatches(home)
            .length,
        1);
    expect('ProposalCards('.allMatches(home).length, 1);
    // AS6b-1b: under a coach reply; drawn in coach_reply_suggestion_test.dart.
    expect(
        RegExp(r'\{\s*if \(!ProposalsFlag\.enabled\) return bubble;\s*'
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
        RegExp(r'if \(ProposalsFlag\.enabled\) const ProposalCards\(limit: 3\),')
            .allMatches(log)
            .length,
        1);
    expect('ProposalCards('.allMatches(log).length, 1);
    // AS3b-2: the stopped ones, last on the same screen, behind the same flag.
    expect(_libFilesContaining('StoppedProposals('), [
      'lib/features/profile/screens/captains_log_screen.dart',
      'lib/features/profile/widgets/stopped_proposals.dart',
    ]);
    expect(
        RegExp(r'if \(ProposalsFlag\.enabled\) const StoppedProposals\(\),\s*\],')
            .allMatches(log)
            .length,
        1);
  });

  test('the fixture is raised only in a debug build', () {
    final p = _src('lib/features/profile/providers/proposals_provider.dart');
    expect(RegExp(r'fixtureProposals\(\s*debug: kDebugMode,').allMatches(p).length,
        1);
  });
}
