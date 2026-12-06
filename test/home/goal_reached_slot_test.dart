// Weight photo timeline, slice 3b (docs/plans/weight-photo-goal-reached.md):
// the Home "target reached" card. The provider's own rules are
// test/contracts/goal_reached_provider_behavioral_test.dart; here the
// notifier is a fake that records what the card asks of it.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/widgets/goal_reached_slot.dart';
import 'package:icanbefitter/features/profile/providers/goal_reached_provider.dart';
import 'package:icanbefitter/features/profile/providers/photo_timeline_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/screens/photo_then_vs_now_screen.dart';
import 'package:icanbefitter/features/profile/services/goal_reached.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_bytes.dart';

import '../helpers/dart_source_scan.dart';
import '../helpers/photo_timeline_harness.dart';

class _Reached extends GoalReachedNotifier {
  _Reached(this._initial, {this.accept = true});
  final GoalReached? _initial;
  final bool accept;
  int dismissals = 0;

  @override
  GoalReached? build() => _initial;

  @override
  bool dismiss() {
    dismissals++;
    if (!accept || state == null) return false;
    state = null;
    return true;
  }
}

const GoalReached _cut = (
  goal: 'lose_fat',
  startKg: 86.4,
  startDayKey: '2026-10-12',
  nowKg: 78.0,
  reachedDayKey: '2026-12-10',
  marker: 'lose_fat:780',
);

class _Host {
  _Host(this.container, this.pops, this.source);
  final ProviderContainer container;
  final PtPops pops;
  final PtSource source;
  _Reached get reached =>
      container.read(goalReachedProvider.notifier) as _Reached;
  PtPhotos get photos =>
      container.read(photoTimelineProvider.notifier) as PtPhotos;
}

