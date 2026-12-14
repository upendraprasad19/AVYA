// The ONE crop-settings builder (plan docs/plans/photo-crop.md, PR 2a;
// diagnose docs/diagnoses/2026-12-14-web-crop-settings-abbc2d.md).
//
// BEHAVIOURAL: `photoCropUiSettings` under a pumped root navigator answers
// settings for all three platforms, the web ones on the ROOT navigator's
// context with a box that fits the screen; with no root it answers NoRoot
// (a silent cancel), with no script NoScript. PRESENCE (comment-stripped
// source): every `cropImage(` in lib/ is fed by the builder, and the profile
// picture / banner path reads the crop with the cropper's own reader, never
// dart:io (which cannot open a web blob URL).
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_cropper/image_cropper.dart';

import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/features/profile/services/photo_crop.dart';
import 'package:icanbefitter/features/profile/services/photo_crop_result.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../helpers/read_screen_source.dart';

PhotoCropSetup _avatar({bool Function()? script}) => photoCropUiSettings(
      title: 'Crop Photo',
      lockRatio: true,
      circle: true,
      ratio: 1,
      androidInitPreset: CropAspectRatioPreset.square,
      scriptPresent: script ?? () => true,
    );

Future<void> _pumpRoot(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    navigatorKey: AppRouter.navigatorKey,
    home: const SizedBox(),
  ));
}

