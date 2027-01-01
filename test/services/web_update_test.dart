// The web build's own id against the one that is live
// (docs/plans/web-update-bar.md).

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/web_update.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../helpers/hive_test_setup.dart';

const _mine = '0123456789abcdef';
const _newer = 'fedcba9876543210';
String _file(String id) => '{"id":"$id"}\n';

void main() {
  late Directory dir;
  late DateTime now;
  late int asked;
  setUpAll(() async => dir = await setUpHiveForTests());
  tearDownAll(() => tearDownHiveForTests(dir));
  setUp(() async {
    now = DateTime.utc(2031, 3, 4, 6);
    asked = 0;
    await HiveService.instance.configBox.delete(WebUpdate.dismissedOnKey);
  });
  tearDown(resetTestClock);

  WebUpdate make(Future<String?> Function() answer, {String id = _mine}) =>
      WebUpdate(
        ownId: id,
        clock: () => now,
        fetch: () {
          asked++;
          return answer();
        },
      );

  test('the marker file is an id, and everything else is nothing', () {
    expect(buildIdFrom(_file(_mine)), _mine);
    for (final other in [
      null,
      '',
      '<!DOCTYPE html><html></html>',
      '[]',
      '"$_mine"',
      '{}',
      '{"id":5}',
      '{"id":""}',
      '{"id":"not-an-id"}',
      '{"id":"${_mine}0"}',
    ]) {
      expect(buildIdFrom(other), isNull, reason: '$other');
    }
  });

  test('the same id is no news, another one is, once', () async {
    final same = make(() async => _file(_mine));
    await same.check();
    expect(same.showable, isFalse);

    final old = make(() async => _file(_newer));
    var told = 0;
    old.addListener(() => told++);
    await old.check();
    expect(old.showable, isTrue);
    now = now.add(const Duration(hours: 1));
    await old.check();
    expect((told, asked), (1, 2));
  });

  test('an answer rests the question for five minutes, a failure for one',
      () async {
    Future<String?> Function() answer = () => Future.error('offline');
    final u = make(() => answer());
    await u.check();
    answer = () async => '<html></html>';
    now = now.add(const Duration(seconds: 59));
    await u.check();
    expect(asked, 1);
    now = now.add(const Duration(seconds: 1));
    await u.check();
    expect((asked, u.showable), (2, false));
    now = now.add(const Duration(minutes: 1));

    answer = () async => _file(_mine);
    await u.check();
    answer = () async => _file(_newer);
    now = now.add(const Duration(minutes: 4, seconds: 59));
    await u.check();
    expect((asked, u.showable), (3, false));
    now = now.add(const Duration(seconds: 1));
    await u.check();
    expect((asked, u.showable), (4, true));
  });

  test('one question at a time', () async {
    final gate = Completer<String?>();
    final u = make(() => gate.future);
    final first = u.check();
    await u.check();
    expect(asked, 1);
    gate.complete(_file(_mine));
    await first;
  });

  test('a build without an id never asks', () async {
    await make(() async => _file(_newer), id: '').check();
    expect(asked, 0);
    expect(WebUpdate.instance.ownId, isEmpty);
  });

  test('closed: gone until the next day in India', () async {
    final u = make(() async => _file(_newer));
    await u.check();
    // 23:50 in India, still the 4th in UTC on both sides of its midnight.
    setTestClockTo(DateTime.utc(2031, 3, 4, 18, 20));
    u.dismiss();
    expect(u.showable, isFalse);
    expect(HiveService.instance.configBox.get(WebUpdate.dismissedOnKey),
        '2031-03-04');
    setTestClockTo(DateTime.utc(2031, 3, 4, 18, 40));
    expect(u.showable, isTrue);
  });
}
