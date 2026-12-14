// Weight photo timeline, slice 1 (docs/plans/weight-photo-checkin.md, 3.3).
//
// `runPhotoCheckIn`: every outcome, through `PhotoCheckInDeps` fakes that
// record what the flow called and with which arguments. The decisions mirror
// the Photos screen's Add button: gate, then (free only) the weekly slot
// BEFORE anything is picked, then the source, then the capture.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:icanbefitter/features/profile/repositories/progress_photo_repository.dart';
import 'package:icanbefitter/features/profile/services/photo_check_in_flow.dart';
import 'package:icanbefitter/features/profile/services/photo_crop.dart';
import 'package:icanbefitter/features/profile/services/photo_crop_result.dart';

class _Calls {
  final log = <String>[];
  ImageSource? source;
  String? bodyArea;
  double? weight;
  bool weightSeen = false;
  PhotoCropper? crop;
}

typedef _Capture = Future<String?> Function({
  required ImageSource source,
  required String bodyArea,
  double? weightKgAtTime,
  void Function()? onPickCancelled,
  PhotoCropper? crop,
});

PhotoCheckInDeps _deps(
  _Calls c, {
  bool? pro = false,
  bool slotUsed = false,
  ImageSource? source = ImageSource.camera,
  String? id = 'row-1',
  bool pickCancelled = false,
  bool refuse = false,
  bool paymentInFlight = false,
  bool stillPro = false,
  _Capture? capture,
  PhotoCropper? crop,
}) {
  return PhotoCheckInDeps(
    crop: crop,
    gate: () async {
      c.log.add('gate');
      return pro;
    },
    ensureFreeSlotOpen: () async {
      c.log.add('slot');
      if (slotUsed) {
        throw const PhotoQuotaException(weeklyCap: 1, message: 'used');
      }
    },
    cleanupOrphans: () async => c.log.add('cleanup'),
    pickSource: (_) async {
      c.log.add('source');
      return source;
    },
    capture: capture ??
        ({
          required ImageSource source,
          required String bodyArea,
          double? weightKgAtTime,
          void Function()? onPickCancelled,
          PhotoCropper? crop,
        }) async {
          c.log.add('capture');
          c.crop = crop;
          c.source = source;
          c.bodyArea = bodyArea;
          c.weight = weightKgAtTime;
          c.weightSeen = true;
          if (refuse) throw const ProgressPhotoProRequiredException();
          if (pickCancelled) {
            onPickCancelled?.call();
            return null;
          }
          return id;
        },
    paymentInFlight: () {
      c.log.add('inflight?');
      return paymentInFlight;
    },
    verifyStillPro: () async {
      c.log.add('verify');
      return stillPro;
    },
    refreshIndex: () async => c.log.add('refresh'),
  );
}

