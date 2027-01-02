// Plan scale1-telemetry-batching: the real wiring against a stub server.
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_queue.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_batcher.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_batching_start.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../helpers/dart_source_scan.dart';
import '../helpers/hive_test_setup.dart';
import '../sync/sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  var seen = 0; // the stub server keeps its requests across tests
  setUp(() async {
    await h.setUp();
    seen = h.server.requests.length;
    ErrorTelemetry.batcher = buildTelemetryBatcher();
  });
  tearDown(() async {
    ErrorTelemetry.batcher?.dispose();
    ErrorTelemetry.batcher = null;
    ErrorTelemetry.debugOnBreadcrumbForTests = null;
    await h.tearDown();
  });

  List<Map> queued() =>
      ((HiveService.instance.syncBox.get(TelemetryBatcher.storageKey)
                  as Map?)?['entries'] as List? ??
              [])
          .cast<Map>();

  test('many events make one insert, with the table\'s own columns', () async {
    await ErrorTelemetry.logEvent('paywall_shown', message: 'a');
    await ErrorTelemetry.logEvent('restore_step_done', message: 'debug');
    await ErrorTelemetry.recordNonFatal(StateError('x'), null, reason: 'r');
    expect(queued().map((e) => e['op_type']), ['paywall_shown', 'r']);
    // hasFreshToken needs a session, which the stub client has not: send the
    // queued rows through the wired `send` instead.
    final b = ErrorTelemetry.batcher!;
    final direct = TelemetryBatcher(
      box: b.box,
      enabled: b.enabled,
      liveUserId: b.liveUserId,
      hasFreshToken: () async => true,
      send: b.send,
      sendRefusalNotice: b.sendRefusalNotice,
      isHighPriority: b.isHighPriority,
      clean: b.clean,
      onInternalError: (e, st) => fail('$e'),
      fullLogging: b.fullLogging,
    );
    await direct.flush();
    direct.dispose();

    final writes = h.server.writesTo('client_errors');
    expect(writes, hasLength(1));
    expect(writes.single.query['on_conflict'], 'id');
    expect(writes.single.headers.toString(), contains('ignore-duplicates'));
    final rows = (writes.single.body! as List).cast<Map>();
    expect(rows, hasLength(2));
    expect(rows.first.keys.toSet(), {
      'id', 'user_id', 'op_type', 'error_code', 'error_message', //
      'retry_count', 'client_version', 'platform', 'event_at',
    });
    expect(rows.every((r) => r['user_id'] == kTestUserId), isTrue);
    expect(queued(), isEmpty);
    expect(h.server.requests.where((r) => r.path.contains('log-client-error')),
        isEmpty);
  });

  test('the kill switch leaves the queue empty', () async {
    await HiveService.instance.configBox.put('disable_telemetry_batching', true);
    await ErrorTelemetry.logEvent('paywall_shown');
    expect(queued(), isEmpty);
  });

  test('the breadcrumb is the name only', () async {
    final crumbs = <String>[];
    ErrorTelemetry.debugOnBreadcrumbForTests =
        (op, keys) => crumbs.add('$op $keys');
    await ErrorTelemetry.logEvent('upsert_user_saved_meals_success',
        message: 'name=my private meal');
    await ErrorTelemetry.logEvent('auth_sign_in_failed', message: 'secret');
    expect(crumbs, hasLength(2));
    expect(crumbs.join(), isNot(contains('private')));
    expect(crumbs.join(), isNot(contains('secret')));
    expect(crumbs[0], isNot(contains('last_failed_op')));
    expect(crumbs[1], contains('last_failed_op: auth_sign_in_failed'));
  });

  test('full logging follows the date on the account', () {
    final now = DateTime.utc(2026, 12, 21);
    expect(fullLoggingOn(null, now), isFalse);
    expect(fullLoggingOn({'debug_log_until': 'junk'}, now), isFalse);
    expect(fullLoggingOn({'debug_log_until': '2026-12-20T00:00:00Z'}, now), isFalse);
    expect(fullLoggingOn({'debug_log_until': '2026-12-22T00:00:00Z'}, now), isTrue);
  });

  int oldPathCalls() => h.server.requests
      .skip(seen)
      .where((r) => r.path.contains('log-client-error'))
      .length;

  const rowError = PostgrestException(
      message: 'bad row',
      code: '23514',
      details: 'Failing row contains (1, my private chat).');

  test('a sync failure is one queued row, redacted, and no old call', () async {
    await SyncService.instance.debugReportSyncFailure('upsert_x', rowError);
    expect(queued().map((e) => e['op_type']), ['upsert_x']);
    expect(queued().single['uid'], kTestUserId);
    expect('${queued().single}', isNot(contains('private')));
    expect(oldPathCalls(), 0);
  });

  test('a caught error is redacted in the queue too', () async {
    await ErrorTelemetry.recordNonFatal(rowError, null, reason: 'caught');
    expect(queued().single['op_type'], 'caught');
    expect('${queued().single}', isNot(contains('private')));
    expect(oldPathCalls(), 0);
  });

  final deadOp = PendingSyncOp(
    id: 'x',
    opType: 'upsert_y',
    payload: const {},
    retryCount: 5,
    firstAttemptAt: DateTime.utc(2026, 12, 21),
    lastErrorCode: 'E',
    lastErrorMessage: rowError.toString(),
  );

  test('a dead letter is one queued row and no old call', () async {
    await SyncService.instance.debugSendDeadLetterTelemetry(deadOp);
    expect(queued().map((e) => e['op_type']), ['upsert_y']);
    expect(queued().single['retry_count'], 5);
    expect('${queued().single}', isNot(contains('private')));
    expect(oldPathCalls(), 0);
  });

  test('switched off, both take the old path', () async {
    await HiveService.instance.configBox.put('disable_telemetry_batching', true);
    await SyncService.instance.debugReportSyncFailure('upsert_x', rowError);
    await SyncService.instance.debugSendDeadLetterTelemetry(deadOp);
    expect(queued(), isEmpty);
    expect(oldPathCalls(), 2);
  });

  test('an error whose toString throws does not reach the caller', () async {
    await ErrorTelemetry.recordNonFatal(_Unprintable(), null, reason: 'odd');
    expect(queued().single['op_type'], 'odd');
  });

  test('hiding and pausing the app each send', () async {
    startTelemetryBatching();
    ErrorTelemetry.batcher?.dispose();
    final spy = _FlushSpy(buildTelemetryBatcher());
    ErrorTelemetry.batcher = spy;
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(spy.forced, 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(spy.forced, 1);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(spy.forced, 2);
    for (final back in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(back);
    }
  });

  // Text scans: Crashlytics is absent in tests and the sign-out needs a real
  // session. The 2 s bound itself is tested in telemetry_batcher_test.
  String code(String path) => stripDartComments(File(path).readAsStringSync());

  test('sign-out starts a send, then waits for it before the wipe', () {
    final src = code('lib/features/auth/providers/auth_provider.dart');
    final signedOut = src.indexOf("logEvent('auth_signed_out'");
    expect(src.substring(signedOut, signedOut + 300),
        contains('unawaited(ErrorTelemetry.batcher?.flush(force: true)'));
    final teardown = src.substring(src.indexOf('_teardown(TeardownGate gate)'));
    final flush =
        teardown.indexOf('await ErrorTelemetry.batcher?.flushBeforeWipe();');
    expect(flush, greaterThan(0));
    expect(flush, lessThan(teardown.indexOf('.clearAllData(')));
  });

  test('checkAndSync sends what is queued', () {
    final src = code('lib/core/services/sync_service.dart');
    final body = src.substring(src.indexOf('Future<void> checkAndSync() async'));
    final flush = body.indexOf('unawaited(ErrorTelemetry.batcher?.flush()');
    expect(flush, greaterThan(0));
    expect(flush, lessThan(body.indexOf('await _restoreIfNeeded(')));
  });

  test('Crashlytics gets the name; the console gets text in debug only', () {
    final src = code('lib/core/services/error_telemetry.dart');
    expect('crashlytics.log('.allMatches(src), hasLength(1));
    expect(src, contains('crashlytics.log(opType)'));
    expect(src, contains(r"if (kDebugMode) debugPrint('[event] $opType"));
    expect("debugPrint('[event]".allMatches(src), hasLength(1));
  });
}

class _Unprintable implements Exception {
  @override
  String toString() => throw StateError('no text');
}

class _FlushSpy extends TelemetryBatcher {
  _FlushSpy(TelemetryBatcher b)
      : super(
          box: b.box,
          enabled: b.enabled,
          liveUserId: b.liveUserId,
          hasFreshToken: b.hasFreshToken,
          send: b.send,
          sendRefusalNotice: b.sendRefusalNotice,
          isHighPriority: b.isHighPriority,
          clean: b.clean,
          onInternalError: b.onInternalError,
          fullLogging: b.fullLogging,
        );
  int forced = 0;
  @override
  Future<void> flush({bool force = false}) async {
    if (force) forced++;
  }
}
