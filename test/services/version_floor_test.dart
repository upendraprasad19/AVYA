// Whether this build is too old for our servers
// (docs/plans/android-update-prompt.md). Only an answer of this run may close
// the app.

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/version_floor.dart';

class _Server implements HttpClientAdapter {
  _Server([this.status = 200]);
  final int status;
  RequestOptions? asked;
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    asked = options;
    return ResponseBody.fromString(
        jsonEncode([
          {'min_supported_build': 60}
        ]),
        status,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late DateTime now;
  late int asked, told;
  late Future<int?> Function() answer;
  var onScreen = true;
  setUp(() {
    now = DateTime.utc(2031, 1, 1);
    asked = told = 0;
    onScreen = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  VersionFloor make({int? own = 54}) => VersionFloor(
        ownBuild: () => own,
        clock: () => now,
        onScreen: () => onScreen,
        read: () {
          asked++;
          return answer();
        },
      )..addListener(() => told++);

  test('older than the floor closes; the floor itself and newer do not',
      () async {
    for (final (floor, closed) in [(55, true), (54, false), (0, false)]) {
      answer = () async => floor;
      final f = make();
      await f.check();
      expect(f.tooOld, closed, reason: '$floor');
    }
  });

  test('no answer, a failure, an unknown own build: open', () async {
    for (final a in <Future<int?> Function()>[
      () async => null,
      () => Future.error('offline'),
    ]) {
      answer = a;
      final f = make();
      await f.check();
      expect(f.tooOld, isFalse);
    }
    answer = () async => 99;
    final f = make(own: null);
    await f.check();
    expect(f.tooOld, isFalse);
  });

  test('only one well-formed row is an answer', () {
    expect(floorFrom(200, [{'min_supported_build': 7}]), 7);
    for (final junk in <Object?>[
      null,
      '',
      {'min_supported_build': 7},
      [{'min_supported_build': '7'}],
      [{'min_supported_build': null}],
      [{'min_supported_build': -1}],
      [{'min_supported_build': 7}, {'min_supported_build': 8}],
    ]) {
      expect(floorFrom(200, junk), isNull, reason: '$junk');
    }
  });

  test('a rule that is gone shuts nobody out', () {
    expect(floorFrom(200, <Object>[]), 0);
    expect(floorFrom(404, {'code': 'PGRST205'}), 0);
  });

  test('the own build is the number after the plus', () {
    expect(buildNumberOf('1.0.0+54'), 54);
    expect(buildNumberOf('1.0.0'), isNull);
    expect(buildNumberOf('1.0.0+x'), isNull);
    expect(buildNumberOf(AppConstants.appVersion), isNotNull);
  });

  test('a lower floor opens again; no answer changes nothing', () async {
    final f = make();
    answer = () async => 60;
    await f.check();
    now = now.add(const Duration(minutes: 10));
    answer = () => Future.error('offline');
    await f.check();
    expect((f.tooOld, told), (true, 1));
    now = now.add(const Duration(minutes: 1));
    answer = () async => null;
    await f.check();
    expect((f.tooOld, told), (true, 1));
    now = now.add(const Duration(minutes: 1));
    answer = () async => 0;
    await f.check();
    expect((f.tooOld, told), (false, 2));
  });

  test('rests ten minutes after an answer, one after none', () async {
    final f = make();
    answer = () async => null;
    await f.check();
    now = now.add(const Duration(seconds: 59));
    await f.check();
    expect(asked, 1);
    now = now.add(const Duration(seconds: 1));
    answer = () async => 0;
    await f.check();
    now = now.add(const Duration(minutes: 9, seconds: 59));
    await f.check();
    expect(asked, 2);
    now = now.add(const Duration(seconds: 1));
    await f.check();
    expect(asked, 3);
  });

  test('one question at a time', () async {
    final gate = Completer<int?>();
    answer = () => gate.future;
    final f = make();
    final first = f.check();
    await f.check();
    expect(asked, 1);
    gate.complete(0);
    await first;
  });

  testWidgets('a question that hangs is given up; every hour in front it asks '
      'again, in the background it does not', (tester) async {
    answer = () => Completer<int?>().future;
    final f = make();
    f.start();
    await tester.pump(const Duration(seconds: 5));
    now = now.add(const Duration(hours: 1));
    answer = () async => 60;
    await tester.pump(const Duration(hours: 1));
    expect((asked, f.tooOld), (2, true));
    onScreen = false;
    now = now.add(const Duration(hours: 1));
    await tester.pump(const Duration(hours: 1));
    expect(asked, 2);
    onScreen = true;
    f.stop();
    now = now.add(const Duration(hours: 1));
    await tester.pump(const Duration(hours: 1));
    expect(asked, 2);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('never on iOS', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    answer = () async => 99;
    final f = make()..start();
    await f.check();
    await tester.pump(const Duration(hours: 2));
    expect((asked, f.tooOld), (0, false));
    debugDefaultTargetPlatformOverride = null;
  });

  test('asks for the users\u2019 row with the public key and no user', () async {
    final server = _Server();
    final floor = await readVersionFloor(
        dio: Dio(BaseOptions(baseUrl: 'https://x.test'))
          ..httpClientAdapter = server);
    expect(floor, 60);
    expect(server.asked!.path, endsWith('/rest/v1/app_version_policy'));
    expect(server.asked!.queryParameters,
        {'select': 'min_supported_build', 'platform': 'eq.android'});
    final names = server.asked!.headers.keys.map((k) => k.toLowerCase());
    expect(names, contains('apikey'));
    expect(names, isNot(contains('authorization')));
  });

  test('a table that is gone is an answer, a server in trouble is none',
      () async {
    Future<int?> from(int status) => readVersionFloor(
        dio: Dio(BaseOptions(baseUrl: 'https://x.test'))
          ..httpClientAdapter = _Server(status));
    expect(await from(404), 0);
    for (final trouble in [401, 500, 503]) {
      await expectLater(from(trouble), throwsA(isA<DioException>()));
    }
  });
}
