// OI-715: the ACHIEVEMENTS header, an unlocked badge tile (name, date line) and
// "n more to unlock" with large system text on a 320-wide phone.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/profile/widgets/badges_grid.dart';
import 'package:icanbefitter/features/profile/widgets/slim_achievements_card.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

void main() {
  late Directory dir;

  testWidgets('typography warmup: GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          for (final w in FontWeight.values)
            Text('a', style: AppTypography.monoXs.copyWith(fontWeight: w)),
          Text('b', style: AppTypography.bodySm),
          Text('d', style: AppTypography.h2),
          for (final w in FontWeight.values)
            Text('c', style: AppTypography.bodySm.copyWith(fontWeight: w)),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
  });

  group('badges', () {
  setUp(() async {
    dir = await setUpHiveForTests();
  });

  testWidgets(
      'large text on a 320-wide phone: the achievements header and a badge tile stay inside the screen (scale 1.3)',
      (tester) async {
    await tester.runAsync(() => HiveService.instance.configBox.put(
        'unlockedBadges', <String, String>{
      'firstWorkout': DateTime(2026, 12, 24, 9).toIso8601String(),
      'workouts10': DateTime(2026, 12, 24, 9).toIso8601String(),
      'firstPr': DateTime(2026, 12, 24, 9).toIso8601String(),
    }));
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: BadgesGrid())),
      ));
      await tester.pump();
    });
    final mine = reportsIn(reports, ['badges_grid.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    for (final w in ['ACHIEVEMENTS']) {
      expect(find.text(w), findsOneWidget, reason: '$w is still there');
      expect(tester.getBottomRight(find.text(w)).dx, lessThanOrEqualTo(320));
    }
    final count = find.textContaining(RegExp(r'^\d+ / \d+$'));
    expect(count, findsOneWidget);
    expect(tester.getBottomRight(count).dx, lessThanOrEqualTo(320));
    final more = find.textContaining('more to unlock');
    expect(more, findsOneWidget);
    expect(tester.getBottomRight(more).dx, lessThanOrEqualTo(320));
    // every unlocked tile: the date line and the name end inside their tile
    final dates = find.text('24/12/2026');
    expect(dates, findsWidgets, reason: 'the dates are still there');
    for (var i = 0; i < dates.evaluate().length; i++) {
      final tile = tester.getRect(find
          .ancestor(of: dates.at(i), matching: find.byType(GestureDetector))
          .first);
      final d = tester.getRect(dates.at(i));
      expect(d.right, lessThanOrEqualTo(tile.right + 0.5), reason: 'date $i');
      expect(d.bottom, lessThanOrEqualTo(tile.bottom + 0.5), reason: 'date $i');
    }
    expect(textsPastTheEdge(tester), isEmpty);

    // Profile's slim card: a badge's picture stays inside its 28 x 28 tile at
    // the largest size, and the badges stand under the count.
    useLargeTextPhone(tester, textScale: 2.0);
    final slim = await collectOverflows(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: SlimAchievementsCard())),
      ));
      await tester.pump();
    });
    expect(slim, isEmpty, reason: slim.join('\n'));
    final pictures = find.descendant(
        of: find.byType(Opacity), matching: find.byType(Text));
    expect(pictures, findsNWidgets(3));
    for (var i = 0; i < 3; i++) {
      final tile = tester.getRect(
          find.ancestor(of: pictures.at(i), matching: find.byType(Container)).first);
      expect(tile.size, const Size(28, 28));
      final picture = tester.getRect(pictures.at(i));
      expect(tile.inflate(0.01).contains(picture.topLeft), isTrue, reason: '$picture in $tile');
      expect(tile.inflate(0.01).contains(picture.bottomRight), isTrue, reason: '$picture in $tile');
      expect(tile.top, greaterThanOrEqualTo(tester.getRect(find.text('BADGES')).bottom));
    }
    await tester.pumpWidget(const SizedBox());
    // The Hive writes the badge check started in the fake-async zone finish
    // only while this loop pumps; an unpumped Hive.close() waits for them
    // forever (the RealScreenBoot recipe).
    var closed = false;
    unawaited(tearDownHiveForTests(dir).whenComplete(() => closed = true));
    for (var i = 0; !closed && i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(closed, isTrue);
  });
  });
}
