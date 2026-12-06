// Weight photo timeline, slice 1 (docs/plans/weight-photo-checkin.md, 3.1).
//
// The local index of the user's progress-photo rows: writer -> reader through
// real Hive, the owner rule (a write that started for one account never lands
// in another's box), the revision rule (a slow refresh never erases a newer
// local write) and the total reader.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7c1b24d3-1111-2222-3333-444444444444';

Map<String, dynamic> _row(String id, {String at = '2026-12-07T04:00:00.000Z'}) =>
    {
      'id': id,
      'storage_path': '$kTestUserId/$id.jpg',
      'body_area': 'checkin',
      'taken_at': at,
      'weight_kg_at_time': 78.4,
      'created_at': at,
    };

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpHiveForTests();
  });

  tearDown(() async {
    await tearDownHiveForTests(tmp);
  });

  String? owner() => HiveUserSession.currentOwnerFullId;

  test('recordCaptured -> read returns the row, newest first', () async {
    expect(ProgressPhotoIndex.read(), isEmpty);
    expect(await ProgressPhotoIndex.recordCaptured(owner(), _row('a')), isTrue);
    expect(await ProgressPhotoIndex.recordCaptured(owner(), _row('b')), isTrue);

    final rows = ProgressPhotoIndex.read();
    expect([for (final r in rows) r['id']], ['b', 'a']);
    expect(rows.first['storage_path'], '$kTestUserId/b.jpg');
    expect(rows.first['weight_kg_at_time'], 78.4);
    expect(rows.first['body_area'], 'checkin');
    // The stored value is under the exact key the plan names.
    expect(HiveService.instance.userBox.get('progress_photo_index'), isA<List>());
  });

  test('a row with the same id is replaced, not duplicated', () async {
    await ProgressPhotoIndex.recordCaptured(owner(), _row('a'));
    await ProgressPhotoIndex.recordCaptured(owner(), _row('b'));
    await ProgressPhotoIndex.recordCaptured(
        owner(), _row('a', at: '2026-12-08T04:00:00.000Z'));

    final rows = ProgressPhotoIndex.read();
    expect([for (final r in rows) r['id']], ['a', 'b']);
    expect(rows.first['created_at'], '2026-12-08T04:00:00.000Z');
  });

  test('recordDeleted removes only that id', () async {
    await ProgressPhotoIndex.recordCaptured(owner(), _row('a'));
    await ProgressPhotoIndex.recordCaptured(owner(), _row('b'));
    expect(await ProgressPhotoIndex.recordDeleted(owner(), 'a'), isTrue);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['b']);
  });

  test('recordRefreshed replaces the whole list', () async {
    await ProgressPhotoIndex.recordCaptured(owner(), _row('old'));
    final rev = ProgressPhotoIndex.revision.value;
    expect(
        await ProgressPhotoIndex.recordRefreshed(
            owner(), [_row('x'), _row('y')], rev),
        isTrue);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['x', 'y']);
  });

  test('a refresh whose read began before a local write is skipped', () async {
    final revAtStart = ProgressPhotoIndex.revision.value;
    // The capture lands while the cloud read is still in flight.
    await ProgressPhotoIndex.recordCaptured(owner(), _row('fresh'));
    final revAfterCapture = ProgressPhotoIndex.revision.value;

    expect(
        await ProgressPhotoIndex.recordRefreshed(owner(), const [], revAtStart),
        isFalse);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['fresh']);
    expect(ProgressPhotoIndex.revision.value, revAfterCapture,
        reason: 'a skipped refresh bumps nothing (it cannot starve itself)');
  });

  // B-pass finding 3: a Hive `put` shows in the box only after its disk write,
  // so writers that are NOT awaited one after the other must still not lose
  // each other's change. These start the second call while the first one's
  // `put` is in flight.
  test('a refresh that arrives while a capture is still being written does '
      'not erase it', () async {
    final revAtStart = ProgressPhotoIndex.revision.value;
    final capture = ProgressPhotoIndex.recordCaptured(owner(), _row('fresh'));
    final refresh =
        ProgressPhotoIndex.recordRefreshed(owner(), const [], revAtStart);
    expect(await capture, isTrue);
    expect(await refresh, isFalse,
        reason: 'judged after the capture finished: the revision has moved');
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['fresh']);
  });

  test('two captures started together both land', () async {
    final a = ProgressPhotoIndex.recordCaptured(owner(), _row('a'));
    final b = ProgressPhotoIndex.recordCaptured(owner(), _row('b'));
    expect(await Future.wait([a, b]), [true, true]);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['b', 'a']);
  });

  test('a capture and a delete started together both apply, in order',
      () async {
    await ProgressPhotoIndex.recordCaptured(owner(), _row('old'));
    final add = ProgressPhotoIndex.recordCaptured(owner(), _row('new'));
    final del = ProgressPhotoIndex.recordDeleted(owner(), 'old');
    await Future.wait([add, del]);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['new']);
  });

  test('a write that fails does not block the ones queued behind it',
      () async {
    final ownerNow = owner();
    final refused = ProgressPhotoIndex.recordCaptured(null, _row('x'));
    final ok = ProgressPhotoIndex.recordCaptured(ownerNow, _row('y'));
    expect(await refused, isFalse);
    expect(await ok, isTrue);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['y']);
  });

  test('the index keeps at most maxRows, dropping the oldest', () async {
    final rows = [
      for (var i = 0; i < ProgressPhotoIndex.maxRows; i++) _row('r$i'),
    ];
    await ProgressPhotoIndex.recordRefreshed(
        owner(), rows, ProgressPhotoIndex.revision.value);
    expect(ProgressPhotoIndex.read().length, 400);

    await ProgressPhotoIndex.recordCaptured(owner(), _row('newest'));
    final after = ProgressPhotoIndex.read();
    expect(after.length, 400);
    expect(after.first['id'], 'newest');
    expect(after.last['id'], 'r398', reason: 'r399, the oldest, fell off');

    // A refresh longer than the cap is cut too.
    await ProgressPhotoIndex.recordRefreshed(owner(),
        [...rows, _row('extra')], ProgressPhotoIndex.revision.value);
    expect(ProgressPhotoIndex.read().length, 400);
  });

  test('no open session: nothing is written and nothing is bumped', () async {
    final rev = ProgressPhotoIndex.revision.value;
    expect(await ProgressPhotoIndex.recordCaptured(null, _row('a')), isFalse);
    expect(await ProgressPhotoIndex.recordDeleted(null, 'a'), isFalse);
    expect(await ProgressPhotoIndex.recordRefreshed(null, [_row('a')], rev),
        isFalse);
    expect(ProgressPhotoIndex.read(), isEmpty);
    expect(ProgressPhotoIndex.revision.value, rev);
  });

  test('the owner changed since the call started: nothing lands in the new '
      "owner's box", () async {
    // A's read / upload starts.
    final ownerA = owner();
    final rev = ProgressPhotoIndex.revision.value;
    expect(ownerA, kTestUserId);

    // A leaves, B's session opens on the same device.
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(_otherUser);
    expect(owner(), _otherUser);

    // A's late results arrive.
    expect(await ProgressPhotoIndex.recordCaptured(ownerA, _row('a')), isFalse);
    expect(await ProgressPhotoIndex.recordRefreshed(ownerA, [_row('a')], rev),
        isFalse);
    expect(await ProgressPhotoIndex.recordDeleted(ownerA, 'a'), isFalse);

    expect(ProgressPhotoIndex.read(), isEmpty,
        reason: "B's box holds none of A's rows");
    expect(ProgressPhotoIndex.revision.value, rev);
  });

  test('one revision bump per successful write', () async {
    final rev = ProgressPhotoIndex.revision.value;
    await ProgressPhotoIndex.recordCaptured(owner(), _row('a'));
    expect(ProgressPhotoIndex.revision.value, rev + 1);
    await ProgressPhotoIndex.recordDeleted(owner(), 'a');
    expect(ProgressPhotoIndex.revision.value, rev + 2);
    await ProgressPhotoIndex.recordRefreshed(owner(), [_row('b')], rev + 2);
    expect(ProgressPhotoIndex.revision.value, rev + 3);
  });

  test('the reader is total: a value of another shape reads as no rows',
      () async {
    await HiveService.instance.userBox.put('progress_photo_index', 'garbage');
    expect(ProgressPhotoIndex.read(), isEmpty);

    await HiveService.instance.userBox
        .put('progress_photo_index', [_row('a'), 'not a map', 7]);
    expect([for (final r in ProgressPhotoIndex.read()) r['id']], ['a']);
  });

  test('the reader is total with the session closed', () async {
    await ProgressPhotoIndex.recordCaptured(owner(), _row('a'));
    await HiveUserSession.closeAll();
    expect(ProgressPhotoIndex.read(), isEmpty);
  });
}
