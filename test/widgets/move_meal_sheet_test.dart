// test/widgets/move_meal_sheet_test.dart
//
// Programme step 5b (OI-558 item 6, docs/plans/move-meal-item.md T7): the
// Move sheet and the MOVE chip on a logged row.
//
// Mutants (each reddens a test below): the scope list shown for a one-food
// entry; MOVE enabled for the row's current slot; no in-flight latch (a
// double tap calls the writer twice); the chip shown without a row id; a stale
// code (`item_changed`) keeping the sheet open; the kill switch not removing
// the scope list; a failed write closing the sheet.
//
// No Hive, no singleton: the writer calls are injected closures.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart'
    show authUserIdTokenProvider;
import 'package:icanbefitter/features/nutrition/widgets/move_meal_sheet.dart';
import 'package:icanbefitter/features/nutrition/widgets/todays_meals_card.dart';

Map<String, dynamic> _meal(
        {String slot = 'breakfast', List<Map<String, dynamic>>? items}) =>
    {
      'id': 'nlog_2026-12-04_${slot}_aaaaaaaa',
      'log_key': 'nlog_2026-12-04_${slot}_aaaaaaaa',
      'meal_type': slot,
      'date': '2026-12-04',
      'items': items ??
          [
            {
              'name': 'Dal',
              'quantity_g': 100.0,
              'calories': 150.0,
              'protein': 8.0,
              'carbs': 20.0,
              'fat': 3.0,
              'fiber': 4.0,
            },
            {
              'name': 'Rice',
              'quantity_g': 150.0,
              'calories': 0.0,
              'protein': 4.0,
              'carbs': 40.0,
              'fat': 1.0,
              'fiber': 1.0,
            },
          ],
    };

class _Calls {
  final items = <Map<String, Object>>[];
  var whole = 0;
  String? wholeSlot;
  Future<WriteResult> Function() onItem = () async => WriteResult.ok('k');
  Future<WriteResult> Function() onWhole = () async => WriteResult.ok('k');

  MoveMealItemFn get itemFn => ({
        required itemIndex,
        required newMealType,
        required expectedName,
        required expectedQuantityG,
        required expectedKcal,
      }) {
        items.add({
          'i': itemIndex,
          'slot': newMealType,
          'name': expectedName,
          'q': expectedQuantityG,
          'kcal': expectedKcal,
        });
        return onItem();
      };

  MoveMealFn get wholeFn => ({required newMealType}) {
        whole++;
        wholeSlot = newMealType;
        return onWhole();
      };
}

Future<void> _open(
  WidgetTester tester,
  Map<String, dynamic> meal,
  _Calls calls, {
  bool perFood = true,
  ValueNotifier<String>? who,
}) async {
  final whoV = who ?? ValueNotifier<String>('u1');
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authUserIdTokenProvider.overrideWith((ref) => whoV.value),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('open'),
              onPressed: () => showMoveMealSheet(
                ctx,
                meal,
                moveItem: calls.itemFn,
                moveWhole: calls.wholeFn,
                perFoodEnabled: perFood,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.byKey(const ValueKey('open')));
  await tester.pumpAndSettle();
}

