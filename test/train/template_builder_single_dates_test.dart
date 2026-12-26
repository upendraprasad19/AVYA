// OI-771 (diagnose 6d2f94): saving an edited template takes it off every day it
// is planned on and puts it back on its days of the week. A date it got one by
// one (SCHEDULE) was wiped by that. It keeps the template, with the new content.
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_assign_copy.dart';
import 'package:icanbefitter/core/services/template_service.dart';
import 'package:icanbefitter/features/train/screens/template_builder_screen.dart';

import '../features/train/log_exercise/card_harness.dart';

const _id = 'tmpl_mine';
const _exercises = <Map<String, dynamic>>[
  {'exercise_id': 'E1', 'exercise_name': 'Barbell Bench Press', 'sets': 3, 'reps': '8'},
];

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The first two dates after today, on two different days of the week.
DateTime _ahead(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
}

Map<String, dynamic> _template({Object? assignedDays}) => {
      'id': _id,
      'type': 'template',
      'name': 'Saturday quick',
      'exercises': _exercises,
      'exercise_count': 1,
      'assigned_days': ?assignedDays,
    };

Map _row(DateTime d) =>
    HiveService.instance.workoutBox.get('schedule_${_dateKey(d)}') as Map? ??
    const {};

void main() {
  tearDownAll(closeHive);

  testWidgets('fonts degrade before any Hive mock', renderFontsFirst);

  Future<void> open(WidgetTester tester,
      {required Object? assignedDays, required List<DateTime> plannedOn}) async {
    await ensureHive(tester);
    SyncService.pausedForSimulation = true;
    addTearDown(() => SyncService.pausedForSimulation = false);
    await tester.runAsync(() async {
      final box = HiveService.instance.workoutBox;
      await box.clear();
      await box.put(_id, _template(assignedDays: assignedDays));
      for (final d in plannedOn) {
        await box.put('schedule_${_dateKey(d)}', {
          'date': _dateKey(d),
          'type': 'custom_template',
          'template_id': _id,
          'workout_name': 'Saturday quick',
          'status': 'planned',
          'exercises': _exercises,
        });
      }
    });
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => TemplateBuilderScreen(editData: {
          'templateId': _id,
          'templateData': _template(assignedDays: assignedDays),
        }),
      ),
      GoRoute(path: '/train', builder: (_, _) => const Text('TRAIN TAB')),
    ]);
    await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)));
    await tester.pump();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, 'Saturday long');
    await tester.pump();
    await tapWithRealIo(tester, find.text('SAVE'));
    await pumpUntilRealIoDone(
        tester, () => find.text('TRAIN TAB').evaluate().isNotEmpty,
        what: 'the save');
  }

  testWidgets('a date planned one by one keeps the template, with its new name',
      (tester) async {
    final single = _ahead(2);
    await open(tester, assignedDays: null, plannedOn: [single]);
    await save(tester);

    expect(_row(single)['template_id'], _id,
        reason: 'before, the save wiped the date');
    expect(_row(single)['workout_name'], 'Saturday long');
    expect((HiveService.instance.workoutBox.get(_id) as Map)['assigned_days'],
        isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a day of the week that was taken away is off the calendar; a '
      'single date beside it stays', (tester) async {
    final weekly = _ahead(1);
    final single = _ahead(3);
    await open(tester,
        assignedDays: [weekly.weekday], plannedOn: [weekly, single]);
    const labels = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    await tester.tap(find.text(labels[weekly.weekday - 1]));
    await tester.pump();
    await save(tester);

    expect((_row(weekly)['template_id'], _row(weekly)['type']), (null, 'rest'),
        reason: 'a rest day in its place: a missing row would come back');
    expect(_row(single)['template_id'], _id);
    expect((HiveService.instance.workoutBox.get(_id) as Map)['assigned_days'],
        isEmpty,
        reason: 'the last day taken away is stored as taken away');
  });

  testWidgets('no date after the end of the plan; one of its days beyond four '
      'weeks stays', (tester) async {
    final weekly = _ahead(1);
    final far = _ahead(29);
    await open(tester, assignedDays: [weekly.weekday], plannedOn: [weekly, far]);
    Future<List<DateTime>?> dates(DateTime end) => tester.runAsync(() async {
          await HiveService.instance.userBox
              .put('plan_end_date', end.toIso8601String());
          return TemplateService.instance.datesForSave(_id,
              daysBefore: {weekly.weekday}, days: {weekly.weekday});
        });

    expect(await dates(_ahead(30)), contains(far));
    expect(await dates(_ahead(10)), [weekly, _ahead(8)]);
    await tester
        .runAsync(() => HiveService.instance.userBox.delete('plan_end_date'));
  });

  testWidgets('a day of the week that stays is planned again', (tester) async {
    final weekly = _ahead(1);
    await open(tester, assignedDays: [weekly.weekday], plannedOn: [weekly]);
    await save(tester);

    expect(_row(weekly)['workout_name'], 'Saturday long');
    expect((HiveService.instance.workoutBox.get(_id) as Map)['assigned_days'],
        [weekly.weekday]);
  });

  testWidgets('a day the coach moved or dropped stays so, also on a day of the week it has', (tester) async {
    for (final status in ['moved', 'dropped']) {
      final off = _ahead(2);
      await open(tester, assignedDays: [off.weekday], plannedOn: [off, _ahead(9)]);
      final box = HiveService.instance.workoutBox;
      await tester.runAsync(() => box.put('schedule_${_dateKey(off)}', {..._row(off), 'status': status}));
      expect(TemplateService.instance.datesForSave(_id, daysBefore: {}, days: {}), [_ahead(9)], reason: status);
      await save(tester);
      expect((_row(off)['status'], _row(off)['workout_name']), (status, 'Saturday quick'));
      expect(_row(_ahead(9))['workout_name'], 'Saturday long');
      // Picked anew by the user, it is planned.
      expect(TemplateService.instance.datesForSave(_id, daysBefore: {}, days: {off.weekday}), contains(off));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a save writes over a planned day in place: what stood there before stays kept', (tester) async {
    final bare = _ahead(2), over = _ahead(3);
    await open(tester, assignedDays: null, plannedOn: [bare, over]);
    final box = HiveService.instance.workoutBox;
    final before = {'date': _dateKey(over), 'type': 'workout', 'workout_name': 'Full Body A', 'status': 'planned', 'exercises': _exercises};
    await tester.runAsync(() => box.put('displaced_${_dateKey(over)}', before));
    await save(tester);
    expect(box.get('displaced_${_dateKey(bare)}'), isNull, reason: 'no rest day that only this save made');
    expect(box.get('displaced_${_dateKey(over)}'), before);
    await tester.runAsync(() => TemplateService.instance.cleanSyncTemplateSchedule(_id));
    expect((_row(bare)['type'], _row(over)['workout_name']), ('rest', 'Full Body A'));
  });

  testWidgets('a day that was moved away is left as it is', (tester) async {
    final moved = _ahead(2);
    await open(tester, assignedDays: null, plannedOn: [moved]);
    final box = HiveService.instance.workoutBox;
    final key = 'schedule_${_dateKey(moved)}';
    await tester.runAsync(() => box.put(key, {..._row(moved), 'status': 'moved'}));
    await save(tester);
    expect((_row(moved)['status'], _row(moved)['workout_name']), ('moved', 'Saturday quick'));
  });

  testWidgets('a picked day after the end of the plan is said, also when a single date was planned',
      (tester) async {
    final single = _ahead(1);
    final picked = _ahead(3);
    await open(tester, assignedDays: [picked.weekday], plannedOn: [single]);
    await tester.runAsync(() => HiveService.instance.userBox
        .put('plan_end_date', _ahead(2).toIso8601String()));
    addTearDown(() => HiveService.instance.userBox.delete('plan_end_date'));
    await save(tester);
    expect(_row(single)['workout_name'], 'Saturday long');
    expect(find.text(TemplateAssignCopy.builderPhaseEndLine), findsOneWidget);
  });
}
