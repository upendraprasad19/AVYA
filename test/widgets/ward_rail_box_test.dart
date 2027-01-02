// OI-720 (diagnose 7a20c5): a box with rounded corners and a rail in a second
// colour. Flutter refuses a corner radius on a border of two colours and reports
// it on EVERY paint of a debug build; WardRailBox draws the rail as a child. The
// callers are drawn here with no error allowed, and no other box in lib/ may
// combine the two again.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/features/profile/models/app_notification.dart';
import 'package:icanbefitter/features/profile/providers/notifications_inbox_provider.dart';
import 'package:icanbefitter/features/profile/screens/notifications_screen.dart';
import 'package:icanbefitter/shared/widgets/streak_warning_banner.dart';
import 'package:icanbefitter/shared/widgets/subscription_expiry_banner.dart';
import 'package:icanbefitter/shared/widgets/wardroom/ward_rail_box.dart';
import '../helpers/large_text.dart';

const _inner = Key('inner');

/// Fill, hairline, rail, rail width and corner of the one box on screen, and that
/// the box draws the first two.
(Color, Color, Color, double, double) _look(WidgetTester tester) {
  final f = find.byType(WardRailBox);
  final b = tester.widget<WardRailBox>(f);
  final d = tester
      .widget<Container>(
          find.descendant(of: f, matching: find.byType(Container)).first)
      .decoration! as BoxDecoration;
  expect((d.color, d.border, d.borderRadius), (
    b.color,
    Border.all(color: b.lineColor),
    BorderRadius.circular(b.radius),
  ));
  return (b.color, b.lineColor, b.railColor, b.railWidth, b.radius);
}

/// The named arguments of the call whose opening bracket is at [open].
Map<String, String> _argsAt(String code, int open) {
  final parts = <String>[];
  var depth = 0, from = open + 1, i = open;
  for (; i < code.length; i++) {
    if ('([{'.contains(code[i])) depth++;
    if (')]}'.contains(code[i]) && --depth == 0) break;
    if (code[i] == ',' && depth == 1) {
      parts.add(code.substring(from, i));
      from = i + 1;
    }
  }
  parts.add(code.substring(from, i));
  return {
    for (final p in parts)
      if (p.contains(':'))
        p.substring(0, p.indexOf(':')).trim():
            p.substring(p.indexOf(':') + 1).trim().replaceAll(RegExp(r'\s+'), ' '),
  };
}

/// The `BoxDecoration`s of [src] that have both a corner radius and a `Border(`
/// whose sides differ in colour. (Flutter also refuses a radius beside a side of
/// width 0; not looked for here, nor is a border held in a variable.) Colours
/// are compared as text; a side that is
/// not written as a `BorderSide(` there counts as a colour of its own text, so
/// two different variables are flagged and one used for every side is not.
List<String> twoColouredRoundedBorders(String src) {
  final code = src.replaceAll(
      RegExp(r'(?<!\S)(?://[^\n]*|/\*[\s\S]*?\*/)'), ''); // no URL
  final out = <String>[];
  for (final m in RegExp(r'\bBoxDecoration\(').allMatches(code)) {
    final box = _argsAt(code, m.end - 1);
    final border = box['border'];
    if (border == null || !box.containsKey('borderRadius')) continue;
    for (final b in RegExp(r'\bBorder(?:Directional|\.symmetric)?\(')
        .allMatches(border)) {
      final colours = <String>{};
      for (final side in _argsAt(border, b.end - 1).values) {
        if (side == 'BorderSide.none') continue;
        final call = RegExp(r'^(?:const )?BorderSide\(').firstMatch(side);
        final args = call == null ? null : _argsAt(side, call.end - 1);
        if (args?['style'] == 'BorderStyle.none') continue;
        colours.add(args == null ? side : args['color'] ?? 'no colour given');
      }
      if (colours.length > 1) out.add('$colours');
    }
  }
  return out;
}

