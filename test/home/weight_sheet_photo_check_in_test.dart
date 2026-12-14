// Weight photo timeline, slice 1 (docs/plans/weight-photo-checkin.md, 3.4).
//
// The weekly photo check-in row on the REAL weight sheet, over real Hive and
// the real `photoCheckInProvider`. The add flow's calls are scripted through
// `WeightPhotoCheckInRow.debugDepsForTests` (a controllable capture future),
// so "busy", "closed mid-upload" and the weight handed to the capture are all
// observable.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/widgets/weight_log_sheet.dart';
import 'package:icanbefitter/features/home/widgets/weight_photo_check_in_row.dart';
import 'package:icanbefitter/features/profile/services/photo_crop_result.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/photo_check_in_flow.dart';
import 'package:icanbefitter/features/profile/services/progress_photo_index.dart';

import '../helpers/flutter_error_capture.dart';
import '../helpers/hive_test_setup.dart';

// Wednesday 9 Dec 2026, 10:00 IST.
final _now = DateTime.utc(2026, 12, 9, 4, 30);
const _today = '2026-12-09';
const _thisWeek = '2026-12-08T03:00:00.000Z';

class _FakeSubscription extends SubscriptionInfoNotifier {
  _FakeSubscription(this._isPro);
  final bool _isPro;
  @override
  SubscriptionInfoData build() => SubscriptionInfoData(isPro: _isPro);
}

Map<String, dynamic> _row(String id) => {
      'id': id,
      'storage_path': '$kTestUserId/$id.jpg',
      'body_area': 'checkin',
      'taken_at': _thisWeek,
      'weight_kg_at_time': null,
      'created_at': _thisWeek,
    };

/// The scripted add flow. `capture` waits on [captureGate] when it is set.
class _Flow {
  int gates = 0;
  int sources = 0;
  int captures = 0;
  bool weightSeen = false;
  double? weight;
  bool pro = false;
  bool slotUsed = false;
  ImageSource? source = ImageSource.camera;
  String? id = 'new-row';
  bool pickCancelled = false;
  Completer<void>? captureGate;

  PhotoCheckInDeps get deps => PhotoCheckInDeps(
        gate: () async {
          gates++;
          return pro;
        },
        ensureFreeSlotOpen: () async {
          if (slotUsed) {
            throw const PhotoQuotaException(weeklyCap: 1, message: 'used');
          }
        },
        cleanupOrphans: () async {},
        pickSource: (_) async {
          sources++;
          return source;
        },
        capture: ({
          required ImageSource source,
          required String bodyArea,
          double? weightKgAtTime,
          void Function()? onPickCancelled,
          PhotoCropper? crop,
        }) async {
          captures++;
          weightSeen = true;
          weight = weightKgAtTime;
          await captureGate?.future;
          if (pickCancelled) {
            onPickCancelled?.call();
            return null;
          }
          return id;
        },
        paymentInFlight: () => false,
        verifyStillPro: () async => false,
        refreshIndex: () async {},
      );
}

