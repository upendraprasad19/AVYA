// OI-737: the Notifications screen and what the server reads. On the real boxes:
// the wake-up time of the profile in its chip, a pick in the profile, and no
// control that nothing reads.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/notification_rows_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/wake_up_time_provider.dart';
import 'package:icanbefitter/features/profile/screens/notification_settings_screen.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/widgets/profile_row.dart';

import '../helpers/hive_test_setup.dart';

const _other = '7a1b2c3d-1111-2222-3333-444444444444';

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void next() => state++;
}

final _tick = NotifierProvider<_Tick, int>(_Tick.new);

Finder _rowOf(String title) => find.ancestor(
    of: find.text(title),
    matching: find
        .byWidgetPredicate((w) => w.runtimeType.toString() == '_NotificationRow'));

Finder _in(String title, Finder f) =>
    find.descendant(of: _rowOf(title), matching: f);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Before the Hive helper mocks path_provider, so outside the group.
  testWidgets('fonts first', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: Column(children: [
      Text('a', style: AppTypography.monoXs),
      Text('b', style: AppTypography.h3),
      Text('c', style: AppTypography.body),
      Text('d', style: AppTypography.bodySm),
    ]))));
    await tester.pump(const Duration(seconds: 1));
  });

  group('on real Hive', () {
    late Directory tmp;
    late ProviderContainer c;

    Map<String, dynamic> profile() => Map<String, dynamic>.from(
        HiveService.instance.userBox.get('profile') as Map);

    setUp(() async {
      tmp = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
      c = ProviderContainer(overrides: [
        restoreCompletedTickProvider.overrideWith((ref) => ref.watch(_tick)),
      ]);
    });

    tearDown(() async {
      c.dispose();
      ProfileWriteService.instance.debugFailNextPatchWith = null;
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(tmp);
    });

    Future<void> store(WidgetTester tester, Object? wake) =>
        tester.runAsync(() => HiveService.instance.userBox.put('profile', {
              'full_name': 'keep me',
              'preferred_workout_time': '19:00',
              'wake_up_time': ?wake,
            }));

    Future<void> open(
      WidgetTester tester, {
      Map<String, dynamic> prefs = const {},
      ValueChanged<Map<String, dynamic>>? onSave,
      double scale = 1,
    }) async {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: w!),
          home: NotificationSettingsScreen(
              notifPrefs: prefs, isPro: false, onSave: onSave ?? (_) {}),
        ),
      ));
      await tester.pump();
    }

    /// The time on the chip of the morning row.
    String chip(WidgetTester tester) => tester
        .widget<Text>(find
            .descendant(
                of: _in('Morning Check-in',
                    find.byType(PopupMenuButton<String>)),
                matching: find.byType(Text))
            .first)
        .data!;

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(_in(
          'Morning Check-in', find.byType(PopupMenuButton<String>)));
      await tester.pumpAndSettle();
    }

    /// Lets a write of the box end, or the box would wait for it on closing.
    Future<void> written(WidgetTester tester) async {
      var quiet = false;
      for (var i = 0; i < 100 && !quiet; i++) {
        await tester.pump();
        quiet = await tester.runAsync(() => HiveService.instance.userBox
                .flush()
                .then((_) => true)
                .timeout(const Duration(milliseconds: 100),
                    onTimeout: () => false)) ??
            false;
      }
      expect(quiet, isTrue);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> pick(WidgetTester tester, String time) async {
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, time));
      await tester.pumpAndSettle();
      await written(tester);
    }

    testWidgets('the chip shows the wake-up time in each shape it is stored in',
        (tester) async {
      for (final (stored, shown) in [
        (null, '7:00 AM'),
        ('06:30:00', '6:30 AM'), // as Edit Profile and a restore leave it
        ('07:29', '7:29 AM'),
        ('soon', '7:00 AM'), // no time of day: the default, as for none
      ]) {
        await store(tester, stored);
        c.read(_tick.notifier).next();
        await open(tester);
        expect(chip(tester), shown, reason: '$stored');
        // What a screen reader says of the chip.
        expect(_in('Morning Check-in', find.byTooltip('Change your wake-up time')),
            findsOneWidget);
        expect(
            _in('Morning Check-in', find.text(NotificationRowsCopy.morning)),
            findsOneWidget);
      }
    });

    testWidgets('a pick writes the profile and nothing else, and the menu holds '
        'the stored time once', (tester) async {
      await store(tester, '07:29:00');
      await tester.runAsync(() => NotificationPrefsRepository.write({
            'morning_checkin': {'enabled': true, 'time': '05:30'},
            'workout_reminders': {'enabled': true, 'time': '20:00'},
            'weekly_recap': {'enabled': true, 'day': 'monday'},
          }));
      await open(tester);
      expect(chip(tester), '7:29 AM', reason: 'not the time nothing reads');
      await openMenu(tester);
      final items = tester
          .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
          .map((i) => i.value)
          .toList();
      expect(items, [
        '05:00', '05:30', '06:00', '06:30', '07:00', '07:29', '07:30', //
        '08:00', '08:30', '09:00',
      ]);
      await pick(tester, '6:00 AM');
      expect(profile()..remove('updated_at'), {
        'full_name': 'keep me',
        'preferred_workout_time': '19:00',
        'wake_up_time': '06:00:00',
      });
      expect(chip(tester), '6:00 AM');
      final prefs = NotificationPrefsRepository.read();
      expect(prefs['morning_checkin'], {'enabled': true, 'time': '05:30'});
      expect(prefs['workout_reminders'], {'enabled': true, 'time': '20:00'});
      expect(prefs['weekly_recap'], {'enabled': true, 'day': 'monday'});
      expect(find.textContaining('8:00 PM'), findsNothing);
      expect(find.text('Monday'), findsNothing);
    });

    testWidgets('the time already on the chip, picked again, writes nothing',
        (tester) async {
      await store(tester, '06:30');
      await open(tester);
      await openMenu(tester);
      await pick(tester, '6:30 AM');
      expect(profile()['wake_up_time'], '06:30');
      expect(profile().containsKey('updated_at'), isFalse);
    });

    testWidgets('a restore that ends while the screen is open is seen',
        (tester) async {
      await store(tester, null);
      await open(tester);
      expect(chip(tester), '7:00 AM');
      await store(tester, '05:45:00');
      await tester.pump();
      expect(chip(tester), '7:00 AM', reason: 'nothing said so yet');
      c.read(_tick.notifier).next();
      await tester.pump();
      expect(chip(tester), '5:45 AM');
    });

    testWidgets('the open boxes of another account are not read',
        (tester) async {
      await store(tester, '05:45:00');
      for (final (token, wake) in [
        (HiveUserSession.currentOwnerFullId!, '05:45'),
        (_other, null),
        ('<anon>', null),
      ]) {
        final one = ProviderContainer(overrides: [
          authUserIdTokenProvider.overrideWithValue(token),
        ]);
        expect(one.read(wakeUpTimeProvider), wake, reason: token);
        one.dispose();
      }
    });

    testWidgets('outside the hours of the message the row says so',
        (tester) async {
      for (final (stored, reached) in [
        ('03:29', false),
        ('03:30', true),
        ('12:29', true),
        ('12:30', false),
      ]) {
        await store(tester, stored);
        c.read(_tick.notifier).next();
        await open(tester);
        expect(find.text(NotificationRowsCopy.morning),
            reached ? findsOneWidget : findsNothing,
            reason: stored);
        expect(find.text(NotificationRowsCopy.morningOutside),
            reached ? findsNothing : findsOneWidget,
            reason: stored);
      }
    });

    testWidgets('a write that fails is said, and the chip keeps what is stored',
        (tester) async {
      await store(tester, '06:30');
      await open(tester);
      ProfileWriteService.instance.debugFailNextPatchWith =
          const FileSystemException('disk full');
      await openMenu(tester);
      await pick(tester, '8:00 AM');
      expect(find.text(NotificationRowsCopy.wakeUpNotSaved), findsOneWidget);
      expect(chip(tester), '6:30 AM');
      expect(profile()['wake_up_time'], '06:30');
    });

    testWidgets('another account signed in while the menu was open: its profile '
        'is not touched', (tester) async {
      await store(tester, '06:30');
      await open(tester);
      await openMenu(tester);
      await tester.runAsync(() async {
        await HiveUserSession.closeAll();
        await HiveUserSession.openForUser(_other);
        await HiveService.instance.userBox
            .put('profile', {'wake_up_time': '05:00:00'});
      });
      await pick(tester, '8:00 AM');
      expect(profile(), {'wake_up_time': '05:00:00'});
      expect(find.text(NotificationRowsCopy.wakeUpNotSaved), findsNothing);
    });

    testWidgets('no control nothing reads: a line and the switch on the other '
        'two rows', (tester) async {
      await open(tester);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);
      for (final (title, line) in [
        ('Workout Reminder', NotificationRowsCopy.workout),
        ('Weekly Recap', NotificationRowsCopy.recap),
      ]) {
        expect(_in(title, find.text(line)), findsOneWidget);
        expect(_in(title, find.byType(ProfileToggle)), findsOneWidget);
      }
    });

    testWidgets('a row turned off has neither line nor chip', (tester) async {
      await open(tester);
      for (final title in [
        'Morning Check-in',
        'Workout Reminder',
        'Weekly Recap',
      ]) {
        await tester.tap(_in(title, find.byType(ProfileToggle)));
        await tester.pump();
      }
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      for (final line in [
        NotificationRowsCopy.morning,
        NotificationRowsCopy.workout,
        NotificationRowsCopy.recap,
      ]) {
        expect(find.text(line), findsNothing);
      }
      await written(tester);
      final stored = NotificationPrefsRepository.read();
      expect(stored['morning_checkin'], {'enabled': false});
      expect(stored['weekly_recap'], {'enabled': false});
    });

    testWidgets('a stored time without `enabled` is a row that is on, as for '
        'the server', (tester) async {
      final saved = <Map<String, dynamic>>[];
      await open(tester, prefs: {
        'workout_reminders': {'time': '20:00'},
      }, onSave: saved.add);
      expect(
          tester
              .widget<ProfileToggle>(
                  _in('Workout Reminder', find.byType(ProfileToggle)))
              .value,
          isTrue);
      await tester.tap(_in('Workout Reminder', find.byType(ProfileToggle)));
      await written(tester);
      expect(saved.single['workout_reminders'],
          {'time': '20:00', 'enabled': false});
    });

    testWidgets('twice the text size on a narrow phone', (tester) async {
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await store(tester, '13:00');
      await open(tester, scale: 2);
      expect(tester.takeException(), isNull);
      expect(find.text(NotificationRowsCopy.morningOutside), findsOneWidget);
    });
  });
}
