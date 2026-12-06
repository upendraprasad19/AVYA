// Weight photo timeline, slice 3a (docs/plans/weight-photo-then-vs-now.md):
// the then-vs-now screen, opened through its real door (the viewer's button),
// so the route stack is the app's: [opener, viewer, then vs now].
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_then_vs_now_screen.dart';
import 'package:icanbefitter/features/profile/screens/photo_timeline_viewer.dart';

import '../helpers/photo_timeline_harness.dart';

final _all = [ptP1, ptP2, ptP3, ptP4];

Future<PtHarness> _openCompare(
  WidgetTester tester, {
  List<PhotoTimelineEntry>? photos,
  List<WeightEntryData> weighIns = const [],
  Uint8List? Function(String path)? answer = ptPng,
  Size size = const Size(360, 800),
  bool settle = true,
}) async {
  final list = photos ?? _all;
  final h = await ptOpen(tester,
      photos: list,
      initial: list.last.id,
      group: [list.last.id],
      weighIns: weighIns,
      answer: answer,
      size: size);
  await tester.tap(find.byKey(const Key('photo_viewer_compare')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
  expect(find.byType(PhotoThenVsNowScreen), findsOneWidget);
  return h;
}

double _clipLeft(WidgetTester tester) {
  final clip =
      tester.widget<ClipRect>(find.byKey(const Key('then_vs_now_clip')));
  final size = tester.getSize(find.byKey(const Key('then_vs_now_clip')));
  return clip.clipper!.getClip(size).left;
}

String? _label(WidgetTester tester, String key) {
  final f = find.byKey(Key(key));
  return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
}

void main() {
  group('what it shows', () {
    testWidgets('opens on the oldest and the newest photo', (tester) async {
      await _openCompare(tester);
      expect(ptText(tester, 'then_vs_now_date_then'), '24 Nov 2026');
      expect(ptText(tester, 'then_vs_now_date_now'), '8 Dec 2026');
      // p1 has no weight: no weight line on that side, only the days.
      expect(_label(tester, 'then_vs_now_weight_then'), isNull);
      expect(ptText(tester, 'then_vs_now_weight_now'), '78.0 kg');
      expect(ptText(tester, 'then_vs_now_difference'), '14 days apart');
      expect(find.byKey(const Key('then_vs_now_image_then')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_image_now')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the difference line with both weights', (tester) async {
      await _openCompare(tester, photos: [ptP2, ptP3, ptP4]);
      expect(ptText(tester, 'then_vs_now_weight_then'), '79.2 kg');
      expect(ptText(tester, 'then_vs_now_difference'), '−1.2 kg in 7 days');
    });

    testWidgets('a weigh-in of the photo\'s day wins over its saved weight',
        (tester) async {
      await _openCompare(tester, photos: [
        ptP2,
        ptP4
      ], weighIns: [
        WeightEntryData(date: '2026-12-01', weight: 80.0),
      ]);
      expect(ptText(tester, 'then_vs_now_weight_then'), '80.0 kg');
      expect(ptText(tester, 'then_vs_now_difference'), '−2.0 kg in 7 days');
    });

    testWidgets('no purchase or tier word on the screen', (tester) async {
      await _openCompare(tester);
      final texts = tester
          .widgetList<Text>(find.descendant(
              of: find.byType(PhotoThenVsNowScreen),
              matching: find.byType(Text)))
          .map((t) => (t.data ?? '').toLowerCase())
          .join(' | ');
      for (final w in ['pro', 'upgrade', 'unlock', 'subscri', 'buy', '₹']) {
        expect(texts.contains(w), isFalse, reason: '"$w" in: $texts');
      }
    });
  });

  group('the divider', () {
    testWidgets('a drag moves it, it stops at both ends, a tap jumps it',
        (tester) async {
      await _openCompare(tester);
      final frame = find.byKey(const Key('then_vs_now_frame'));
      final box = tester.getRect(frame);
      expect(box.width, 360);
      expect(_clipLeft(tester), 180);

      final g = await tester.startGesture(box.center);
      await g.moveTo(Offset(box.left + 90, box.center.dy));
      await tester.pump();
      expect(_clipLeft(tester), closeTo(90, 0.01));
      await g.moveTo(Offset(box.left - 50, box.center.dy));
      await tester.pump();
      expect(_clipLeft(tester), 0);
      await g.moveTo(Offset(box.right + 50, box.center.dy));
      await tester.pump();
      expect(_clipLeft(tester), 360);
      await g.up();
      await tester.pump();

      await tester.tapAt(Offset(box.left + 270, box.top + 20));
      await tester.pump();
      expect(_clipLeft(tester), closeTo(270, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a drag that starts on the handle works', (tester) async {
      await _openCompare(tester);
      final handle = tester.getCenter(find.byKey(const Key('then_vs_now_handle')));
      await tester.dragFrom(handle, const Offset(-100, 0));
      await tester.pump();
      expect(_clipLeft(tester), lessThan(120));
      expect(_clipLeft(tester), greaterThan(40));
    });

    testWidgets('the NOW photo is the clipped one, right of the divider',
        (tester) async {
      await _openCompare(tester);
      expect(
          find.descendant(
              of: find.byKey(const Key('then_vs_now_clip')),
              matching: find.byKey(const Key('then_vs_now_image_now'))),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('then_vs_now_clip')),
              matching: find.byKey(const Key('then_vs_now_image_then'))),
          findsNothing);
      final clip =
          tester.widget<ClipRect>(find.byKey(const Key('then_vs_now_clip')));
      final r = clip.clipper!.getClip(const Size(200, 100));
      expect(r, const Rect.fromLTRB(100, 0, 200, 100));
    });

    testWidgets('assistive tech: a slider that moves by a tenth',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _openCompare(tester);
      final slider = find.semantics.byPredicate(
          (n) => n.label == ProgressPhotoCopy.thenVsNowSlider,
          describeMatch: (_) => 'the divider');
      expect(slider.evaluate().single.value, '50 percent of THEN shown');
      tester.semantics.performAction(
          slider,
          SemanticsAction.increase);
      await tester.pump();
      expect(_clipLeft(tester), closeTo(216, 0.01));
      tester.semantics.performAction(
          slider,
          SemanticsAction.decrease);
      await tester.pump();
      tester.semantics.performAction(
          slider,
          SemanticsAction.decrease);
      await tester.pump();
      expect(_clipLeft(tester), closeTo(144, 0.01));
      handle.dispose();
    });
  });

  group('picking', () {
    testWidgets('a pick changes that side and closes the list; the other '
        'slot\'s photo is disabled', (tester) async {
      await _openCompare(tester);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_picker')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_frame')), findsNothing);
      // The labels stay; the check is on the THEN photo.
      expect(find.byKey(const Key('then_vs_now_date_now')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_check_p1')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_check_p4')), findsNothing);

      // NOW's photo (p4) is disabled: a tap changes nothing.
      await tester.tap(find.byKey(const Key('then_vs_now_option_p4')));
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_picker')), findsOneWidget);

      await tester.tap(find.byKey(const Key('then_vs_now_option_p2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('then_vs_now_picker')), findsNothing);
      expect(ptText(tester, 'then_vs_now_date_then'), '1 Dec 2026');
      expect(ptText(tester, 'then_vs_now_date_now'), '8 Dec 2026');
      expect(ptText(tester, 'then_vs_now_difference'), '−1.2 kg in 7 days');
    });

    testWidgets('a THEN newer than NOW swaps the sides; the next pick starts '
        'from what is on screen', (tester) async {
      await _openCompare(tester);
      // NOW := p2  ->  p1 > p2.
      await tester.tap(find.byKey(const Key('then_vs_now_pick_now')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('then_vs_now_option_p2')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'then_vs_now_date_now'), '1 Dec 2026');
      // THEN := p4 (newer than NOW)  ->  p2 > p4.
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('then_vs_now_option_p4')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'then_vs_now_date_then'), '1 Dec 2026');
      expect(ptText(tester, 'then_vs_now_date_now'), '8 Dec 2026');
      // THEN := p3: the right photo (p4) must not change.
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('then_vs_now_option_p3')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'then_vs_now_date_then'), '2 Dec 2026');
      expect(ptText(tester, 'then_vs_now_date_now'), '8 Dec 2026');
    });

    testWidgets('the same label, DONE and system back close the list; the '
        'other label switches it', (tester) async {
      await _openCompare(tester);
      final pickThen = find.byKey(const Key('then_vs_now_pick_then'));
      final pickNow = find.byKey(const Key('then_vs_now_pick_now'));
      await tester.tap(pickThen);
      await tester.pump();
      await tester.tap(pickThen);
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_picker')), findsNothing);

      await tester.tap(pickThen);
      await tester.pump();
      await tester.tap(pickNow);
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_picker')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_check_p4')), findsOneWidget);
      await tester.tap(find.byKey(const Key('then_vs_now_picker_done')));
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_picker')), findsNothing);

      await tester.tap(pickNow);
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('then_vs_now_picker')), findsNothing);
      expect(find.byType(PhotoThenVsNowScreen), findsOneWidget,
          reason: 'back closed the list, not the screen');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsNothing);
      expect(find.byType(PhotoTimelineViewer), findsOneWidget);
    });

    testWidgets('the close X closes the whole screen, also with the list open',
        (tester) async {
      await _openCompare(tester);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('then_vs_now_close')));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsNothing);
      expect(find.byType(PhotoTimelineViewer), findsOneWidget);
    });

    testWidgets('two presses of the close X in one frame close this screen '
        'only', (tester) async {
      final h = await _openCompare(tester);
      final before = h.pops.pops + h.pops.removes;
      final press = tester
          .widget<IconButton>(find.byKey(const Key('then_vs_now_close')))
          .onPressed!;
      press();
      press();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(h.pops.pops + h.pops.removes - before, 1);
      expect(find.byType(PhotoTimelineViewer), findsOneWidget);
    });

    testWidgets('exactly two photos: the labels are not tappable',
        (tester) async {
      await _openCompare(tester, photos: [ptP2, ptP4]);
      expect(find.byKey(const Key('then_vs_now_pick_then')), findsNothing);
      expect(find.byKey(const Key('then_vs_now_pick_now')), findsNothing);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      expect(ptText(tester, 'then_vs_now_date_then'), '1 Dec 2026');
    });

    testWidgets('a long list scrolls to its oldest photo', (tester) async {
      final many = [
        for (var i = 0; i < 60; i++)
          ptPhoto('m$i', DateTime.utc(2026, 6, 1, 4).add(Duration(days: i)),
              kg: 90 - i * 0.1),
      ];
      await _openCompare(tester, photos: many);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_now')));
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_option_m1')), findsNothing,
          reason: 'built lazily');
      await tester.scrollUntilVisible(
          find.byKey(const Key('then_vs_now_option_m1')), 300,
          scrollable: find.descendant(
              of: find.byKey(const Key('then_vs_now_picker')),
              matching: find.byType(Scrollable)));
      await tester.ensureVisible(find.byKey(const Key('then_vs_now_option_m1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('then_vs_now_option_m1')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'then_vs_now_date_then'), '1 Jun 2026');
      expect(ptText(tester, 'then_vs_now_date_now'), '2 Jun 2026');
    });
  });

  group('the list changes under it', () {
    testWidgets('a photo of the pair disappears: the other is kept',
        (tester) async {
      final h = await _openCompare(tester);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('then_vs_now_option_p3')));
      await tester.pumpAndSettle();
      expect(ptText(tester, 'then_vs_now_date_then'), '2 Dec 2026');
      // NOW (p4) is deleted elsewhere: THEN (p3) stays, NOW = the newest left.
      h.photos.set([ptP1, ptP2, ptP3]);
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsOneWidget);
      // The survivor is the newest: the next newest joins it, sorted.
      expect(ptText(tester, 'then_vs_now_date_then'), '1 Dec 2026');
      expect(ptText(tester, 'then_vs_now_date_now'), '2 Dec 2026');
    });

    testWidgets('fewer than two left: it closes once', (tester) async {
      final h = await _openCompare(tester);
      final before = h.pops.pops + h.pops.removes;
      h.photos.set([ptP4]);
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsNothing);
      expect(find.byType(PhotoTimelineViewer), findsOneWidget);
      expect(h.pops.pops + h.pops.removes - before, 1);
    });
  });

  group('the list shrinks while picking', () {
    testWidgets('down to two photos the list closes and does not reopen by '
        'itself when a third arrives', (tester) async {
      final h = await _openCompare(tester, photos: [ptP2, ptP3, ptP4]);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_picker')), findsOneWidget);
      h.photos.set([ptP3, ptP4]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('then_vs_now_picker')), findsNothing);
      expect(find.byKey(const Key('then_vs_now_frame')), findsOneWidget);
      h.photos.set([ptP2, ptP3, ptP4]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('then_vs_now_picker')), findsNothing);
      expect(find.byKey(const Key('then_vs_now_frame')), findsOneWidget);
    });
  });

  group('the account changes', () {
    testWidgets('both screens close, once each, and nothing of the next '
        'account is ever drawn', (tester) async {
      final h = await _openCompare(tester);
      final before = h.pops.pops + h.pops.removes;
      final seen = <String>[];
      // B's list, weigh-ins and bytes arrive TOGETHER with the token.
      final b1 = ptPhoto('b1', DateTime.utc(2025, 1, 5, 4), kg: 55.5);
      final b2 = ptPhoto('b2', DateTime.utc(2025, 3, 9, 4), kg: 50.5);
      h.photos.set([b1, b2]);
      h.container.read(ptToken.notifier).state = 'user-b';
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        for (final t in tester.widgetList<Text>(find.byType(Text))) {
          seen.add(t.data ?? '');
        }
      }
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsNothing);
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(h.pops.pops + h.pops.removes - before, 2);
      expect(Navigator.of(tester.element(find.text('open'))).canPop(), isFalse);
      for (final s in seen) {
        expect(s.contains('2025') || s.contains('55.5') || s.contains('50.5'),
            isFalse,
            reason: 'the next account\'s "$s" was drawn');
      }
      expect(h.source.asked.where((p) => p.contains('b1') || p.contains('b2')),
          isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the same with the photo list open', (tester) async {
      final h = await _openCompare(tester);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_then')));
      await tester.pump();
      final before = h.pops.pops + h.pops.removes;
      h.container.read(ptToken.notifier).state = '<anon>';
      await tester.pumpAndSettle();
      expect(find.byType(PhotoThenVsNowScreen), findsNothing);
      expect(find.byType(PhotoTimelineViewer), findsNothing);
      expect(h.pops.pops + h.pops.removes - before, 2);
      expect(Navigator.of(tester.element(find.text('open'))).canPop(), isFalse);
    });

    testWidgets('a token change and a list below two in one frame: one close '
        'of this screen', (tester) async {
      final h = await _openCompare(tester);
      final before = h.pops.pops + h.pops.removes;
      h.photos.set(const []);
      h.container.read(ptToken.notifier).state = 'user-b';
      await tester.pumpAndSettle();
      expect(h.pops.pops + h.pops.removes - before, 2,
          reason: 'this screen once, the viewer once; the opener stays');
      expect(find.text('open'), findsOneWidget);
      expect(Navigator.of(tester.element(find.text('open'))).canPop(), isFalse);
    });
  });

  group('a photo that does not load', () {
    for (final split in [0.1, 0.5, 0.9]) {
      testWidgets('THEN fails at split $split: RETRY is reachable, NOW stays',
          (tester) async {
        final h = await _openCompare(tester,
            answer: (p) => p.contains('p1') ? null : ptPng(p));
        final box = tester.getRect(find.byKey(const Key('then_vs_now_frame')));
        await tester.tapAt(Offset(box.left + box.width * split, box.top + 30));
        await tester.pump();
        expect(find.byKey(const Key('then_vs_now_tile_then')), findsOneWidget);
        expect(find.byKey(const Key('then_vs_now_image_now')), findsOneWidget);
        expect(find.byKey(const Key('then_vs_now_retry_now')), findsNothing);
        expect(ptText(tester, 'then_vs_now_date_then'), '24 Nov 2026');
        // A failed label is still a picker.
        expect(find.byKey(const Key('then_vs_now_pick_then')), findsOneWidget);

        h.source.answer = ptPng;
        final asked = h.source.asked.length;
        await tester.tap(find.byKey(const Key('then_vs_now_retry_then')));
        await tester.pumpAndSettle();
        expect(h.source.evicted, ['${ptUser}/p1.jpg']);
        expect(h.source.asked.length, asked + 1);
        expect(h.source.asked.last, '${ptUser}/p1.jpg');
        expect(find.byKey(const Key('then_vs_now_image_then')), findsOneWidget);
        expect(find.byKey(const Key('then_vs_now_retry_then')), findsNothing);
      });
    }

    testWidgets('NOW fails: its own RETRY', (tester) async {
      final h = await _openCompare(tester,
          answer: (p) => p.contains('p4') ? null : ptPng(p));
      expect(find.byKey(const Key('then_vs_now_retry_then')), findsNothing);
      // The weight is local: it stays beside RETRY and agrees with the
      // difference line.
      expect(ptText(tester, 'then_vs_now_weight_now'), '78.0 kg');
      expect(find.byKey(const Key('then_vs_now_retry_now')), findsOneWidget);
      h.source.answer = ptPng;
      await tester.tap(find.byKey(const Key('then_vs_now_retry_now')));
      await tester.pumpAndSettle();
      expect(h.source.evicted, ['${ptUser}/p4.jpg']);
      expect(ptText(tester, 'then_vs_now_weight_now'), '78.0 kg');
    });

    testWidgets('RETRY is hidden while the photo reloads', (tester) async {
      final h = await _openCompare(tester,
          answer: (p) => p.contains('p1') ? null : ptPng(p));
      h.source.hold.add('${ptUser}/p1.jpg');
      await tester.tap(find.byKey(const Key('then_vs_now_retry_then')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_retry_then')), findsNothing);
      expect(find.byKey(const Key('then_vs_now_tile_then')), findsOneWidget);
      h.source.pending['${ptUser}/p1.jpg']!.complete(ptPng(''));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('then_vs_now_image_then')), findsOneWidget);
    });

    testWidgets('bytes that do not decode are a failure with RETRY',
        (tester) async {
      final h = await _openCompare(tester,
          answer: (p) =>
              p.contains('p1') ? Uint8List.fromList([1, 2, 3]) : ptPng(p),
          settle: false);
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pump();
      expect(find.byKey(const Key('then_vs_now_retry_then')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_tile_then')), findsOneWidget);
      h.source.answer = ptPng;
      await tester.tap(find.byKey(const Key('then_vs_now_retry_then')));
      await tester.pump();
      await tester.pump();
      expect(h.source.evicted, ['${ptUser}/p1.jpg']);
      expect(find.byKey(const Key('then_vs_now_image_then')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_retry_then')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loading: the date and weight show, no RETRY', (tester) async {
      await _openCompare(tester, answer: null, settle: false);
      expect(find.byKey(const Key('then_vs_now_tile_then')), findsOneWidget);
      expect(find.byKey(const Key('then_vs_now_tile_now')), findsOneWidget);
      expect(ptText(tester, 'then_vs_now_weight_now'), '78.0 kg');
      expect(find.byKey(const Key('then_vs_now_retry_then')), findsNothing);
      expect(find.byKey(const Key('then_vs_now_retry_now')), findsNothing);
    });
  });

  group('small screens and large text', () {
    testWidgets('a landscape phone: no overflow, the frame keeps its height',
        (tester) async {
      await _openCompare(tester,
          size: const Size(640, 360),
          answer: (p) => p.contains('p1') ? null : ptPng(p));
      expect(tester.takeException(), isNull);
      expect(
          tester.getSize(find.byKey(const Key('then_vs_now_frame'))).height,
          greaterThanOrEqualTo(PhotoThenVsNowScreen.frameMinHeight));
    });

    testWidgets('text scale 2.0: no overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _openCompare(tester,
          answer: (p) => p.contains('p1') ? null : ptPng(p));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('then_vs_now_pick_now')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
