// test/widgets/custom_exercise_delete_sheet_test.dart
//
// Plan docs/plans/custom-exercise-delete.md section 4 / 6: the EDIT sheet of a
// custom exercise offers DELETE EXERCISE (not approved, switch live), a confirm
// dialog, a delete that closes the sheet, one in-flight flag for SAVE and DELETE,
// the locked / vanished refusals that keep the sheet open, and `mustExist` on SAVE.
//
// CONTRACT TABLE of what the test uses (written before the cases):
//  * Real Hive (customBox, configBox, userBox), real `WorkoutWriteService`, real
//    `WorkoutRepository` door. NO fake of the writer or the repository.
//  * Sync: the writer fires `syncCustomItemsNow()` / `pushSnapshot()` unawaited
//    after a success. No user is signed in, so they return without a network
//    call (same as the food sheet test). Nothing is faked.
//  * Seam `WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests`:
//    null by default; when set it is awaited INSIDE the writer lock, after the
//    queue entry is added and before any key is removed. While it waits the box
//    still holds the row and the lock is held, so an upsert queues behind it.
//    The test sets it only in the in-flight case and resets it in a tearDown.
//  * The sheet holds a SNAPSHOT of the row it opened with (`existing`); the box
//    is changed behind it with `box.put` / `box.delete` to model another writer.
//  * The sheet is opened with `showModalBottomSheet` from a plain button; the
//    `_key` field is injected by the test as the chip row does.
//
// Mutants (each reddens a case below): the button shown for an approved row; the
// button shown in create mode; the switch ignored; no confirm dialog; CANCEL
// deleting; the shared in-flight guard missing from DELETE; the sheet staying
// open after a success; `mustExist` missing from the edit SAVE.
//
// TWO testWidgets, ORDER LOAD-BEARING (root CLAUDE.md section 4.9): the first
// renders the fonts with NO path_provider mock; the second mocks path_provider
// and opens real Hive, awaiting the writer inside `runAsync`.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_custom_exercise_deletes.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/features/train/widgets/create_custom_exercise_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

const _uid = 'eeee8888-eeee-eeee-eeee-eeeeeeeeeeee';
const _id1 = 'b1111111-1111-4111-8111-111111111111';

String _key(int n) => 'custom_exercise_$n';

Map<String, dynamic> _row(String name,
        {String id = _id1, bool approved = false}) =>
    {
      'id': id,
      'name': name,
      'category': 'Push',
      'logging_type': 'weight_reps',
      'default_sets': 3,
      'default_reps': '10',
      'primary_muscles': <String>['chest'],
      'equipment_needed': <String>[],
      'approved_for_library': approved,
      'submitted_to_library': false,
      'created_at': '2026-12-01T08:00:00+05:30',
    };

