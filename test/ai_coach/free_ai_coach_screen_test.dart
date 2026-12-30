// The coach tab and the Reports screen, whole, before and after the free weeks of AI
// (docs/plans/2026-12-30-free-ai-screens.md). One boot per file (test/helpers/real_screen_boot.dart).
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_ended_bar.dart';
import 'package:icanbefitter/features/ai_coach/widgets/measurement_chip_slot.dart';
import 'package:icanbefitter/features/ai_coach/widgets/prompt_chip.dart';
import 'package:icanbefitter/features/profile/screens/reports_screen.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

class _Both extends StatefulWidget {
  const _Both();
  @override
  State<_Both> createState() => _BothState();
}

class _BothState extends State<_Both> {
  bool coach = true;
  @override
  Widget build(BuildContext context) =>
      coach ? const AiCoachScreen() : const ReportsScreen();
}

void main() {
  final rig = RealScreenBoot('free_ai_coach_');
  rig.install();
  tearDown(() {
    PurchaseMode.debugOverrideForTests = null;
    FreeAiWindow.instance.reset();
  });

  testWidgets('the thread stays, the composer gives way to one offer; Reports '
      'promises no free report', (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await rig.boot(tester,
          home: const _Both(),
          profile: kPlanOnlyState.profile,
          size: const Size(360, 640));
      await tester.runAsync(() async {
        await HiveService.instance.coachBox.put('coach_1763000000000', {
          'id': 'coach_1763000000000',
          'user_message': 'my old question',
          'ai_response': '',
          'failed': true,
          'model_used': 'gemini',
          'mode': 'quick',
          'created_at': '2025-11-13T02:13:20.000Z',
        });
      });

      Future<void> endAt(DateTime? at) async {
        await tester.runAsync(() => at == null
            ? MigratedKey.delete(FreeAiWindow.endsAtKey)
            : MigratedKey.write(FreeAiWindow.endsAtKey, at.toIso8601String()));
        FreeAiWindow.instance.revision.value++;
        await rig.settle(tester);
      }

      // Every offer asks the server for the date again: the way back when the
      // stop is switched off.
      var asked = 0;
      FreeAiWindow.signedIn = () => HiveUserSession.currentOwnerFullId;
      FreeAiWindow.ask = () async {
        asked++;
        throw StateError('offline'); // a stored answer would write to disk here
      };

      Future<void> offered() async {
        expect(asked, 1);
        asked = 0;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(PaywallSheet), findsOneWidget);
        expect(find.text(PurchaseCopy.freeAiEnded), findsOneWidget);
        Navigator.of(tester.element(find.byType(PaywallSheet))).pop();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(find.byType(PaywallSheet), findsNothing);
      }

      expect(find.textContaining('MSGS TODAY'), findsOneWidget);
      expect(find.byType(CoachComposer), findsOneWidget);
      expect(find.byType(PromptChip), findsWidgets);
      expect(find.byType(MeasurementChipSlot), findsOneWidget);
      expect(find.byType(CoachEndedBar), findsNothing);

      await endAt(DateTime.utc(2020));
      expect(find.byType(CoachComposer), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('MSGS TODAY'), findsNothing);
      expect(find.byType(PromptChip), findsNothing);
      expect(find.byType(MeasurementChipSlot), findsNothing);
      expect(find.text(PurchaseCopy.freeAiEndedChat), findsOneWidget);
      await tester.tap(find.text(PurchaseCopy.playBuyButton));
      await offered();

      // The old message that never got its answer: Retry offers, sends nothing.
      tester.view.physicalSize = const Size(360, 3000);
      ProviderScope.containerOf(tester.element(find.byType(AiCoachScreen)))
          .read(chatHistoryProvider.notifier)
          .refreshFromHive();
      await rig.settle(tester);
      expect(find.text('my old question', findRichText: true), findsOneWidget);
      await tester.tap(find.text('RETRY'));
      await offered();
      expect(
          (HiveService.instance.coachBox.get('coach_1763000000000')
              as Map)['failed'],
          isTrue,
          reason: 'a retry would have made it pending');

      // The date is taken back (the switch is off again): as before.
      await endAt(null);
      expect(find.byType(CoachComposer), findsOneWidget);

      tester.view.physicalSize = const Size(360, 5000);
      tester.state<_BothState>(find.byType(_Both))
        ..coach = false
        // ignore: invalid_use_of_protected_member
        ..setState(() {});
      await rig.settle(tester);
      expect(find.text(WardroomCopy.reportFirstFreeLine, skipOffstage: false),
          findsOneWidget);
      await endAt(DateTime.utc(2020));
      expect(find.text(WardroomCopy.reportFirstFreeLine, skipOffstage: false),
          findsNothing);
      await tester.tap(find.text('Generate Report'));
      await offered();
    });
    final mine = reportsIn(reports, ['coach_ended_bar.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
  });

  test('two doors no test can open: a send that was under way, the body photo (source)', () {
    String src(String p) => File(p).readAsStringSync();
    expect(
        src('lib/features/ai_coach/screens/ai_coach/screen.dart'),
        contains('    if (text.trim().isEmpty) return;\n'
            '    if (!aiOpenOrOffer(context, ref)) return;\n'));
    final edit = src('lib/features/profile/screens/edit_profile_screen.dart');
    final door = edit.indexOf('Future<void> _offerFreeBfAssessment() async {\n'
        '    if (!mounted || !aiOpenOrOffer(context, ref)) return;\n');
    expect(door, greaterThan(0), reason: 'before "you have used it"');
  });

  testWidgets('a build that sells nothing says so', (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.none;
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CoachEndedBar())));
    expect(find.text(PurchaseCopy.seeWhatProIncludes.toUpperCase()).evaluate().length +
        find.text(PurchaseCopy.seeWhatProIncludes).evaluate().length, 1);
    expect(find.text(PurchaseCopy.playBuyButton), findsNothing);
  });
}
