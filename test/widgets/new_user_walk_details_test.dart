// Small things a new user meets on the way through every screen (walk of
// 2026-12-26). Each was seen on the running app.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/referral_copy.dart';
import 'package:icanbefitter/core/theme/app_theme.dart';
import 'package:icanbefitter/core/theme/bare_input_decoration.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/hydration_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/log_food_sheet.dart';
import 'package:icanbefitter/features/onboarding/screens/stats_screen.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/invite_friends_sheet.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';
import 'package:icanbefitter/features/profile/widgets/section_header.dart';
import 'package:icanbefitter/shared/widgets/sheet_handle.dart';

class _Water extends WaterIntakeNotifier {
  @override
  int build() => 0;
}

class _Urine extends UrineColorNotifier {
  @override
  int build() => -1;
}

class _Biometric extends BiometricNotifier {
  @override
  BiometricData build() => const BiometricData();
}

Iterable<File> _dart(String root) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

void main() {
  group('fields in a box of their own', () {
    testWidgets('draw no second frame under the app\'s theme', (tester) async {
      Future<InputDecoration> resolved(InputDecoration d) async {
        await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.dark,
          home: Scaffold(body: TextField(decoration: d)),
        ));
        return tester
            .widget<InputDecorator>(find.byType(InputDecorator))
            .decoration;
      }

      final before =
          await resolved(const InputDecoration(border: InputBorder.none));
      expect(before.enabledBorder, isA<OutlineInputBorder>(),
          reason: 'why `border` alone is not enough');
      final bare = await resolved(const InputDecoration().bare);
      for (final b in [
        bare.border,
        bare.enabledBorder,
        bare.focusedBorder,
        bare.disabledBorder,
        bare.errorBorder,
        bare.focusedErrorBorder,
      ]) {
        expect(b, InputBorder.none);
      }
      expect(bare.filled, isFalse);
    });

    test('all of them say so with .bare', () {
      final hits = [
        for (final f in _dart('lib'))
          if (!f.path.endsWith('bare_input_decoration.dart') &&
              RegExp(r'\bborder: InputBorder\.none')
                  .hasMatch(f.readAsStringSync()))
            f.path,
      ];
      expect(hits, isEmpty);
    });
  });

  testWidgets('a plain snackbar is a card of the app', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(body: SizedBox(key: Key('page')))));
    ScaffoldMessenger.of(tester.element(find.byKey(const Key('page'))))
        .showSnackBar(const SnackBar(content: Text('hello')));
    await tester.pumpAndSettle();
    final material = tester.widget<Material>(find
        .ancestor(of: find.text('hello'), matching: find.byType(Material))
        .first);
    expect(material.color, AppColors.card);
    expect(
        DefaultTextStyle.of(tester.element(find.text('hello'))).style.color,
        AppColors.textPrimary);
  });

  testWidgets('a hint without a colour is dimmer than what is typed',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
            body: TextField(decoration: InputDecoration(hintText: 'hint')))));
    expect(tester.widget<Text>(find.text('hint')).style!.color,
        AppColors.textDim);
  });

  test('the Template Builder moves a card by the long press everywhere (source)',
      () {
    final src = File('lib/features/train/screens/template_builder_screen.dart')
        .readAsStringSync();
    expect(src, contains('buildDefaultDragHandles: false,'));
    expect(src, contains('return ReorderableDelayedDragStartListener('));
  });

  group('the bar on top of a sheet stands in the middle', () {
    Future<void> check(WidgetTester tester, Widget sheet, String title) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          waterIntakeProvider.overrideWith(_Water.new),
          urineColorProvider.overrideWith(_Urine.new),
          waterTargetProvider.overrideWithValue(3000),
        ],
        child: MaterialApp(home: Scaffold(body: sheet)),
      ));
      final middle = tester.getCenter(find.byType(Scaffold)).dx;
      final bar = find.descendant(
          of: find.byType(SheetHandle), matching: find.byType(DecoratedBox));
      expect(tester.getCenter(bar).dx, middle);
      expect(tester.getSize(bar), const Size(36, 4));
      expect(tester.getCenter(find.text(title)).dx, closeTo(middle, 0.5));
      expect(tester.getBottomLeft(bar).dy,
          lessThan(tester.getTopLeft(find.text(title)).dy));
    }

    testWidgets('log food', (tester) => check(tester,
        const LogFoodSheet(initial: LogFoodMode.ai), 'LOG FOOD'));
    testWidgets('log hydration',
        (tester) => check(tester, const HydrationSheet(), 'LOG HYDRATION'));
  });

  Future<void> openHealth(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [biometricProvider.overrideWith(_Biometric.new)],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHealthSyncSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the health sheet is as tall as its card', (tester) async {
    await openHealth(tester);
    final sheet = tester.getSize(find.byType(BottomSheet));
    final card = tester.getSize(find.byType(BiometricSyncCard));
    expect(sheet.height, lessThan(card.height + 104),
        reason: 'as tall as its card, not as the screen');
    expect(sheet.height, lessThan(600), reason: 'the page is 600 high');
  });

  testWidgets('with doubled text on a small phone the health sheet scrolls', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openHealth(tester);
    expect(tester.takeException(), isNull);
    final card = find.byType(BiometricSyncCard);
    final before = tester.getTopLeft(card).dy;
    await tester.drag(find.text('HEALTH CONNECT'), const Offset(0, -200));
    await tester.pump();
    expect(tester.getTopLeft(card).dy, lessThan(before));
  });

  test('a code of seven days made this second has seven left', () {
    expect(inviteDaysLeft(const Duration(days: 7) - const Duration(seconds: 1)),
        7);
    expect(inviteDaysLeft(const Duration(days: 7)), 7);
    // A phone whose clock is a minute behind the server's.
    expect(inviteDaysLeft(const Duration(days: 7, minutes: 1)), 7);
    expect(File('lib/features/profile/screens/invite_friends_sheet.dart').readAsStringSync(),
        contains('return inviteDaysLeft(_expiresAt!.difference(DateTime.now()));'));
    expect(inviteDaysLeft(const Duration(days: 6)), 6);
    expect(inviteDaysLeft(const Duration(hours: 1)), 1);
    expect(inviteDaysLeft(Duration.zero), 0);
    expect(inviteDaysLeft(const Duration(days: -3)), 0);
  });

  testWidgets('a section label starts where its card starts', (tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SectionHeader('Reports'))));
    expect(tester.getTopLeft(find.text('REPORTS')).dx, AppSpacing.gutter);
  });

  testWidgets('the stats step holds CONTINUE at the bottom, with the keyboard up too',
      (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: StatsScreen(goal: 'lose_fat'))));
    final next = find.textContaining('CONTINUE');
    expect(tester.getCenter(next).dy, greaterThan(780));
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(next).dy, lessThan(520));
    expect(tester.takeException(), isNull);
  });

  test('words that were wrong, and what stands there now', () {
    // file: (gone, there)
    const words = <String, (String, String)>{
      'lib/features/onboarding/screens/mission_brief_screen.dart': (
        'The one who can →',
        'The one who can is you.'
      ),
      'lib/shared/widgets/pwa_install/pwa_install_banner.dart': (
        'Install ICANBEFITTER',
        'Install AVYA'
      ),
      'lib/features/onboarding/screens/stats_screen.dart': (
        'Scan later from Profile',
        'add it later in Edit Profile'
      ),
      'lib/features/profile/screens/apply_referral_sheet.dart': (
        "We'll apply this within",
        'An invite code works in your first 7 days.'
      ),
      'lib/features/profile/screens/profile/profile_content.dart': (
        'Both get 7 days PRO free',
        'ReferralCopy.inviteRowSubtitle'
      ),
      'lib/features/profile/screens/profile/privacy_dialog.dart': (
        'Health Connect: Steps & sleep',
        'Health Connect: Steps, sleep & weight'
      ),
      'lib/features/train/screens/active_workout/header.dart': (
        '}KG VOLUME',
        '} KG VOLUME'
      ),
    };
    words.forEach((path, pair) {
      final src = File(path).readAsStringSync();
      expect(src.contains(pair.$1), isFalse, reason: '$path: ${pair.$1}');
      expect(src.contains(pair.$2), isTrue, reason: '$path: ${pair.$2}');
    });
    expect(ReferralCopy.inviteDescription, contains('get 7 days of PRO'));
    expect(ReferralCopy.inviteRowSubtitle, contains('7 days of PRO free'));
  });
}
