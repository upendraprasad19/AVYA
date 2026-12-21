// Plan scale1-telemetry-batching: the real wiring against a stub server.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_batcher.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_batching_start.dart';

import '../helpers/hive_test_setup.dart';
import '../sync/sync_domain_skip_harness.dart';

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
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
    await ErrorTelemetry.logEvent('restore_op_done', message: 'debug');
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

  test('sign-out sends the queue before the wipe, at most 2 s', () {
    final src =
        File('lib/features/auth/providers/auth_provider.dart').readAsStringSync();
    final teardown = src.substring(src.indexOf('_teardown(TeardownGate gate)'));
    final flush = teardown.indexOf('?.flush(force: true)');
    expect(flush, greaterThan(0));
    expect(flush, lessThan(teardown.indexOf('.clearAllData(')));
    expect(teardown.substring(flush, flush + 120), contains('seconds: 2'));
  });
}