void main() {
  testWidgets('typography warmup - GoogleFonts caches before any Hive mock', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('a', style: AppTypography.body),
              Text('b', style: AppTypography.bodyS),
              Text('c', style: AppTypography.titleS),
              Text('d', style: AppTypography.mono),
              Text('e', style: AppTypography.monoXs),
              Text('f', style: AppTypography.display),
              Text('g', style: AppTypography.label),
              Text('h', style: AppTypography.numeric),
              Text('i', style: AppTypography.buttonLabel),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  group('WeightLogSheet weekly photo check-in', () {
    late Directory dir;
    late FlutterErrorCapture errors;
    late _Flow flow;

    setUp(() async {
      dir = await setUpHiveForTests();
      setTestClockTo(_now);
      flow = _Flow();
      WeightPhotoCheckInRow.debugDepsForTests = flow.deps;
      // The sheet's fixed 160 dp weight row overflows by a few pixels under
      // the test font with or without this row (see FlutterErrorCapture).
      errors = FlutterErrorCapture();
    });

    tearDown(() async {
      errors.stop();
      expect(errors.others, isEmpty,
          reason: 'only render overflows are expected');
      WeightPhotoCheckInRow.debugDepsForTests = null;
      resetTestClock();
      await tearDownHiveForTests(dir);
    });

    List<Override> overrides({bool isPro = false}) => [
          authUserIdTokenProvider.overrideWithValue(kTestUserId),
          // The measurements link is not this file's subject: flag OFF, so the
          // sheet never builds the prompt provider.
          measurementsEnabledProvider.overrideWithValue(false),
          subscriptionInfoProvider.overrideWith(() => _FakeSubscription(isPro)),
        ];

    Widget host(List<Override> o) => ProviderScope(
          key: UniqueKey(),
          overrides: o,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: ctx,
                    backgroundColor: Colors.transparent,
                    isScrollControlled: true,
                    builder: (_) => const WeightLogSheet(),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );

    Future<void> open(WidgetTester tester, {bool isPro = false}) async {
      await tester.pumpWidget(host(overrides(isPro: isPro)));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> seedPhotoThisWeek(WidgetTester tester) => tester.runAsync(
        () => ProgressPhotoIndex.recordCaptured(kTestUserId, _row('held')));

    Future<void> seedWeight(WidgetTester tester, String date, double kg) =>
        tester.runAsync(() => HiveService.instance.healthBox.put(
            'weight_$date', {'type': 'weight_log', 'date': date, 'weight_kg': kg}));

    void wtest(String description, Future<void> Function(WidgetTester) body) {
      testWidgets(description, (tester) async {
        errors.start();
        try {
          await body(tester);
        } finally {
          errors.stop();
        }
      });
    }

    final row = find.byKey(const ValueKey('weight_photo_check_in_row'));
    final add = find.byKey(const ValueKey('weight_photo_check_in_add'));
    final busy = find.byKey(const ValueKey('weight_photo_check_in_busy'));
    final message = find.byKey(const ValueKey('weight_photo_check_in_message'));
    final sheet = find.byType(WeightLogSheet);

    wtest('open week: the label and the ADD PHOTO button, above SAVE', (
      tester,
    ) async {
      await open(tester);
      expect(row, findsOneWidget);
      expect(find.text(ProgressPhotoCopy.checkInOpen), findsOneWidget);
      expect(find.text(ProgressPhotoCopy.checkInAdd), findsOneWidget);
      expect(find.text(ProgressPhotoCopy.checkInDone), findsNothing);
      expect(tester.getTopLeft(row).dy,
          lessThan(tester.getTopLeft(find.text('SAVE')).dy));
      expect(
          tester.getTopLeft(row).dy,
          greaterThan(
              tester.getTopLeft(find.byType(TextField)).dy));
    });

    wtest('free user, photo held this week: done, NO add control, and no '
        'word of the paid tier anywhere on the sheet', (tester) async {
      await seedPhotoThisWeek(tester);
      await open(tester);
      expect(find.text(ProgressPhotoCopy.checkInDone), findsOneWidget);
      expect(add, findsNothing);
      expect(find.text(ProgressPhotoCopy.checkInAddAnother), findsNothing);

      final texts = tester
          .widgetList<Text>(find.descendant(of: sheet, matching: find.byType(Text)))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .toList();
      final selling = RegExp(r'\bPRO\b|upgrade|unlock|subscribe|premium',
          caseSensitive: false);
      expect(texts.where(selling.hasMatch), isEmpty, reason: '$texts');
    });

    wtest('no weekly limit, photo held this week: done plus ADD ANOTHER PHOTO',
        (tester) async {
      await seedPhotoThisWeek(tester);
      await open(tester, isPro: true);
      expect(find.text(ProgressPhotoCopy.checkInDone), findsOneWidget);
      expect(find.text(ProgressPhotoCopy.checkInAddAnother), findsOneWidget);
    });

    wtest('a tap goes busy, a second tap cannot start a second flow, and the '
        'row turns to done; the weight field is never re-created', (
      tester,
    ) async {
      // A weigh-in, so the field holds a weight and SAVE is enabled (an empty
      // field disables SAVE since number-field 3a-1).
      await seedWeight(tester, '2026-11-18', 80.0);
      await open(tester);
      final fieldState = tester.state(find.byType(TextField));
      final saveBefore = tester.widget<ElevatedButton>(
          find.ancestor(of: find.text('SAVE'), matching: find.byType(ElevatedButton)));
      expect(saveBefore.onPressed, isNotNull);

      flow.captureGate = Completer<void>();
      await tester.tap(add);
      await tester.pump();
      expect(busy, findsOneWidget);
      expect(add, findsNothing, reason: 'no second tap target while busy');
      expect(flow.gates, 1);
      expect(flow.captures, 1);
      // SAVE stays usable while the photo uploads.
      final saveBusy = tester.widget<ElevatedButton>(
          find.ancestor(of: find.text('SAVE'), matching: find.byType(ElevatedButton)));
      expect(saveBusy.onPressed, isNotNull);

      // The upload lands: the repository records the row, then returns.
      await tester.runAsync(
          () => ProgressPhotoIndex.recordCaptured(kTestUserId, _row('new-row')));
      flow.captureGate!.complete();
      await tester.pumpAndSettle();

      expect(busy, findsNothing);
      expect(find.text(ProgressPhotoCopy.checkInDone), findsOneWidget);
      expect(add, findsNothing, reason: 'a free user gets no second photo');
      expect(message, findsNothing, reason: 'the done state says it');
      expect(flow.gates, 1);
      expect(tester.state(find.byType(TextField)), same(fieldState));
    });

    wtest('kill switch set: no row and no scroll view (the bare sheet)', (
      tester,
    ) async {
      await tester.runAsync(() => HiveService.instance.configBox
          .put('disable_weight_photo_checkin', true));
      await open(tester);
      expect(row, findsNothing);
      expect(
          find.descendant(
              of: sheet, matching: find.byType(SingleChildScrollView)),
          findsNothing);
    });

    wtest('the row is LATCHED when the sheet opens: flipping the switch while '
        'it is open neither removes nor adds it', (tester) async {
      // Opened with the row; the switch is set afterwards.
      await open(tester);
      final fieldState = tester.state(find.byType(TextField));
      await tester.runAsync(() => HiveService.instance.configBox
          .put('disable_weight_photo_checkin', true));
      await tester.tap(find.byIcon(Icons.add)); // the sheet rebuilds
      await tester.pump();
      expect(row, findsOneWidget);
      expect(
          find.descendant(
              of: sheet, matching: find.byType(SingleChildScrollView)),
          findsOneWidget);
      expect(tester.state(find.byType(TextField)), same(fieldState));
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();

      // Opened without the row; the switch is cleared afterwards.
      await open(tester);
      expect(row, findsNothing);
      await tester.runAsync(() => HiveService.instance.configBox
          .delete('disable_weight_photo_checkin'));
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(row, findsNothing);
      expect(
          find.descendant(
              of: sheet, matching: find.byType(SingleChildScrollView)),
          findsNothing);
    });

    group('the weight stored with the photo', () {
      Future<void> addPhoto(WidgetTester tester) async {
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(flow.weightSeen, isTrue);
      }

      wtest('no weight history, field untouched: the field is EMPTY (no '
          'made-up 70.0) and the photo gets no weight', (tester) async {
        await open(tester);
        expect(find.text('70.0'), findsNothing);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
            isEmpty);
        await addPhoto(tester);
        expect(flow.weight, isNull);
      });

      wtest('last weigh-in on an EARLIER day, field untouched: null (an old '
          'weight is not carried onto a new photo)', (tester) async {
        await seedWeight(tester, '2026-11-18', 80.0);
        await open(tester);
        expect(find.text('80.0'), findsOneWidget);
        await addPhoto(tester);
        expect(flow.weight, isNull);
      });

      wtest('weigh-in logged TODAY, field untouched: that weight', (
        tester,
      ) async {
        expect(istTodayStr(), _today);
        await seedWeight(tester, _today, 79.2);
        await open(tester);
        await addPhoto(tester);
        expect(flow.weight, 79.2);
      });

      wtest('a weight typed now: the typed weight', (tester) async {
        await seedWeight(tester, '2026-11-18', 80.0);
        await open(tester);
        await tester.enterText(find.byType(TextField), '78.6');
        await addPhoto(tester);
        expect(flow.weight, 78.6);
      });

      wtest('weigh-in logged today AND a different weight typed: the typed '
          'one', (tester) async {
        await seedWeight(tester, _today, 79.2);
        await open(tester);
        await tester.enterText(find.byType(TextField), '78.9');
        await addPhoto(tester);
        expect(flow.weight, 78.9);
      });

      wtest('a weight set with the + button counts as typed', (tester) async {
        await seedWeight(tester, '2026-11-18', 80.0);
        await open(tester);
        await tester.tap(find.byIcon(Icons.add));
        await tester.pump();
        await addPhoto(tester);
        expect(flow.weight, 80.1);
      });

      wtest('a typed value outside 20-300 kg: null', (tester) async {
        await open(tester);
        await tester.enterText(find.byType(TextField), '5');
        await addPhoto(tester);
        expect(flow.weight, isNull);
      });
    });

    wtest('the sheet is closed while the photo uploads: the result still '
        'reaches the user as a snackbar, and nothing throws', (tester) async {
      await open(tester);
      flow.captureGate = Completer<void>();
      await tester.tap(add);
      await tester.pump();
      expect(busy, findsOneWidget);

      Navigator.of(tester.element(sheet)).pop(); // what SAVE does
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);

      flow.captureGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text(ProgressPhotoCopy.checkInSaved), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    wtest('a stale local paid state (lapsed): the link shows, the tap ends '
        'in the weekly message INSIDE the row, never an upsell', (
      tester,
    ) async {
      await seedPhotoThisWeek(tester);
      await open(tester, isPro: true); // the local state still says paid
      flow.pro = false; // the server-verified gate says free
      flow.slotUsed = true;
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(flow.sources, 0, reason: 'nothing is picked');
      expect(flow.captures, 0);
      expect(message, findsOneWidget);
      expect(find.text(ProgressPhotoCopy.checkInWeeklyUsed), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing,
          reason: 'a snackbar would sit behind the open sheet');
    });

    wtest('a failed upload shows its message in the row and the button '
        'comes back', (tester) async {
      await open(tester);
      flow.id = null;
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text(ProgressPhotoCopy.checkInFailed), findsOneWidget);
      expect(add, findsOneWidget);

      // The next attempt clears the old message while it runs.
      flow.id = 'x';
      flow.captureGate = Completer<void>();
      await tester.tap(add);
      await tester.pump();
      expect(message, findsNothing);
      flow.captureGate!.complete();
      await tester.pumpAndSettle();
    });

    wtest('backing out of the picker says nothing', (tester) async {
      await open(tester);
      flow.pickCancelled = true;
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(add, findsOneWidget);

      flow.pickCancelled = false;
      flow.source = null; // the Camera / Gallery sheet dismissed
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(message, findsNothing);
      expect(flow.captures, 1, reason: 'only the first attempt reached capture');
    });
  });
}
