@Timeout(Duration(minutes: 2))
library;

// OI-559 — the re-send queue for failed error reports, driven through the real
// SyncService against a stub Edge Function. The queue's own rules are in
// telemetry_resend_queue_behavioral_test.dart.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _queueKey = 'pending_telemetry_failures';
const _otherUser = '9c1d7e22-0000-4000-8000-000000000002';
const _inserted = StubRpcReply(200, {'ok': true, 'priority_lane': 'low'});
const _outage = StubRpcReply(500, {'error': 'stub outage'});

List<Map> _queued() =>
    (HiveService.instance.syncBox.get(_queueKey) as List?)?.cast<Map>().toList() ??
    <Map>[];

void main() {
  final h = SyncHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  void reply(StubRpcReply r) {
    h.server.functionResponders['log-client-error'] = (_) => r;
  }

  /// Only this test's reports: other telemetry posts to the same function.
  List<Map> posts(String opType) => [
        for (final r in h.server.requests)
          if (r.functionName == 'log-client-error' &&
              r.body is Map &&
              (r.body! as Map)['op_type'] == opType)
            r.body! as Map,
      ];

  Future<void> fail(String opType, {int retryCount = 0}) =>
      SyncService.instance.reportSyncFailure(
        opType: opType,
        error: const FormatException('boom'),
        retryCount: retryCount,
      );

  test('a re-send that fails leaves the report in the queue', () async {
    await HiveService.instance.syncBox.put(_queueKey, [
      {
        'op_type': 'upsert_water',
        'error': 'SocketException: offline',
        'queued_at': '2026-11-30T10:00:00.000',
      },
    ]);
    reply(_outage);

    await SyncService.instance.drainTelemetryQueue();

    final left = _queued();
    expect(left, hasLength(1),
        reason: 'the re-send failed, so the report must still be queued');
    expect(left.single['op_type'], 'upsert_water');
    expect(left.single['error'], 'SocketException: offline');
    expect(left.single['queued_at'], '2026-11-30T10:00:00.000',
        reason: 'the original queue time must survive a failed re-send');
  });

  test('a failed live post is queued with its type and origin, and re-sent '
      'with them', () async {
    reply(_outage);

    await fail('oi559_live', retryCount: 2);

    final entry = _queued().single;
    expect(entry['error_code'], 'FormatException');
    expect(entry['retry_count'], 2);
    expect(entry['uid'], kTestUserId);
    expect(entry['signed_out'], false);
    expect(entry['client_version'], '${AppConstants.appVersion}+dev');
    expect(entry['queued_at'], endsWith('Z'));

    h.server.clear();
    reply(_inserted);
    await SyncService.instance.drainTelemetryQueue();

    final body = posts('oi559_live').single;
    expect(body['error_code'], 'FormatException');
    expect(body['retry_count'], 2);
    expect(body['client_version'], '${AppConstants.appVersion}+dev');
    final stamp = (entry['queued_at'] as String).substring(0, 19);
    expect(body['error_message'],
        'FormatException: boom [re-sent; queued ${stamp}Z]');
    expect(_queued(), isEmpty);
  });

  test('the owner is read before the post, not after it fails', () async {
    h.server.functionResponders['log-client-error'] = (_) async {
      HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
      return _outage;
    };

    await fail('oi559_switch_during_post');

    expect(_queued().single['uid'], kTestUserId);
  });

  test('a report raised after sign-out stays with the account it came from',
      () async {
    HiveUserSession.debugCurrentUidResolverForTests = () => null;
    reply(_outage);

    await fail('oi559_signed_out');

    expect(_queued().single['uid'], kTestUserId);
    expect(_queued().single['signed_out'], true);

    HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
    h.server.clear();
    reply(_inserted);
    await SyncService.instance.drainTelemetryQueue();

    expect(posts('oi559_signed_out'), isEmpty);
    expect(_queued(), hasLength(1));
  });

  test('a live post the server rate-limits is not queued', () async {
    reply(const StubRpcReply(200, {'ok': true, 'rate_limited': true}));

    await fail('oi559_rate_limited');

    expect(posts('oi559_rate_limited'), hasLength(1));
    expect(_queued(), isEmpty);
  });

  test('the production post counts only a real insert', () async {
    reply(_outage);
    await fail('oi559_confirm');

    h.server.clear();
    reply(const StubRpcReply(200, {'ok': true, 'rate_limited': true}));
    await SyncService.instance.drainTelemetryQueue();

    expect(posts('oi559_confirm'), hasLength(1));
    expect(_queued(), hasLength(1));
  });

  test('a dropped connection keeps the report, and a re-send adds no copy',
      () async {
    reply(_outage);
    await fail('oi559_transport');

    reply(const StubRpcReply(200, null, dropConnection: true));
    await SyncService.instance.drainTelemetryQueue();

    expect(_queued(), hasLength(1));
  });

  group('kill switch', () {
    test('engaged: the old queue shape and the old drain', () async {
      await HiveService.instance.configBox
          .put('disable_telemetry_resend_fix', true);
      reply(_outage);

      await fail('oi559_legacy');

      expect(_queued().single.keys.toSet(), {'op_type', 'error', 'queued_at'});

      await SyncService.instance.drainTelemetryQueue();

      expect(_queued(), isEmpty,
          reason: 'the old drain loses a report whose re-send fails');
    });

    test('is off by default, and an unreadable box leaves the fix on',
        () async {
      expect(SyncFlags.telemetryResendFixEnabled, isTrue);
      await HiveService.instance.configBox.close();

      expect(SyncFlags.telemetryResendFixEnabled, isTrue);
    });
  });

  // PRESENCE only: refreshFromSupabase needs a live Supabase session.
  group('subscription refresh failures have one report (presence)', () {
    final source = File('lib/core/services/subscription_service.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//[^\n]*'), '');

    test('no second, always-refused post', () {
      expect(source, isNot(contains('log-client-error')));
    });

    test('the remaining report still reaches client_errors', () {
      final call = RegExp(
        r"recordNonFatal\(e, st,\s*reason: 'subscription_refresh_from_supabase'\)\)",
      );
      expect(call.allMatches(source), hasLength(1),
          reason: 'with no skipServerPost, so the server leg runs');
    });
  });
}