Future<_Host> _pump(
  WidgetTester tester, {
  GoalReached? reached = _cut,
  List<PhotoTimelineEntry> photos = const [],
  bool accept = true,
  double width = 360,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = PtSource()..answer = ptPng;
  final pops = PtPops();
  final container = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWithValue(ptUser),
    goalReachedProvider.overrideWith(() => _Reached(reached, accept: accept)),
    photoTimelineProvider.overrideWith(() => PtPhotos(photos)),
    weightHistoryProvider.overrideWith(() => PtWeighIns(const [])),
    userProfileProvider.overrideWith(() => PtProfile(const {})),
    progressPhotoBytesSourceProvider.overrideWithValue(source),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      navigatorObservers: [pops],
      home: const Scaffold(
        body: SingleChildScrollView(child: GoalReachedSlot()),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return _Host(container, pops, source);
}

final _card = find.byKey(const ValueKey('goal-reached-card'));
final _open = find.byKey(const ValueKey('goal-reached-open'));
final _dismiss = find.byKey(const ValueKey('goal-reached-dismiss'));
final _first = find.byKey(const ValueKey('goal-reached-photo-first'));
final _latest = find.byKey(const ValueKey('goal-reached-photo-latest'));

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  testWidgets('nothing while no target is reached', (tester) async {
    await _pump(tester, reached: null);
    expect(_card, findsNothing);
    expect(tester.getSize(find.byType(GoalReachedSlot)).height, 0);
  });

  testWidgets('the three lines', (tester) async {
    await _pump(tester);
    expect(_card, findsOneWidget);
    expect(find.text('Target reached'), findsOneWidget);
    expect(_text(tester, 'goal-reached-weights'), '86.4 kg → 78.0 kg');
    expect(_text(tester, 'goal-reached-change'), '−8.4 kg since 12 Oct 2026');
  });

  testWidgets('a Build reads with a plus', (tester) async {
    await _pump(tester, reached: (
      goal: 'build_muscle',
      startKg: 70.0,
      startDayKey: '2026-09-01',
      nowKg: 75.5,
      reachedDayKey: '2026-12-10',
      marker: 'build_muscle:750',
    ));
    expect(_text(tester, 'goal-reached-weights'), '70.0 kg → 75.5 kg');
    expect(_text(tester, 'goal-reached-change'), '+5.5 kg since 1 Sep 2026');
  });

  testWidgets('fewer than two photos: no photo row and no tap',
      (tester) async {
    final h = await _pump(tester, photos: [ptP1]);
    expect(_first, findsNothing);
    expect(_latest, findsNothing);
    expect(_open, findsNothing);
    await tester.tap(find.text('Target reached'));
    await tester.pumpAndSettle();
    expect(h.reached.dismissals, 0);
    expect(h.pops.pushes, 1, reason: 'only the first route');
  });

  testWidgets('two or more photos: the first and the latest are loaded',
      (tester) async {
    final h = await _pump(tester, photos: [ptP1, ptP2, ptP3, ptP4]);
    expect(_first, findsOneWidget);
    expect(_latest, findsOneWidget);
    expect(h.source.asked.toSet(), {'$ptUser/p1.jpg', '$ptUser/p4.jpg'});
    expect(tester.getSize(_first), const Size(64, 64));
  });

  testWidgets('photos that arrive late add the row and the tap',
      (tester) async {
    final h = await _pump(tester, photos: [ptP1]);
    expect(_open, findsNothing);
    h.photos.set([ptP1, ptP4]);
    await tester.pumpAndSettle();
    expect(_first, findsOneWidget);
    expect(_open, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a photo that does not load is a plain tile', (tester) async {
    final tester0 = tester;
    final h = await _pump(tester0, photos: [ptP1, ptP4]);
    h.source.answer = (_) => null;
    h.container.invalidate(progressPhotoBytesProvider('$ptUser/p1.jpg'));
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap dismisses and opens then vs now, once', (tester) async {
    final h = await _pump(tester, photos: [ptP1, ptP4]);
    final before = h.pops.pushes;
    // Two presses before any frame.
    final press = tester.widget<InkWell>(_open).onTap!;
    press();
    press();
    await tester.pumpAndSettle();
    expect(h.reached.dismissals, 2);
    expect(h.pops.pushes - before, 1,
        reason: 'the second press found the card already dismissed');
    expect(find.byType(PhotoThenVsNowScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('then_vs_now_close')));
    await tester.pumpAndSettle();
    expect(_card, findsNothing, reason: 'it does not come back');
  });

  testWidgets('a refused dismiss opens nothing', (tester) async {
    final h = await _pump(tester, photos: [ptP1, ptP4], accept: false);
    final before = h.pops.pushes;
    await tester.tap(_open);
    await tester.pumpAndSettle();
    expect(h.reached.dismissals, 1);
    expect(h.pops.pushes - before, 0);
    expect(_card, findsOneWidget);
  });

  testWidgets('the X dismisses and opens nothing', (tester) async {
    final h = await _pump(tester, photos: [ptP1, ptP4]);
    final before = h.pops.pushes;
    await tester.tap(_dismiss);
    await tester.pumpAndSettle();
    expect(h.reached.dismissals, 1);
    expect(h.pops.pushes - before, 0);
    expect(_card, findsNothing);
  });

  testWidgets('360 px at text scale 2.0: no overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, photos: [ptP1, ptP4]);
    expect(_card, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no purchase or tier word on the card', (tester) async {
    await _pump(tester, photos: [ptP1, ptP4]);
    final texts = tester
        .widgetList<Text>(
            find.descendant(of: _card, matching: find.byType(Text)))
        .map((t) => (t.data ?? '').toLowerCase())
        .join(' | ');
    for (final w in ['pro', 'upgrade', 'unlock', 'subscri', 'buy', '₹']) {
      expect(texts.contains(w), isFalse, reason: '"$w" in: $texts');
    }
  });

  group('source pins (presence only)', () {
    test('the slot never names the auth token', () {
      final src = stripDartComments(
          File('lib/features/home/widgets/goal_reached_slot.dart')
              .readAsStringSync());
      expect(src.contains('authUserIdTokenProvider'), isFalse);
      expect(src.contains('HiveService'), isFalse);
    });

    test('Home mounts it once, directly after the referral slot', () {
      final src = stripDartComments(
          File('lib/features/home/screens/home_screen.dart')
              .readAsStringSync());
      expect(
          RegExp(r'const ReferralCreditSlot\(\),\s*const GoalReachedSlot\(\),')
              .allMatches(src)
              .length,
          1);
      expect('GoalReachedSlot('.allMatches(src).length, 1);
    });
  });
}
