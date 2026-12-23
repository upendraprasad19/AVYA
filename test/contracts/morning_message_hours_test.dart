// OI-737: the hours the Notifications screen states are those of the two crons
// that send the morning message.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/notification_rows_copy.dart';
import 'package:icanbefitter/features/profile/services/morning_message_hours.dart';

import '../helpers/cron_job_body_reader.dart';

/// The IST minutes of the day a `*/15 H1-H2 * * *` UTC job runs at.
Set<int> _istMinutes(String cadence) {
  final m = RegExp(r'^\*/15 (\d+)-(\d+) \* \* \*$').firstMatch(cadence);
  expect(m, isNotNull, reason: 'not read by this test: $cadence');
  return {
    for (var h = int.parse(m!.group(1)!); h <= int.parse(m.group(2)!); h++)
      for (var q = 0; q < 60; q += 15) (h * 60 + q + 330) % 1440,
  };
}

void main() {
  test('a wake-up time gets a message when its quarter hour has a run', () {
    final runs = {
      for (final job in [
        'morning_alert_deliver_late',
        'morning_alert_deliver_early',
      ])
        ..._istMinutes(latestCronJobBody(job).cadence),
    };
    expect(runs, isNotEmpty);
    for (var wake = 0; wake < 1440; wake++) {
      expect(morningMessageReaches(wake), runs.contains(wake - wake % 15),
          reason: 'wake-up at minute $wake');
    }
  });

  test('the line says those hours', () {
    String said(int minute) {
      final h = minute ~/ 60;
      return '${h > 12 ? h - 12 : h}:${(minute % 60).toString().padLeft(2, '0')} '
          '${h < 12 ? 'AM' : 'PM'}';
    }

    expect(
        NotificationRowsCopy.morningOutside,
        endsWith('from ${said(kMorningMessageFrom)} to '
            '${said(kMorningMessageTo)}.'));
  });
}