void main() {
  testWidgets('the content stands where the border of old put it; the rail '
      'covers the left edge from top to bottom', (tester) async {
    Future<Rect> innerOf(Widget Function(Widget) box) async {
      await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                  width: 200,
                  child: box(const SizedBox(key: _inner, height: 40))))));
      return tester.getRect(find.byKey(_inner));
    }

    const padding = EdgeInsets.fromLTRB(14, 12, 15, 13);
    for (final rail in [1.0, 2.0, 3.0]) {
      // What the banners had: Flutter insets the child by each side's width.
      final before = await innerOf((child) => Container(
          padding: padding,
          decoration: BoxDecoration(
              border: Border(
                  top: const BorderSide(color: AppColors.bad),
                  right: const BorderSide(color: AppColors.bad),
                  bottom: const BorderSide(color: AppColors.bad),
                  left: BorderSide(color: AppColors.bad, width: rail))),
          child: child));
      final now = await innerOf((child) => WardRailBox(
          padding: padding,
          color: AppColors.card,
          lineColor: AppColors.line2,
          railColor: AppColors.accent,
          railWidth: rail,
          radius: 6,
          child: child));
      expect(now, before, reason: 'rail $rail');
      final strip = find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == AppColors.accent);
      expect(tester.getRect(strip),
          Rect.fromLTWH(0, 0, rail, tester.getSize(find.byType(WardRailBox)).height));
    }
    expect(tester.widget<ClipRRect>(find.byType(ClipRRect)).borderRadius,
        BorderRadius.circular(6));
    // Thinner than the line it lies on: no rail.
    expect(
        () => WardRailBox(
            color: AppColors.card,
            lineColor: AppColors.line2,
            railColor: AppColors.accent,
            railWidth: 0,
            radius: 6,
            child: const SizedBox()),
        throwsAssertionError);
  });

  testWidgets('what is painted: the rail over the line and the fill, the '
      'corners round, a rail without a colour leaves the line as it is',
      (tester) async {
    // The colours at some points of a 60 x 40 box on white, as opaque ARGB.
    Future<List<int>> paint(Color rail, List<(int, int)> points) async {
      final key = GlobalKey();
      await tester.pumpWidget(Center(
          child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                  color: const Color(0xFFFFFFFF),
                  child: SizedBox(
                      width: 60,
                      height: 40,
                      child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: WardRailBox(
                              color: const Color(0xFF000000),
                              lineColor: const Color(0x80FF0000),
                              railColor: rail,
                              railWidth: 2,
                              radius: 6,
                              child: const SizedBox.expand())))))));
      return (await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage();
        final d = (await image.toByteData())!;
        image.dispose();
        return [
          for (final (x, y) in points)
            () {
              final i = (y * 60 + x) * 4;
              return d.getUint8(i) << 16 | d.getUint8(i + 1) << 8 | d.getUint8(i + 2);
            }(),
        ];
      }))!;
    }

    const green = Color(0xFF00FF00);
    final [corner, edge, second, third, right, middle] = await paint(green,
        const [(0, 0), (0, 20), (1, 20), (2, 20), (59, 20), (30, 20)]);
    expect((corner, edge, second, third, middle),
        (0xFFFFFF, 0x00FF00, 0x00FF00, 0x000000, 0x000000));
    final [plainLeft, plainRight] =
        await paint(Colors.transparent, const [(0, 20), (59, 20)]);
    expect((plainLeft, plainRight), (right, right));
  });

  testWidgets('the expiry banner, both kinds, paints without a report',
      (tester) async {
    for (final s in [ExpiryBannerSeverity.expiringSoon, ExpiryBannerSeverity.lapsed]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SubscriptionExpiryBanner(
                  severity: s, daysLeft: 2, onRenew: () {}, onDismiss: () {}))));
      expect(tester.takeException(), isNull, reason: '$s');
      final c = s == ExpiryBannerSeverity.lapsed ? AppColors.bad : AppColors.warn;
      expect(_look(tester), (
        c.withValues(alpha: 0.14),
        c.withValues(alpha: 0.33),
        c,
        3.0,
        AppRadius.sharp,
      ));
    }
  });

  testWidgets('an important notification beside a normal one paints without a '
      'report; only the important one has the gold rail', (tester) async {
    AppNotification n(String id, AppNotificationPriority p,
            {bool read = false}) => AppNotification(
        id: id,
        category: AppNotificationCategory.values.first,
        title: 'title $id',
        body: 'body',
        createdAt: DateTime(2026, 12, 24, 8),
        priority: p,
        read: read);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationsInboxProvider.overrideWith(() => _Two([
              n('a', AppNotificationPriority.gold),
              n('b', AppNotificationPriority.normal),
              n('c', AppNotificationPriority.normal, read: true),
            ])),
      ],
      child: const MaterialApp(home: NotificationsScreen()),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect([
      for (final b in tester.widgetList<WardRailBox>(find.byType(WardRailBox)))
        (b.color, b.lineColor, b.railColor, b.railWidth, b.radius),
    ], [
      (AppColors.card, AppColors.line2, AppColors.accent, 2.0, AppRadius.card),
      for (var i = 0; i < 2; i++)
        (AppColors.card, AppColors.line2, Colors.transparent, 1.0, AppRadius.card),
    ]);
    // One that was read is fainter, the whole box.
    expect([
      for (final id in ['a', 'b', 'c'])
        tester
            .widget<Opacity>(find
                .ancestor(of: find.text('title $id'), matching: find.byType(Opacity))
                .first)
            .opacity,
    ], [1.0, 1.0, 0.6]);
  });

  test('the error line of the onboarding Plan screen, as written (the screen '
      'shows it only after a failed finish)', () {
    final src = File('lib/features/onboarding/screens/plan_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s+'), ' ');
    expect(
        'Widget _errorBanner(String message) { return WardRailBox( '
                'padding: const EdgeInsets.all(12), '
                'color: AppColors.bad.withValues(alpha: 0.12), '
                'lineColor: AppColors.bad.withValues(alpha: 0.33), '
                'railColor: AppColors.bad, radius: AppRadius.sharp, child: Text( '
            .allMatches(src),
        hasLength(1));
  });

  testWidgets('the streak banner has its colours', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StreakWarningBanner(
                streakDays: 5,
                workoutsRemaining: 1,
                freezesAvailable: 0,
                hoursLeft: 3,
                onTrainNow: () {}))));
    expect(tester.takeException(), isNull);
    expect(_look(tester), (
      AppColors.bad.withValues(alpha: 0.14),
      AppColors.bad.withValues(alpha: 0.33),
      AppColors.bad,
      3.0,
      AppRadius.sharp,
    ));
  });

  test('no box in lib/ has rounded corners and a border of two colours', () {
    // The finder finds what it is for: the banner as it was.
    expect(
        twoColouredRoundedBorders('''
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          border: Border(
            top: BorderSide(color: AppColors.bad.withValues(alpha: 0.33)),
            left: BorderSide(color: AppColors.bad, width: 3),
          ),
        ),'''),
        hasLength(1));
    // The same with the width first, with sides held in variables, and with the
    // border behind a condition.
    for (final border in [
      'Border(top: BorderSide(width: 1, color: a), left: BorderSide(width: 3, color: b))',
      'Border(top: hairline, left: rail)',
      'Border(top: hairline, left: BorderSide(color: b))',
      'on ? null : const Border(top: BorderSide(color: a), left: BorderSide(color: b, width: 3))',
      'Border(top: BorderSide(color: a), left: BorderSide(width: 3))',
      'BorderDirectional(top: BorderSide(color: a), start: BorderSide(color: b))',
      'Border.symmetric(vertical: BorderSide(color: a), horizontal: BorderSide(color: b))',
    ]) {
      expect(
          twoColouredRoundedBorders(
              "BoxDecoration(image: DecorationImage(image: NetworkImage('https://x.y/z')), "
              'borderRadius: BorderRadius.circular(2), border: $border)'),
          hasLength(1),
          reason: border);
    }
    // One colour in two widths, or one side alone, is allowed.
    expect(
        twoColouredRoundedBorders('''
        BoxDecoration(
          border: Border(
            top: BorderSide(color: on ? a : b),
            left: BorderSide(color: on ? a : b, width: on ? 3 : 1),
          ),
          borderRadius: BorderRadius.circular(2),
        ), BoxDecoration(borderRadius: r, border: Border(top: s, left: s, right: BorderSide.none)),
        BoxDecoration(border: const Border(left: BorderSide(color: a, width: 2)), borderRadius: r),
        BoxDecoration(borderRadius: r, border: Border(top: BorderSide(color: a),
            left: BorderSide(color: b, style: BorderStyle.none))),
        /* BoxDecoration(borderRadius: r, border: Border(top: BorderSide(color: a),
            left: BorderSide(color: b))) */'''),
        isEmpty);
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final b in twoColouredRoundedBorders(f.readAsStringSync())) {
        found.add('${f.path}: $b');
      }
    }
    expect(found, isEmpty, reason: 'use WardRailBox');
  });

  testWidgets(
      'large text on a 320-wide phone: the notification filter chips stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    AppNotification n(String id, AppNotificationPriority p) => AppNotification(
        id: id,
        category: AppNotificationCategory.values.first,
        title: 'title $id',
        body: 'body',
        createdAt: DateTime(2026, 12, 24, 8),
        priority: p,
        read: false);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          notificationsInboxProvider.overrideWith(() => _Two([
                n('a', AppNotificationPriority.gold),
                n('b', AppNotificationPriority.normal),
              ])),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ));
      await tester.pump();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(find.textContaining('ALL \u00B7 2'), findsOneWidget);
    for (final e in find.byType(GestureDetector).evaluate()) {
      final r = tester.getRect(find.byElementPredicate((x) => x == e));
      expect(r.right, lessThanOrEqualTo(320.5));
    }
    expect(textsPastTheEdge(tester), isEmpty);
  });
}

class _Two extends NotificationInboxNotifier {
  _Two(this._items);
  final List<AppNotification> _items;
  @override
  List<AppNotification> build() => _items;
}
