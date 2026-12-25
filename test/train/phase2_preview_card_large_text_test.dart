// OI-715: the Phase 2 preview card with large system text on a 320-wide phone:
// with little room the blurred exercises go under the day's name; at the normal
// size they stay beside it.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/train/widgets/phase2_preview_card.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

void main() {
  testWidgets('typography warmup: GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            for (final w in FontWeight.values) ...[
              Text('a', style: AppTypography.mono.copyWith(fontWeight: w)),
              Text('b', style: AppTypography.monoXs.copyWith(fontWeight: w)),
              Text('c', style: AppTypography.h3.copyWith(fontWeight: w)),
              Text('d', style: AppTypography.bodySm.copyWith(fontWeight: w)),
            ],
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
  });

  Future<List<String>> pumpCard(WidgetTester tester) async {
    return collectOverflows(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: Phase2PreviewCard())),
      ));
      await tester.pump();
    });
  }

  Future<void> close(WidgetTester tester, Directory dir) async {
    await tester.pumpWidget(const SizedBox());
    var closed = false;
    unawaited(tearDownHiveForTests(dir).whenComplete(() => closed = true));
    for (var i = 0; !closed && i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(closed, isTrue);
  }

  testWidgets(
      'large text on a 320-wide phone: a Phase 2 preview day name stays inside the screen, the blurred line under it (scale 1.3)',
      (tester) async {
    final dir = (await tester.runAsync(setUpHiveForTests))!;
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await pumpCard(tester);
    final mine = reportsIn(reports, ['phase2_preview_card.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final names = find.textContaining(RegExp(r'^Day \d+: '));
    expect(names, findsWidgets, reason: 'the day names are still there');
    for (var i = 0; i < names.evaluate().length; i++) {
      expect(tester.getBottomRight(names.at(i)).dx, lessThanOrEqualTo(320));
    }
    // each day's blurred line starts BELOW its name (the tight layout)
    final teaser = find.byType(ImageFiltered);
    expect(teaser, findsWidgets);
    for (var i = 0; i < teaser.evaluate().length; i++) {
      expect(tester.getTopLeft(teaser.at(i)).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(names.at(i)).dy - 0.5),
          reason: 'day ${i + 1}: the blurred line is under the name');
      expect(tester.getBottomRight(teaser.at(i)).dx, lessThanOrEqualTo(320));
    }
    await close(tester, dir);
  });

  testWidgets(
      'at the normal text size on a 430-wide phone: the blurred line stays beside the day name (scale 1.0)',
      (tester) async {
    final dir = (await tester.runAsync(setUpHiveForTests))!;
    useLargeTextPhone(tester, textScale: 1.0, width: 430);
    final reports = await pumpCard(tester);
    final mine = reportsIn(reports, ['phase2_preview_card.dart']);
    expect(mine, isEmpty, reason: mine.join('\n'));
    final names = find.textContaining(RegExp(r'^Day \d+: '));
    final teaser = find.byType(ImageFiltered);
    expect(names, findsWidgets);
    expect(teaser, findsWidgets);
    for (var i = 0; i < teaser.evaluate().length; i++) {
      expect(tester.getTopLeft(teaser.at(i)).dx,
          greaterThanOrEqualTo(tester.getBottomRight(names.at(i)).dx - 0.5),
          reason: 'day ${i + 1}: the blurred line is beside the name');
    }
    await close(tester, dir);
  });
}