void main() {
  group('the builder', () {
    test('no root navigator: NoRoot (a silent cancel), never settings', () {
      expect(AppRouter.navigatorKey.currentContext, isNull);
      expect(_avatar(), isA<PhotoCropNoRoot>());
    });

    testWidgets('settings for Android, iOS and the web, the web page on the '
        'ROOT context, sized inside a 390 x 844 phone', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      final setup = _avatar();
      expect(setup, isA<PhotoCropReady>());
      final settings = (setup as PhotoCropReady).settings;
      expect(settings.whereType<AndroidUiSettings>(), hasLength(1));
      expect(settings.whereType<IOSUiSettings>(), hasLength(1));
      expect(settings.whereType<WebUiSettings>(), hasLength(1));
      expect(settings, hasLength(3));

      final web = settings.whereType<WebUiSettings>().single;
      expect(identical(web.context, AppRouter.navigatorKey.currentContext),
          isTrue,
          reason: 'the crop page is pushed on the root navigator');
      expect(web.presentStyle, WebPresentStyle.page);
      expect(web.rotatable, isTrue);
      expect(web.size!.width, 358);
      expect(web.size!.height, 358);
      expect(web.translations!.title, 'Crop Photo');

      final android = settings.whereType<AndroidUiSettings>().single;
      expect(android.toolbarTitle, 'Crop Photo');
      expect(android.lockAspectRatio, isTrue);
      expect(android.cropStyle, CropStyle.circle);
      expect(android.initAspectRatio, CropAspectRatioPreset.square);

      final ios = settings.whereType<IOSUiSettings>().single;
      expect(ios.title, 'Crop Photo');
      expect(ios.aspectRatioLockEnabled, isTrue);
      expect(ios.rotateButtonsHidden, isFalse);
    });

    testWidgets('the banner: 3:1 box, rectangle, its own preset',
        (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      final setup = photoCropUiSettings(
        title: 'Crop Banner',
        lockRatio: true,
        ratio: 3,
        androidInitPreset: CropAspectRatioPreset.ratio16x9,
        scriptPresent: () => true,
      ) as PhotoCropReady;
      final web = setup.settings.whereType<WebUiSettings>().single;
      expect(web.size!.width, 358);
      expect(web.size!.height, 119);
      final android = setup.settings.whereType<AndroidUiSettings>().single;
      expect(android.cropStyle, CropStyle.rectangle);
      expect(android.initAspectRatio, CropAspectRatioPreset.ratio16x9);
    });

    testWidgets('no Cropper.js on the web: NoScript, no settings',
        (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      expect(_avatar(script: () => false), isA<PhotoCropNoScript>());
    });

    test('the web box: at most 500 wide, 16 px margins, height capped at '
        'screen - 200, ints', () {
      CropperSize s(double w, double h, double r) =>
          photoCropWebSize(Size(w, h), r);
      expect([s(390, 844, 3 / 4).width, s(390, 844, 3 / 4).height],
          [358, 477]);
      expect([s(360, 640, 3 / 4).width, s(360, 640, 3 / 4).height],
          [328, 437]);
      expect([s(1440, 900, 1).width, s(1440, 900, 1).height], [500, 500]);
      expect([s(1440, 600, 1).width, s(1440, 600, 1).height], [500, 400]);
      expect([s(10, 10, 1).width, s(10, 10, 1).height], [1, 1]);
    });
  });

  group('what the profile picture / banner upload answers when it cannot '
      'crop (B-pass P2)', () {
    test('no root navigator: a SILENT cancel (no message, so no snackbar)',
        () {
      final out = uploadOutcomeForCropSetup(const PhotoCropNoRoot())!;
      expect(out.result, UploadResult.cancelled);
      expect(out.errorMessage, isNull);
    });

    test('no Cropper.js on the web: an error naming the reason', () {
      final out = uploadOutcomeForCropSetup(const PhotoCropNoScript())!;
      expect(out.result, UploadResult.error);
      expect(out.errorMessage, kPhotoCropUnavailableMessage);
    });

    test('settings ready: no refusal, the crop runs', () {
      expect(uploadOutcomeForCropSetup(const PhotoCropReady([])), isNull);
    });

    test('both uploads ask it between the builder and the crop (presence)',
        () {
      final src = readSourceFileStripped(
          'lib/features/profile/providers/profile_provider.dart');
      for (final name in ['uploadAvatar()', 'uploadBanner()']) {
        final start = src.indexOf('Future<UploadOutcome> $name');
        expect(start, greaterThanOrEqualTo(0), reason: name);
        final builder = src.indexOf('photoCropUiSettings(', start);
        final ask = src.indexOf('uploadOutcomeForCropSetup(setup)', start);
        final crop = src.indexOf('cropImage(', start);
        expect(builder, greaterThan(start), reason: name);
        expect(ask, greaterThan(builder), reason: name);
        expect(crop, greaterThan(ask), reason: name);
        expect(src.indexOf('return refusal;', ask), lessThan(crop),
            reason: '$name returns the refusal before cropping');
      }
    });
  });

  group('photo-crop 2b: what a progress-photo crop uploads (pure)', () {
    final original = Uint8List.fromList([1, 2, 3]);
    const png = (ext: 'png', mime: 'image/png');

    test('cropped: the crop bytes, as JPEG', () {
      final cropped = Uint8List.fromList([9, 9]);
      final up = resolveCroppedUpload(
          result: PhotoCropped(cropped),
          originalBytes: original,
          originalType: png)!;
      expect(up.bytes, same(cropped));
      expect(up.type, (ext: 'jpg', mime: 'image/jpeg'));
    });

    test('unavailable: the ORIGINAL bytes and type (fail open)', () {
      final up = resolveCroppedUpload(
          result: const PhotoCropUnavailable('x'),
          originalBytes: original,
          originalType: png)!;
      expect(up.bytes, same(original));
      expect(up.type, png);
    });

    test('cancelled: nothing to upload', () {
      expect(
          resolveCroppedUpload(
              result: const PhotoCropCancelled(),
              originalBytes: original,
              originalType: png),
          isNull);
    });

    test('the frame is 3:4 portrait', () {
      expect(kProgressPhotoCropRatio.ratioX, 3);
      expect(kProgressPhotoCropRatio.ratioY, 4);
    });
  });

  group('photo-crop 2b: cropProgressPhoto', () {
    tearDown(() => debugProgressPhotoCropOverride = null);
    final picked = XFile('picked.jpg');

    test('no root navigator: cancelled, the plugin never called', () async {
      var calls = 0;
      debugProgressPhotoCropOverride = (_) async {
        calls++;
        return null;
      };
      expect(await cropProgressPhoto(picked), isA<PhotoCropCancelled>());
      expect(calls, 0);
    });

    testWidgets('no Cropper.js: unavailable (upload as picked), the plugin '
        'never called', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      var calls = 0;
      debugProgressPhotoCropOverride = (_) async {
        calls++;
        return null;
      };
      final r = await cropProgressPhoto(picked, scriptPresent: () => false);
      expect(r, isA<PhotoCropUnavailable>());
      expect(calls, 0);
    });

    testWidgets('settings: a locked 3:4 frame, the copy title and tooltips, a '
        '3:4 web box inside a 390 x 844 phone', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      List<PlatformUiSettings>? seen;
      debugProgressPhotoCropOverride = (r) async {
        seen = r.uiSettings;
        return null;
      };
      await tester.runAsync(() => cropProgressPhoto(picked));
      final web = seen!.whereType<WebUiSettings>().single;
      expect(web.size!.width, 358);
      expect(web.size!.height, 477, reason: '358 / (3/4) = 477.3, floored');
      expect(web.translations!.title, ProgressPhotoCopy.cropTitle);
      expect(web.translations!.rotateLeftTooltip,
          ProgressPhotoCopy.cropRotateLeft);
      expect(web.rotatable, isTrue);
      final android = seen!.whereType<AndroidUiSettings>().single;
      expect(android.lockAspectRatio, isTrue);
      expect(android.cropStyle, CropStyle.rectangle);
      expect(android.toolbarTitle, ProgressPhotoCopy.cropTitle);
      expect(seen!.whereType<IOSUiSettings>().single.aspectRatioLockEnabled,
          isTrue);
    });

    testWidgets('the user backs out (null): cancelled', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      debugProgressPhotoCropOverride = (_) async => null;
      final r = await tester.runAsync(() => cropProgressPhoto(picked));
      expect(r, isA<PhotoCropCancelled>());
    });

    testWidgets('the plugin throws: unavailable (upload as picked)',
        (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      debugProgressPhotoCropOverride = (_) async => throw StateError('x');
      final r = await tester.runAsync(() => cropProgressPhoto(picked));
      expect(r, isA<PhotoCropUnavailable>());
    });

    testWidgets('a confirmed crop: its bytes', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      final dir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('photo_crop_test'));
      addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
      final file = File('${dir!.path}/c.jpg');
      await tester.runAsync(() => file.writeAsBytes([7, 8, 9]));
      debugProgressPhotoCropOverride = (_) async => CroppedFile(file.path);
      final r = await tester.runAsync(() => cropProgressPhoto(picked));
      expect(r, isA<PhotoCropped>());
      expect((r! as PhotoCropped).bytes, [7, 8, 9]);
      // B-pass 521 F4: the cropped body photo does not stay in the cache.
      expect(await tester.runAsync(() => file.exists()), isFalse);
    });

    testWidgets('B-pass 521 F1: the plugin is asked for a locked 3:4 JPEG at '
        'most 1536 x 2048, quality 92, from the picked file; JPEG is what '
        'kCroppedPhotoType uploads as', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      ProgressPhotoCropRequest? seen;
      debugProgressPhotoCropOverride = (r) async {
        seen = r;
        return null;
      };
      await tester.runAsync(() => cropProgressPhoto(XFile('/x/picked.jpg')));
      expect(seen!.sourcePath, '/x/picked.jpg');
      expect(seen!.compressFormat, ImageCompressFormat.jpg);
      expect(kCroppedPhotoType, (ext: 'jpg', mime: 'image/jpeg'));
      expect(seen!.compressQuality, 92);
      expect(seen!.maxWidth, 1536);
      expect(seen!.maxHeight, 2048);
      expect(seen!.aspectRatio.ratioX, 3);
      expect(seen!.aspectRatio.ratioY, 4);
      expect(seen!.uiSettings.whereType<WebUiSettings>(), hasLength(1));
    });

    testWidgets('B-pass 521 F2: a throw while building the settings uploads '
        'the photo as picked (unavailable), never a failure', (tester) async {
      await _pumpRoot(tester, const Size(390, 844));
      var calls = 0;
      debugProgressPhotoCropOverride = (_) async {
        calls++;
        return null;
      };
      final r = await tester.runAsync(() => cropProgressPhoto(picked,
          scriptPresent: () => throw StateError('probe failed')));
      expect(r, isA<PhotoCropUnavailable>());
      expect(calls, 0);
    });
  });

  group('wiring (presence)', () {
    test('B-pass 521 F1: the progress-photo plugin call takes every '
        'argument from the request the seam sees', () {
      final src = readSourceFileStripped(
          'lib/features/profile/services/photo_crop.dart');
      final at = src.indexOf('await ImageCropper().cropImage(',
          src.indexOf('Future<PhotoCropResult> cropProgressPhoto('));
      expect(at, greaterThan(0));
      final call = src.substring(at, src.indexOf(');', at));
      for (final a in [
        'sourcePath: r.sourcePath,',
        'aspectRatio: r.aspectRatio,',
        'compressFormat: r.compressFormat,',
        'compressQuality: r.compressQuality,',
        'maxWidth: r.maxWidth,',
        'maxHeight: r.maxHeight,',
        'uiSettings: r.uiSettings,',
      ]) {
        expect(call, contains(a));
      }
      expect(':'.allMatches(call).length, 7,
          reason: 'no argument beyond the request');
    });

    test('every cropImage( in lib/ is fed by photoCropUiSettings( and never '
        'a hand-written settings list', () {
      var calls = 0;
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final src = readSourceFileStripped(f.path);
        var from = 0;
        while (true) {
          final at = src.indexOf('cropImage(', from);
          if (at < 0) break;
          calls++;
          final before = src.substring(from, at);
          expect(before.contains('photoCropUiSettings('), isTrue,
              reason: '${f.path}: a cropImage( with no photoCropUiSettings( '
                  'call before it (the web settings would be missing)');
          final close = src.indexOf(');', at);
          final args = src.substring(at, close);
          expect(RegExp(r'uiSettings:\s*\[').hasMatch(args), isFalse,
              reason: '${f.path}: a hand-written uiSettings list');
          from = at + 'cropImage('.length;
        }
      }
      expect(calls, greaterThanOrEqualTo(3),
          reason: 'the avatar, the banner and the progress-photo crop exist');
    });

    test('the profile picture / banner path has no dart:io and no File(',
        () {
      final src = readSourceFileStripped(
          'lib/features/profile/providers/profile_provider.dart');
      expect(src.contains("import 'dart:io'"), isFalse);
      expect(RegExp(r'(?<![A-Za-z0-9_])File\(').hasMatch(src), isFalse);
      expect('await cropped.readAsBytes()'.allMatches(src), hasLength(2));
    });
  });
}