/// Like [_open], but the sheet is opened from a page PUSHED on top of the
/// home route, so a stray extra pop (the sheet closing twice) would pop that
/// page and the test can see it.
Future<void> _openOnPage(
  WidgetTester tester,
  Map<String, dynamic> meal,
  _Calls calls,
  ValueNotifier<String> who,
) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authUserIdTokenProvider.overrideWith((ref) => who.value),
    ],
    child: MaterialApp(
      home: Builder(
        builder: (home) => Scaffold(
          body: TextButton(
            key: const ValueKey('home'),
            onPressed: () => Navigator.of(home).push(MaterialPageRoute<void>(
              builder: (page) => Scaffold(
                body: TextButton(
                  key: const ValueKey('page'),
                  onPressed: () => showMoveMealSheet(
                    page,
                    meal,
                    moveItem: calls.itemFn,
                    moveWhole: calls.wholeFn,
                    perFoodEnabled: true,
                  ),
                  child: const Text('page'),
                ),
              ),
            )),
            child: const Text('home'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.byKey(const ValueKey('home')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('page')));
  await tester.pumpAndSettle();
}

bool _moveEnabled(WidgetTester tester) {
  final btn = find.byKey(const ValueKey('move_confirm'));
  // WardButton renders InkWell/GestureDetector with a null callback when off.
  final ink = find.descendant(of: btn, matching: find.byType(InkWell));
  if (ink.evaluate().isEmpty) return false;
  return tester.widget<InkWell>(ink.first).onTap != null;
}

void main() {
  testWidgets('a one-food entry shows no scope list; MOVE is off until a slot '
      'is picked; the current slot cannot be picked', (tester) async {
    final calls = _Calls();
    await _open(tester, _meal(items: [
      {
        'name': 'Oats',
        'quantity_g': 100.0,
        'calories': 300.0,
        'protein': 10.0,
        'carbs': 0.0,
        'fat': 0.0,
        'fiber': 0.0,
      }
    ]), calls);
    expect(find.byKey(const ValueKey('move_scope_all')), findsNothing);
    expect(find.text('WHAT TO MOVE'), findsNothing);
    expect(_moveEnabled(tester), isFalse);

    await tester.tap(find.byKey(const ValueKey('move_slot_breakfast')));
    await tester.pump();
    expect(_moveEnabled(tester), isFalse,
        reason: 'the row is already in breakfast');

    await tester.tap(find.byKey(const ValueKey('move_slot_dinner')));
    await tester.pump();
    expect(_moveEnabled(tester), isTrue);
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(calls.whole, 1);
    expect(calls.wholeSlot, 'dinner');
    expect(calls.items, isEmpty);
    expect(find.text('Moved to DINNER'), findsOneWidget);
    expect(find.byKey(const ValueKey('move_confirm')), findsNothing,
        reason: 'the sheet closed');
  });

  testWidgets('a combined entry: picking one food calls the writer with its '
      'index and identity', (tester) async {
    final calls = _Calls();
    await _open(tester, _meal(), calls);
    expect(find.byKey(const ValueKey('move_scope_all')), findsOneWidget);
    expect(find.text('All 2 foods together'), findsOneWidget);
    // Rice has 0 calories: the shown (and guarded) kcal is the Atwater
    // fallback 4*4 + 4*40 + 9*1 = 185.
    expect(find.textContaining('185 kcal'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('move_scope_1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();

    expect(calls.items, hasLength(1));
    expect(calls.items.single, {
      'i': 1,
      'slot': 'lunch',
      'name': 'Rice',
      'q': 150.0,
      'kcal': 185.0,
    });
    expect(calls.whole, 0);
    expect(find.text('Moved to LUNCH'), findsOneWidget);
  });

  testWidgets('"all foods together" (the default) moves the whole entry',
      (tester) async {
    final calls = _Calls();
    await _open(tester, _meal(), calls);
    await tester.tap(find.byKey(const ValueKey('move_slot_snacks')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(calls.whole, 1);
    expect(calls.items, isEmpty);
  });

  testWidgets('a double tap on MOVE calls the writer once (latch)',
      (tester) async {
    final calls = _Calls();
    final gate = Completer<WriteResult>();
    calls.onWhole = () => gate.future;
    await _open(tester, _meal(), calls);
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')),
        warnIfMissed: false);
    await tester.pump();
    expect(calls.whole, 1);
    // The close button is off while the write runs.
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close))
            .onPressed,
        isNull);
    gate.complete(WriteResult.ok('k'));
    await tester.pumpAndSettle();
    expect(calls.whole, 1);
  });

  for (final code in ['not_found', 'item_changed', 'move_in_progress',
      'owner_changed', 'bad_index']) {
    testWidgets('a stale result ($code) closes with the message',
        (tester) async {
      final calls = _Calls();
      calls.onWhole = () async => WriteResult.invalid(code, 'x');
      await _open(tester, _meal(), calls);
      await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('move_confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_confirm')), findsNothing);
      expect(find.text('That meal changed. Open it again.'), findsOneWidget);
    });
  }

  testWidgets('a stale result on the ONE-FOOD path closes with the message too',
      (tester) async {
    final calls = _Calls();
    calls.onItem = () async => WriteResult.invalid('item_changed', 'x');
    await _open(tester, _meal(), calls);
    await tester.tap(find.byKey(const ValueKey('move_scope_0')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(calls.items, hasLength(1));
    expect(find.byKey(const ValueKey('move_confirm')), findsNothing);
    expect(find.text('That meal changed. Open it again.'), findsOneWidget);
  });

  testWidgets('a writer call that THROWS leaves the sheet usable: message '
      'shown, MOVE enabled again', (tester) async {
    final calls = _Calls();
    calls.onWhole = () async => throw StateError('boom');
    await _open(tester, _meal(), calls);
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Could not move. Try again.'), findsOneWidget);
    expect(_moveEnabled(tester), isTrue,
        reason: 'the latch must be released after a throw');
  });

  testWidgets('a barrier tap while a write is in flight does NOT dismiss '
      'the sheet (the result would be lost)', (tester) async {
    final calls = _Calls();
    final gate = Completer<WriteResult>();
    calls.onWhole = () => gate.future;
    await _open(tester, _meal(), calls);
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5)); // the barrier
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('move_confirm')), findsOneWidget);
    gate.complete(WriteResult.ok('k'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('move_confirm')), findsNothing);
    expect(find.text('Moved to LUNCH'), findsOneWidget);
  });

  testWidgets('any other failure keeps the sheet open with one line',
      (tester) async {
    final calls = _Calls();
    calls.onWhole = () async => WriteResult.fail('boom');
    await _open(tester, _meal(), calls);
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('move_confirm')), findsOneWidget);
    expect(find.text('Could not move. Try again.'), findsOneWidget);
    expect(_moveEnabled(tester), isTrue, reason: 'the user can retry');
  });

  testWidgets('an item-less (legacy) row never shows a scope list',
      (tester) async {
    final calls = _Calls();
    final meal = _meal()..remove('items');
    await _open(tester, meal, calls);
    expect(find.byKey(const ValueKey('move_scope_all')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('move_slot_dinner')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(calls.whole, 1);
  });

  testWidgets('the kill switch removes the scope list', (tester) async {
    final calls = _Calls();
    await _open(tester, _meal(), calls, perFood: false);
    expect(find.byKey(const ValueKey('move_scope_all')), findsNothing);
    expect(find.byKey(const ValueKey('move_scope_0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('move_slot_dinner')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pumpAndSettle();
    expect(calls.whole, 1);
    expect(calls.items, isEmpty);
  });

  testWidgets('a legacy singular `snack` row can still be re-tagged to '
      '`snacks`', (tester) async {
    final calls = _Calls();
    await _open(tester, _meal(slot: 'snack'), calls);
    await tester.tap(find.byKey(const ValueKey('move_slot_snacks')));
    await tester.pump();
    expect(_moveEnabled(tester), isTrue);
  });

  testWidgets('the sheet closes itself when the signed-in account changes',
      (tester) async {
    final calls = _Calls();
    final who = ValueNotifier<String>('u1');
    await _open(tester, _meal(), calls, who: who);
    expect(find.byKey(const ValueKey('move_confirm')), findsOneWidget);
    final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('open'))));
    who.value = 'u2';
    container.invalidate(authUserIdTokenProvider);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('move_confirm')), findsNothing);
    expect(calls.whole + calls.items.length, 0);
  });

  testWidgets('two account flips and a late write result close the sheet '
      'ONCE: the page underneath is never popped', (tester) async {
    final calls = _Calls();
    final gate = Completer<WriteResult>();
    calls.onWhole = () => gate.future;
    final who = ValueNotifier<String>('u1');
    await _openOnPage(tester, _meal(), calls, who);
    expect(find.byKey(const ValueKey('move_confirm')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('move_slot_lunch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('move_confirm')));
    await tester.pump();

    final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('move_confirm'))));
    who.value = '<anon>';
    container.invalidate(authUserIdTokenProvider);
    await tester.pump(const Duration(milliseconds: 20));
    who.value = 'u2';
    container.invalidate(authUserIdTokenProvider);
    await tester.pump(const Duration(milliseconds: 20));
    // The write result arrives while the sheet is animating out.
    gate.complete(WriteResult.ok('k'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('move_confirm')), findsNothing);
    expect(find.byKey(const ValueKey('page')), findsOneWidget,
        reason: 'a second pop would have taken the page with it');
  });

  group('MOVE chip on a logged row', () {
    Widget host({
      void Function(Map<String, dynamic>)? onMove,
      void Function(Map<String, dynamic>)? onEdit,
      Map<String, dynamic>? meal,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TodaysMealsCard(
                meals: [meal ?? _meal()],
                onMove: onMove,
                onEdit: onEdit,
              ),
            ),
          ),
        );

    testWidgets('shows with onMove and a row id; its tap opens Move, not Edit',
        (tester) async {
      final moved = <String>[];
      final edited = <String>[];
      await tester.pumpWidget(host(
        onMove: (m) => moved.add(m['id'] as String),
        onEdit: (m) => edited.add(m['id'] as String),
      ));
      final chip = find.byKey(
          const ValueKey('move_chip_nlog_2026-12-04_breakfast_aaaaaaaa'));
      expect(chip, findsOneWidget);
      expect(find.text('MOVE'), findsOneWidget);
      await tester.tap(chip);
      await tester.pump();
      expect(moved, ['nlog_2026-12-04_breakfast_aaaaaaaa']);
      expect(edited, isEmpty, reason: 'the inner detector wins the tap');
    });

    testWidgets('with the swipe-to-delete in place the chip still taps and the '
        'row still swipes', (tester) async {
      final moved = <String>[];
      final deleted = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TodaysMealsCard(
              meals: [_meal()],
              onMove: (m) => moved.add(m['id'] as String),
              onEdit: (_) {},
              onDelete: deleted.add,
            ),
          ),
        ),
      ));
      const id = 'nlog_2026-12-04_breakfast_aaaaaaaa';
      await tester.tap(find.byKey(const ValueKey('move_chip_$id')));
      await tester.pump();
      expect(moved, [id]);
      expect(deleted, isEmpty);

      await tester.drag(find.byKey(const ValueKey('meal_item_$id')),
          const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(deleted, [id]);
    });

    testWidgets('hidden without onMove, and without a row id', (tester) async {
      await tester.pumpWidget(host(onEdit: (_) {}));
      expect(find.text('MOVE'), findsNothing);

      final noId = _meal()
        ..remove('id')
        ..remove('log_key');
      await tester.pumpWidget(host(onMove: (_) {}, meal: noId));
      expect(find.text('MOVE'), findsNothing);
    });
  });
}
