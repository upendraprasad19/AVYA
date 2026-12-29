// First month 4: in a new account's first week the workout screen says how a
// set is logged, and its box can be opened again. The real screen.
@Timeout(Duration(minutes: 4))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/first_week_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import 'log_exercise/card_harness.dart';

void main() {
  tearDownAll(closeHive);
  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  final box = find.text(WardroomCopy.activeSwapMoveHintTitle);
  final howToLog = find.textContaining(FirstWeekCopy.howToLog);
  final again = find.text(FirstWeekCopy.howItWorks);
  final three = [exercise(name: 'Bench Press'), exercise(name: 'Incline Press')];

  Future<void> given(WidgetTester t, String? started) async {
    await ensureHive(t);
    await t.runAsync(() => started == null
        ? HiveService.instance.workoutBox.delete(FirstWeekStore.key)
        : HiveService.instance.workoutBox.put(FirstWeekStore.key, '{"marks":{"started":"$started"}}'));
  }

  testWidgets('a new account: how to log, and the box again later', (t) async {
    await given(t, istTodayStr());
    await pumpScreen(t, exercises: three, hintSeen: false);
    expect(howToLog, findsOneWidget);
    expect(again, findsNothing);
    await tapWithRealIo(t, find.text(WardroomCopy.activeSwapMoveHintDismiss));
    await t.pump();
    expect(box, findsNothing);
    for (var i = 0; i < 2; i++) {
      await t.tap(again);
      await t.pump();
      expect(howToLog, findsOneWidget);
      await tapWithRealIo(t, find.text(WardroomCopy.activeSwapMoveHintDismiss));
      await t.pump();
      expect(box, findsNothing);
    }
    await unmountScreen(t);
  });

  testWidgets('without the LOG button the line does not name it', (t) async {
    await given(t, istTodayStr());
    await pumpScreen(t, exercises: three, hintSeen: false, logMode: false);
    expect(box, findsOneWidget);
    expect(howToLog, findsNothing);
    await unmountScreen(t);
  });

  testWidgets('everybody else: the box as before, once', (t) async {
    for (final started in [null, istDateStr(DateTime.now().subtract(const Duration(days: 8)))]) {
      await given(t, started);
      await pumpScreen(t, exercises: three, hintSeen: false);
      expect(box, findsOneWidget);
      expect(howToLog, findsNothing);
      await tapWithRealIo(t, find.text(WardroomCopy.activeSwapMoveHintDismiss));
      await t.pump();
      expect(box, findsNothing);
      expect(again, findsNothing);
      await unmountScreen(t);
    }
    await given(t, null);
  });
}