/// Real time for the writer's Hive I/O, then the frames the sheet's
/// continuation needs.
Future<void> settleReal(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pumpAndSettle();
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('custom_ex_delete_sheet_');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  // ---- FIRST, and Hive-free / path_provider-free by design. ----
  testWidgets('primes google_fonts fallbacks before path_provider is mocked',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        Text('w', style: GoogleFonts.getFont('DM Sans')),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w500)),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w600)),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w800)),
        Text('w',
            style: GoogleFonts.getFont('DM Sans', fontWeight: FontWeight.w900)),
        Text('w',
            style: GoogleFonts.getFont('JetBrains Mono',
                fontWeight: FontWeight.w600)),
        Text('w',
            style: GoogleFonts.getFont('JetBrains Mono',
                fontWeight: FontWeight.w700)),
        Text('w',
            style:
                GoogleFonts.getFont('Fraunces', fontWeight: FontWeight.w600)),
        Text('w',
            style:
                GoogleFonts.getFont('Fraunces', fontWeight: FontWeight.w700)),
      ]),
    ));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'DELETE EXERCISE on the edit sheet: presence rules, confirm, cancel, '
      'refusals, vanished row, in-flight guard', (tester) async {
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      Hive.init(tempDir.path);
      GuardedBox.testBypassOwnership = true;
      await HiveService.instance.init();
      await HiveUserSession.openForUser(_uid);
      await HiveService.instance.customBox.clear();
    });
    final box = HiveService.instance.customBox;
    final config = HiveService.instance.configBox;

    addTearDown(() async {
      WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      final closing = HiveUserSession.closeAll();
      var done = false;
      unawaited(closing.whenComplete(() => done = true));
      for (var i = 0; i < 40 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await closing;
    });

    late BuildContext hostContext;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (ctx) {
          hostContext = ctx;
          return const SizedBox.shrink();
        }),
      ),
    ));

    Future<void> openSheet(Map<String, dynamic>? existing) async {
      unawaited(showModalBottomSheet<void>(
        context: hostContext,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => CreateCustomExerciseSheet(existing: existing),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> closeSheet() async {
      if (find.byType(CreateCustomExerciseSheet).evaluate().isEmpty) return;
      Navigator.of(hostContext).pop();
      await tester.pumpAndSettle();
    }

    Map<String, dynamic> snapshot(String key, Map<String, dynamic> row) =>
        {...row, '_key': key};

    final deleteButton = find.byKey(const Key('custom_exercise_delete'));
    final approvedLine = find.byKey(const Key('custom_exercise_approved_line'));
    final confirm = find.byKey(const Key('custom_exercise_delete_confirm'));
    final cancel = find.byKey(const Key('custom_exercise_delete_cancel'));
    final sheet = find.byType(CreateCustomExerciseSheet);
    // A refusal is shown INSIDE the sheet (a snackbar sits behind a modal
    // sheet; `find.text` alone would find a covered one): the keyed line, a
    // descendant of the sheet, and no snackbar at all.
    Finder inSheetError(String text) => find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate((w) =>
            w is Text &&
            w.key == const Key('custom_exercise_error') &&
            w.data == text));
    expect(WardroomCopy.customExerciseApprovedLine,
        WorkoutWriteService.kCustomExerciseLockedMessage,
        reason: 'one sentence, two constants: they must not drift');

    // 1. Edit mode, not approved: the button shows, the line does not.
    await tester.runAsync(() => box.put(_key(1), _row('Cable Fly')));
    await openSheet(snapshot(_key(1), _row('Cable Fly')));
    expect(deleteButton, findsOneWidget);
    expect(approvedLine, findsNothing);
    await closeSheet();

    // 2. Approved: no button, the one line (M: button for approved).
    await openSheet(snapshot(_key(1), _row('Cable Fly', approved: true)));
    expect(deleteButton, findsNothing);
    expect(approvedLine, findsOneWidget);
    expect(find.text('Approved for the community. It cannot be deleted.'),
        findsOneWidget);
    await closeSheet();

    // 3. Create mode: neither (M: button in create mode).
    await openSheet(null);
    expect(deleteButton, findsNothing);
    expect(approvedLine, findsNothing);
    await closeSheet();

    // 4. The switch removes the button (M: switch ignored).
    await tester.runAsync(
        () => config.put('disable_custom_exercise_delete', true));
    await openSheet(snapshot(_key(1), _row('Cable Fly')));
    expect(deleteButton, findsNothing);
    expect(approvedLine, findsNothing);
    await closeSheet();
    await tester.runAsync(() => config.delete('disable_custom_exercise_delete'));

    // 5. CANCEL keeps the row and the sheet (M: no dialog / CANCEL deletes).
    await openSheet(snapshot(_key(1), _row('Cable Fly')));
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.text('Delete Cable Fly?'), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const Key('custom_exercise_delete_text')))
            .data,
        'Templates and planned days that use it keep it. Past workouts are '
        'unchanged. You can create it again later.');
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(box.containsKey(_key(1)), isTrue);
    expect(PendingCustomExerciseDeletes.read(), isEmpty);

    // 6. A double tap on DELETE opens ONE dialog (M: guard missing).
    // The modal barrier swallows a second pointer tap, so call the button's
    // handler twice in one frame: only the in-flight flag stops the second.
    final onTap = tester.widget<WardButton>(deleteButton).onPressed!;
    onTap();
    onTap();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    // 7. Confirm: the key is gone, the sheet is closed (M: stays open).
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await settleReal(tester);
    expect(box.containsKey(_key(1)), isFalse);
    expect(sheet, findsNothing);
    expect(PendingCustomExerciseDeletes.isQueuedId(_id1), isTrue);

    // 8. The row became approved AFTER the sheet opened (snapshot still says
    // not approved): the writer refuses, the sheet shows its message and
    // stays, the key is still there.
    await tester.runAsync(
        () => box.put(_key(2), _row('Pec Deck', approved: false)));
    await openSheet(snapshot(_key(2), _row('Pec Deck')));
    await tester.runAsync(
        () => box.put(_key(2), _row('Pec Deck', approved: true)));
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await settleReal(tester);
    expect(inSheetError('Approved for the community. It cannot be deleted.'),
        findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(sheet, findsOneWidget);
    expect(box.containsKey(_key(2)), isTrue);
    await tester.runAsync(() => box.delete(_key(2)));
    await closeSheet();

    // 8b. The row removed while the sheet is open, then DELETE: the "deleted"
    // line, inside the sheet (M: the not_found branch swapped or dropped).
    await tester.runAsync(() => box.put(_key(21), _row('Face Pull')));
    await openSheet(snapshot(_key(21), _row('Face Pull')));
    await tester.runAsync(() => box.delete(_key(21)));
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await settleReal(tester);
    expect(inSheetError('This exercise was deleted.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(sheet, findsOneWidget);
    await closeSheet();

    // 8c. The removal itself fails: the generic line, inside the sheet, the
    // row still there (M: the generic branch swapped or dropped).
    await tester.runAsync(() => box.put(_key(22), _row('Shrug')));
    await openSheet(snapshot(_key(22), _row('Shrug')));
    WorkoutWriteService.debugRemoveCustomExerciseKeyForTests =
        (_) => throw StateError('disk');
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await settleReal(tester);
    WorkoutWriteService.debugRemoveCustomExerciseKeyForTests = null;
    expect(inSheetError(WardroomCopy.customExerciseDeleteFailed),
        findsOneWidget);
    expect(inSheetError('This exercise was deleted.'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(sheet, findsOneWidget);
    expect(box.containsKey(_key(22)), isTrue);
    await tester.runAsync(() => box.delete(_key(22)));
    await closeSheet();

    // 8d. An edit snapshot with no `_key`: DELETE says so, opens no dialog
    // (M: the silent early return).
    await openSheet(_row('No Key'));
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(inSheetError(WardroomCopy.customExerciseDeleteFailed),
        findsOneWidget);
    await closeSheet();
    ScaffoldMessenger.of(hostContext).clearSnackBars();
    await tester.pumpAndSettle();

    // 9. The row removed while the sheet is open, then SAVE: the edit does not
    // write it back (mustExist), the sheet says so and stays (M: no mustExist).
    const id3 = 'b3333333-3333-4333-8333-333333333333';
    await tester.runAsync(() => box.put(_key(3), _row('Dip', id: id3)));
    await openSheet(snapshot(_key(3), _row('Dip', id: id3)));
    await tester.runAsync(() => box.delete(_key(3)));
    await tester.tap(find.text('SAVE'));
    await settleReal(tester);
    expect(inSheetError('This exercise was deleted.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(sheet, findsOneWidget);
    expect(box.containsKey(_key(3)), isFalse,
        reason: 'the edit must not write the exercise back');
    await closeSheet();
    ScaffoldMessenger.of(hostContext).clearSnackBars();
    await tester.pumpAndSettle();

    // 10. A SAVE tapped while a delete is in flight is ignored: the delete is
    // parked inside the writer lock; a SAVE that started would queue behind it,
    // find no row and show the "deleted" line. Nothing is shown (M: no shared
    // flag).
    const id4 = 'b4444444-4444-4444-8444-444444444444';
    await tester.runAsync(() => box.put(_key(4), _row('Row', id: id4)));
    await openSheet(snapshot(_key(4), _row('Row', id: id4)));
    final gate = Completer<void>();
    final parked = Completer<void>();
    WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = () async {
      parked.complete();
      await gate.future;
    };
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    for (var i = 0; i < 40 && !parked.isCompleted; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(parked.isCompleted, isTrue, reason: 'the writer reached its hook');
    await tester.tap(find.text('SAVE'));
    await tester.tap(deleteButton);
    await tester.pump();
    gate.complete();
    await settleReal(tester);
    WorkoutWriteService.debugAfterCustomExerciseDeleteQueuedForTests = null;
    expect(box.containsKey(_key(4)), isFalse);
    expect(sheet, findsNothing);
    expect(find.text('This exercise was deleted.'), findsNothing,
        reason: 'the SAVE tapped during the delete was ignored');
    expect(find.byType(AlertDialog), findsNothing,
        reason: 'a second DELETE tap during the delete opened nothing');
    // The upload and the summary wait for the writes to stop (scale 2b).
    SyncService.instance.cancelDelayedPushes();
  });
}
