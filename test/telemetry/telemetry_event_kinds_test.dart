// Plan scale1-telemetry-batching 3.1: every logEvent name is classified, and no
// fault signal is classed as a debug event (debug events are not sent).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_event_kinds.dart';

/// Sites whose first argument is chosen at run time, with every plain name it
/// can take. A name built from a value (`tool_dispatch_...`) is unknown, so it
/// is an error by design.
const _runtimeSites = <String, List<String>>{
  'lib/shared/widgets/paywall_sheet.dart': [
    'paywall_play_shown',
    'play_billing_key_missing',
  ],
  'lib/core/services/sync_service.dart': [
    'nslot_push_gated_not_rebaselined',
    'nslot_rebaseline_resumed',
  ],
};

void main() {
  final sources = {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.dart'))
        f.path.replaceAll('\\', '/'): f.readAsStringSync(),
  };

  test('every literal event name in lib/ is in a list', () {
    final site = RegExp(r"logEvent\(\s*'(\w+)'\s*[,)]");
    final names = {
      for (final s in sources.values)
        for (final m in site.allMatches(s)) m[1]!,
    };
    expect(names.length, greaterThan(200), reason: 'the scan must find the sites');
    final known = {...kDebugEvents, ...kProductEvents, ...kErrorEvents};
    expect(names.difference(known), isEmpty,
        reason: 'add the name to telemetry_event_kinds.dart');
  });

  test('the runtime-chosen names exist and none is a debug event', () {
    _runtimeSites.forEach((_, names) {
      for (final n in names) {
        expect(sources.values.any((s) => s.contains("'$n'")), isTrue, reason: n);
        expect(kindOf(n), isNot(TelemetryKind.debug), reason: n);
      }
    });
  });

  test('the lists do not overlap', () {
    expect(kDebugEvents.intersection(kProductEvents), isEmpty);
    expect(kDebugEvents.intersection(kErrorEvents), isEmpty);
    expect(kProductEvents.intersection(kErrorEvents), isEmpty);
  });

  test('no debug name is a failure name or high priority', () {
    final failure = RegExp(
        'fail|error|crash|fallback|unknown|exception|timeout|denied|_null');
    for (final n in kDebugEvents) {
      expect(failure.hasMatch(n), isFalse, reason: n);
      expect(ErrorTelemetry.isHighPriorityOpType(n), isFalse, reason: n);
    }
  });

  test('signals of a silent fault are still sent', () {
    for (final n in [
      'restore_started',
      'restore_op_done',
      'edge_function_storage_race_retry',
      'restore_completed',
      'phase_reconcile_skipped_advance_busy',
      'splash_late_tail_skipped',
      'exlog_no_aggregate_signal',
      'subscription_refresh_expired_state',
      'edge_function_no_retry_quota_call',
      'edge_function_cold_start_retry',
      'streak_reckon_withheld',
      'l2_custom_repair_withheld',
      'rank_write_skipped',
    ]) {
      expect(kindOf(n), TelemetryKind.product, reason: n);
    }
  });

  test('unknown is an error; a failed restore is an error', () {
    expect(kindOf('never_seen_before'), TelemetryKind.error);
    expect(kindOf('restore_completed', message: 'status=failed total_ms=1'),
        TelemetryKind.error);
    expect(kindOf('restore_completed', message: 'status=partial total_ms=1'),
        TelemetryKind.error);
    expect(kindOf('restore_completed', message: 'status=success'),
        TelemetryKind.product);
  });
}
