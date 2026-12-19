// Landing 2b: the `schedule_template` preview lists date -> template, and a
// row that will not be written says WHY. Before, every skipped row was badged
// SKIP (DONE), and the header promised an "N-day template".
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/models/tool_intent.dart';
import 'package:icanbefitter/features/ai_coach/services/schedule_template_planner.dart';
import 'package:icanbefitter/features/ai_coach/widgets/diff_preview/schedule_template_diff.dart';

import '../features/train/log_exercise/card_harness.dart';

String _day(int offset) => istDateStr(nowWall().add(Duration(days: offset)));

Future<void> _seed(WidgetTester tester) => tester.runAsync(() async {
      final box = HiveService.instance.workoutBox;
      await box.clear();
      for (final name in ['Push', 'Pull']) {
        await box.put('tmpl_$name', {
          'id': 'tmpl_$name',
          'type': 'template',
          'name': 'PPL - $name',
          'exercises': const <Map<String, dynamic>>[],
        });
      }
      await box.put('schedule_${_day(2)}', {
        'date': _day(2),
        'type': 'workout',
        'workout_name': 'Old Legs',
        'status': 'completed',
      });
      await box.put('schedule_${_day(1)}', {
        'date': _day(1),
        'type': 'workout',
        'workout_name': 'Old Upper',
        'status': 'planned',
      });
    });

Future<void> _pump(WidgetTester tester, String id, Map<String, dynamic> payload) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ScheduleTemplateDiff(
          intent: ToolIntent(
            id: id,
            type: 'schedule_template',
            payload: payload,
            confirmationClass: ConfirmationClass.destructive,
            previewSummary: 'preview',
            createdAt: DateTime.now(),
          ),
        ),
      ),
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  testWidgets('each date shows its own template; every row that will not be '
      'written carries its own badge and reason', (tester) async {
    await ensureHive(tester);
    await _seed(tester);
    await _pump(tester, 'd_rows', {
      'assignments': [
        {'template_id': 'tmpl_Push', 'date': _day(1)}, // replaces Old Upper
        {'template_id': 'tmpl_Pull', 'date': _day(2)}, // completed
        {'template_id': 'tmpl_gone', 'date': _day(3)}, // template missing
        {'template_id': 'tmpl_Pull', 'date': _day(-1)}, // past
        {'template_id': 'tmpl_Pull', 'date': _day(4)}, // plain assign
        {'template_id': 'tmpl_Push', 'date': _day(4)}, // the date again
      ],
    });

    expect(tester.takeException(), isNull);
    // Header: no group promise, the real counts.
    expect(find.text('3 templates'), findsOneWidget);
    expect(find.text('2 of 5 dates will be scheduled'), findsOneWidget);
    expect(find.textContaining('-day template'), findsNothing);
    expect(find.text('1 completed day skipped'), findsOneWidget);
    expect(
        find.text('1 day left out: the template is no longer in your library'),
        findsOneWidget);
    expect(find.text('1 day left out: already passed'), findsOneWidget);
    expect(
        find.text('1 entry was left out (not readable, or a date listed twice)'),
        findsOneWidget);

    // Rows: each its own template name and badge.
    expect(find.text('PPL - Push'), findsOneWidget);
    expect(find.text('PPL - Pull'), findsNWidgets(3));
    expect(find.text('Template not found'), findsOneWidget);
    expect(find.text('REPLACES'), findsOneWidget);
    expect(find.text('was: Old Upper'), findsOneWidget);
    expect(find.text('SKIP (DONE)'), findsOneWidget);
    expect(find.text('completed: Old Legs'), findsOneWidget);
    expect(find.text('NOT FOUND'), findsOneWidget,
        reason: 'pre-fix: SKIP (DONE) for a template that is gone');
    expect(find.text('this template is no longer in your library'),
        findsOneWidget);
    expect(find.text('PAST'), findsOneWidget);
    expect(find.text('this day has passed'), findsOneWidget);
    expect(find.text('ASSIGN'), findsOneWidget);

    // What APPLY will write: exactly the two rows that are not skipped.
    expect(ScheduleTemplatePlanner.instance.getCachedAssignments('d_rows'), [
      (date: _day(1), templateId: 'tmpl_Push'),
      (date: _day(4), templateId: 'tmpl_Pull'),
    ]);
  });

  testWidgets('one template on several dates is titled by its name',
      (tester) async {
    await ensureHive(tester);
    await _seed(tester);
    await _pump(tester, 'd_one', {
      'template_id': 'tmpl_Pull',
      'dates': [_day(4), _day(5)],
    });
    expect(find.text('PPL - Pull'), findsNWidgets(3),
        reason: 'the title and one per row');
    expect(find.text('2 of 2 dates will be scheduled'), findsOneWidget);
  });

  // B-pass seat A finding 5: the header's plural follows the number of DATES
  // in the request, not the number that will be written.
  testWidgets('one of three dates written reads "1 of 3 dates"', (tester) async {
    await ensureHive(tester);
    await _seed(tester);
    await _pump(tester, 'd_plural', {
      'assignments': [
        {'template_id': 'tmpl_Push', 'date': _day(4)},
        {'template_id': 'tmpl_gone', 'date': _day(5)},
        {'template_id': 'tmpl_Pull', 'date': _day(-1)},
      ],
    });
    expect(find.text('1 of 3 dates will be scheduled'), findsOneWidget);
  });

  testWidgets('a request with no readable entry says so, and still caches so '
      'APPLY can answer in the same words', (tester) async {
    await ensureHive(tester);
    await _seed(tester);
    await _pump(tester, 'd_unreadable', {
      'assignments': [
        {'template_id': '', 'date': _day(1)},
      ],
    });
    expect(find.text(kScheduleTemplateUnreadable), findsOneWidget);
    expect(find.textContaining('Could not compute schedule'), findsNothing);
    expect(ScheduleTemplatePlanner.instance.getCachedAssignments('d_unreadable'),
        isEmpty,
        reason: 'pre-fix nothing was cached and APPLY said "Open the diff '
            'preview first"');
    expect(
        ScheduleTemplatePlanner.instance
            .getCachedPlan('d_unreadable')!
            .nothingToScheduleText,
        kScheduleTemplateUnreadable);
  });
}