void main() {
  /// Runs the flow from a real, mounted BuildContext.
  Future<PhotoCheckInOutcome> run(
    WidgetTester tester,
    PhotoCheckInDeps deps, {
    double? weightKg,
  }) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      }),
    ));
    final outcome = await runPhotoCheckIn(ctx, weightKg: weightKg, deps: deps);
    await tester.pump();
    return outcome;
  }

  testWidgets('free, slot open: added; the weight and the label reach capture',
      (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c), weightKg: 78.4);
    expect(outcome, PhotoCheckInOutcome.added);
    // The trailing refresh brings the server's created_at and heals an index
    // whose local record was refused.
    expect(c.log, ['gate', 'slot', 'source', 'capture', 'refresh']);
    expect(c.weight, 78.4);
    expect(c.bodyArea, 'checkin');
    expect(c.source, ImageSource.camera);
  });

  testWidgets('a null weight is passed on as null, never a default',
      (tester) async {
    final c = _Calls();
    await run(tester, _deps(c));
    expect(c.weightSeen, isTrue);
    expect(c.weight, isNull);
  });

  testWidgets('the gallery choice reaches capture', (tester) async {
    final c = _Calls();
    await run(tester, _deps(c, source: ImageSource.gallery));
    expect(c.source, ImageSource.gallery);
  });

  testWidgets('free, slot used: weeklyUsed, nothing is picked or captured, '
      'and the index is refreshed', (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c, slotUsed: true));
    expect(outcome, PhotoCheckInOutcome.weeklyUsed);
    expect(c.log, ['gate', 'slot', 'refresh']);
  });

  testWidgets('no weekly limit: added with NO slot check; orphans swept',
      (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c, pro: true, slotUsed: true));
    expect(outcome, PhotoCheckInOutcome.added);
    expect(c.log, ['gate', 'cleanup', 'source', 'capture', 'refresh']);
  });

  testWidgets('the gate gave no verdict: failed, nothing else runs',
      (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c, pro: null));
    expect(outcome, PhotoCheckInOutcome.failed);
    expect(c.log, ['gate']);
  });

  testWidgets('the source sheet was dismissed: cancelled, no capture',
      (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c, source: null));
    expect(outcome, PhotoCheckInOutcome.cancelled);
    expect(c.log, ['gate', 'slot', 'source']);
  });

  testWidgets('the OS picker was cancelled: cancelled, not failed',
      (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c, pickCancelled: true));
    expect(outcome, PhotoCheckInOutcome.cancelled);
    expect(c.log, ['gate', 'slot', 'source', 'capture']);
  });

  testWidgets('photo-crop 2b: capture gets the 3:4 crop by default',
      (tester) async {
    final c = _Calls();
    await run(tester, _deps(c));
    expect(identical(c.crop, cropProgressPhoto), isTrue,
        reason: 'no injected crop -> cropProgressPhoto');
  });

  testWidgets('photo-crop 2b: an injected crop is the one capture gets, and '
      'a crop the user backs out of is cancelled, not failed', (tester) async {
    final c = _Calls();
    var crops = 0;
    Future<PhotoCropResult> backOut(XFile picked) async {
      crops++;
      return const PhotoCropCancelled();
    }

    final outcome = await run(
        tester,
        _deps(c, crop: backOut, capture: ({
          required ImageSource source,
          required String bodyArea,
          double? weightKgAtTime,
          void Function()? onPickCancelled,
          PhotoCropper? crop,
        }) async {
          c.log.add('capture');
          expect(identical(crop, backOut), isTrue);
          // As the repository does: a crop that resolves to nothing is a
          // cancelled pick (resolveCroppedUpload -> null).
          final upload = resolveCroppedUpload(
            result: await crop!(XFile('picked.jpg')),
            originalBytes: Uint8List(1),
            originalType: (ext: 'jpg', mime: 'image/jpeg'),
          );
          if (upload == null) {
            onPickCancelled?.call();
            return null;
          }
          return 'row-1';
        }));
    expect(crops, 1);
    expect(outcome, PhotoCheckInOutcome.cancelled);
    expect(c.log, ['gate', 'slot', 'source', 'capture']);
  });

  testWidgets('capture returned null without a cancel: failed, and the index '
      'is refreshed (the insert may have landed)', (tester) async {
    final c = _Calls();
    final outcome = await run(tester, _deps(c, id: null));
    expect(outcome, PhotoCheckInOutcome.failed);
    expect(c.log, ['gate', 'slot', 'source', 'capture', 'refresh']);
  });

  testWidgets('server refusal while a payment is in flight: tryLater, no '
      'verify call', (tester) async {
    final c = _Calls();
    final outcome = await run(
        tester, _deps(c, pro: true, refuse: true, paymentInFlight: true));
    expect(outcome, PhotoCheckInOutcome.tryLater);
    expect(c.log,
        ['gate', 'cleanup', 'source', 'capture', 'inflight?', 'refresh']);
  });

  testWidgets('server refusal, the forced verify says NOT paid: weeklyUsed',
      (tester) async {
    final c = _Calls();
    final outcome =
        await run(tester, _deps(c, pro: true, refuse: true, stillPro: false));
    expect(outcome, PhotoCheckInOutcome.weeklyUsed);
    expect(c.log, [
      'gate',
      'cleanup',
      'source',
      'capture',
      'inflight?',
      'verify',
      'refresh'
    ]);
  });

  testWidgets('server refusal, the forced verify says still paid: tryLater',
      (tester) async {
    final c = _Calls();
    final outcome =
        await run(tester, _deps(c, pro: true, refuse: true, stillPro: true));
    expect(outcome, PhotoCheckInOutcome.tryLater);
  });

  testWidgets('any other throw ends in failed, never escapes', (tester) async {
    final c = _Calls();
    final outcome = await run(
        tester,
        _deps(c, capture: ({
          required ImageSource source,
          required String bodyArea,
          double? weightKgAtTime,
          void Function()? onPickCancelled,
          PhotoCropper? crop,
        }) async {
          throw StateError('boom');
        }));
    expect(outcome, PhotoCheckInOutcome.failed);
  });

  testWidgets('the host went away during the gate: cancelled, no source sheet',
      (tester) async {
    final c = _Calls();
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (b) {
        ctx = b;
        return const SizedBox();
      }),
    ));
    final base = _deps(c);
    final deps = PhotoCheckInDeps(
      gate: () async {
        c.log.add('gate');
        // The sheet is closed while the gate waits on the server.
        await tester.pumpWidget(const SizedBox());
        return false;
      },
      ensureFreeSlotOpen: base.ensureFreeSlotOpen,
      pickSource: base.pickSource,
      capture: base.capture,
      refreshIndex: base.refreshIndex,
    );
    final outcome = await runPhotoCheckIn(ctx, deps: deps);
    expect(outcome, PhotoCheckInOutcome.cancelled);
    expect(c.log, ['gate', 'slot']);
  });

  testWidgets('the host went away while the SOURCE sheet was up (SAVE closed '
      'the weight sheet): the capture still runs and ends in added', (
    tester,
  ) async {
    final c = _Calls();
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (b) {
        ctx = b;
        return const SizedBox();
      }),
    ));
    final base = _deps(c);
    final deps = PhotoCheckInDeps(
      gate: base.gate,
      ensureFreeSlotOpen: base.ensureFreeSlotOpen,
      pickSource: (_) async {
        c.log.add('source');
        await tester.pumpWidget(const SizedBox()); // ctx is unmounted now
        return ImageSource.camera;
      },
      capture: base.capture,
      refreshIndex: base.refreshIndex,
    );
    final outcome = await runPhotoCheckIn(ctx, weightKg: 70.5, deps: deps);
    expect(ctx.mounted, isFalse);
    expect(outcome, PhotoCheckInOutcome.added);
    expect(c.weight, 70.5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the real source sheet offers Camera and Gallery and returns '
      'the tapped one', (tester) async {
    final c = _Calls();
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (b) {
          ctx = b;
          return const SizedBox();
        }),
      ),
    ));
    final base = _deps(c);
    final future = runPhotoCheckIn(
      ctx,
      deps: PhotoCheckInDeps(
        gate: base.gate,
        ensureFreeSlotOpen: base.ensureFreeSlotOpen,
        capture: base.capture, // pickSource left null: the real sheet
        refreshIndex: base.refreshIndex,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    await tester.tap(find.text('Gallery'));
    await tester.pumpAndSettle();
    expect(await future, PhotoCheckInOutcome.added);
    expect(c.source, ImageSource.gallery);
  });
}
