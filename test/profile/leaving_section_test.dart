// docs/plans/leaving-the-service.md: the section as drawn, the page behind it,
// and the providers on real boxes.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/profile/providers/leaving_facts_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/providers/progress_review_inputs_provider.dart';
import 'package:icanbefitter/features/profile/screens/delete_account_screen.dart';
import 'package:icanbefitter/features/profile/services/leaving_words.dart';
import 'package:icanbefitter/features/profile/widgets/leaving_section.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

class _Sub extends SubscriptionInfoNotifier {
  _Sub(this.info);
  final SubscriptionInfoData info;
  @override
  SubscriptionInfoData build() => info;
}

const LeavingFacts _petty =
    (rankName: 'Petty Officer', workouts: 64, weeks: 1);

void main() {
  final rig = RealScreenBoot('leaving_');
  rig.install();
  tearDown(() {
    PurchaseMode.debugOverrideForTests = null;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
  });

  Future<List<String>> pumpSection(WidgetTester tester) async {
    final taps = <String>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        leavingFactsProvider.overrideWithValue(_petty),
        leavingBodyTalkProvider.overrideWithValue(true),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LeavingSection(
              onNotifications: () => taps.add('alerts'),
              onDelete: () => taps.add('delete'),
            ),
          ),
        ),
      ),
    ));
    return taps;
  }

  Future<void> pumpDelete(WidgetTester tester, SubscriptionInfoData info,
      LeavingFacts facts) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        subscriptionInfoProvider.overrideWith(() => _Sub(info)),
        leavingFactsProvider.overrideWithValue(facts),
      ],
      child: const MaterialApp(home: DeleteAccountScreen()),
    ));
    await tester.pump();
  }

  final box = find.byKey(const ValueKey('delete-account-pro-loss'));

  testWidgets('Delete account shows while closed; open, both rows lead on',
      (tester) async {
    final taps = await pumpSection(tester);
    expect(find.text('Leaving the service?'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
    expect(find.textContaining('physique'), findsNothing);

    await tester.tap(find.text('Leaving the service?'));
    await tester.pumpAndSettle();
    expect(find.text('Petty Officer, happy with the physique you built?'),
        findsOneWidget);
    await tester.tap(find.text('Too many alerts?'));
    await tester.tap(find.text('Delete account').last);
    expect(taps, ['alerts', 'delete']);
  });

  testWidgets('a workout finished while the section stood open is counted on '
      'the page', (tester) async {
    var workouts = 64;
    int? onThePage;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        leavingFactsProvider.overrideWith((ref) =>
            (rankName: null, workouts: workouts, weeks: null)),
        leavingBodyTalkProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => LeavingSection(
              onNotifications: () {},
              onDelete: () =>
                  onThePage = ref.read(leavingFactsProvider).workouts,
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Leaving the service?'));
    await tester.pumpAndSettle();
    workouts = 65;
    await tester.tap(find.text('Delete account').last);
    expect(onThePage, 65);
  });

  testWidgets('large text on a narrow phone: nothing overflows',
      (tester) async {
    useLargeTextPhone(tester, textScale: 2.0);
    final reports = await collectOverflows(() async {
      await pumpSection(tester);
      await tester.tap(find.text('Leaving the service?'));
      await tester.pumpAndSettle();
    });
    expect(reports, isEmpty);
    expect(textsPastTheEdge(tester), isEmpty);
    final page = await collectOverflows(() => pumpDelete(
        tester,
        SubscriptionInfoData(
            isPro: true, plan: 'yearly', expiresAt: DateTime.utc(2027, 9, 14)),
        _petty));
    expect(page, isEmpty);
    expect(textsPastTheEdge(tester), isEmpty);
  });

  testWidgets('the page names the record, and PRO only to who has it',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.0, width: 400);
    await pumpDelete(tester, const SubscriptionInfoData(), _petty);
    expect(find.textContaining('64  workouts', findRichText: true), findsOneWidget);
    expect(find.textContaining('1  week of service', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('your Petty Officer rank.'), findsOneWidget);
    expect(box, findsNothing);
    expect(find.text('CONTINUE TO DELETE'), findsOneWidget);

    await pumpDelete(
        tester,
        SubscriptionInfoData(
            isPro: true, plan: 'yearly', expiresAt: DateTime.utc(2027, 9, 14)),
        (rankName: null, workouts: 0, weeks: 0));
    expect(box, findsOneWidget);
    expect(find.textContaining('It would run until 14 Sep 2027.'), findsOneWidget);
    expect(find.textContaining('workouts', findRichText: true), findsOneWidget,
        reason: 'the list alone, no line with a zero');
    expect(find.textContaining('and your rank.'), findsOneWidget);
  });

  testWidgets('on real boxes: nothing is said before the record is back',
      (tester) async {
    await rig.boot(tester,
        home: const SizedBox(),
        profile: {
          ...kPlanOnlyState.profile,
          'current_rank_code': 'Lt',
        });
    await tester.runAsync(() => HiveService.instance.userBox
        .put('progress', {'total_workouts_done': 200}));
    final container = ProviderScope.containerOf(
        tester.element(find.byType(SizedBox).first),
        listen: false);
    LeavingFacts facts() {
      container.invalidate(leavingFactsProvider);
      return container.read(leavingFactsProvider);
    }

    HiveUserSession.debugCurrentUidResolverForTests = () => kRealScreenUser;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    expect(facts(), kNoLeavingFacts);
    container.invalidate(reviewFlagsProvider);
    expect(container.read(reviewFlagsProvider), isNull);
    expect(container.read(leavingBodyTalkProvider), isFalse);

    SyncService.instance.debugSetRestoreSettledUserIdForTest(kRealScreenUser);
    expect(facts().rankName, 'Lieutenant');
    expect(facts().workouts, 200);
    container.invalidate(reviewFlagsProvider);
    expect(container.read(reviewFlagsProvider), isNotNull);
  });

  test('body talk only with the flags known and none', () {
    for (final (flags, want) in [
      (null, false),
      (<String>['underweight'], false),
      (<String>['very_low_intake'], false),
      (<String>[], true),
    ]) {
      final c = ProviderContainer(
          overrides: [reviewFlagsProvider.overrideWithValue(flags)]);
      expect(c.read(leavingBodyTalkProvider), want, reason: '$flags');
      c.dispose();
    }
  });
}
