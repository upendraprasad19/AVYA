/// The ONE crop-settings builder for every `ImageCropper().cropImage` call
/// (plan `docs/plans/photo-crop.md`, PR 2a).
///
/// Why one builder: `image_cropper_for_web` throws
/// `must provide WebUiSettings to run on Web` when the settings list has no
/// [WebUiSettings], and the profile picture / banner crop only ever passed
/// [AndroidUiSettings], so both always failed on the web app. Every cropper
/// asks this builder, so the web settings cannot go missing again (pinned:
/// every `cropImage(` in `lib/` is preceded by a `photoCropUiSettings(` call).
///
/// Context: the web crop page is pushed with `Navigator.of(context)`; the
/// builder reads the ROOT navigator's context at crop time
/// ([rootNavigatorKey], the object `AppRouter.navigatorKey` is; imported
/// from its own file so this one stays out of the router's import graph),
/// never a caller's, because a caller (a sheet,
/// a screen) may be gone by the time the picker returns.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image_cropper/image_cropper.dart';

import 'package:icanbefitter/core/router/root_navigator_key.dart';
import 'package:icanbefitter/core/theme/colors.dart';

import 'photo_crop_script_stub.dart'
    if (dart.library.js_interop) 'photo_crop_script_web.dart' as script;

/// Whether the cropper can run: always true off the web; on the web,
/// whether `window.Cropper` (Cropper.js, `web/vendor/cropperjs/`) loaded.
bool photoCropScriptPresent() => script.cropperScriptLoaded();

/// What [photoCropUiSettings] answers.
sealed class PhotoCropSetup {
  const PhotoCropSetup();
}

/// Settings for every platform; pass [settings] as `cropImage`'s
/// `uiSettings`.
final class PhotoCropReady extends PhotoCropSetup {
  const PhotoCropReady(this.settings);
  final List<PlatformUiSettings> settings;
}

/// No root navigator (the app is tearing down): treat as a cancel, silently.
final class PhotoCropNoRoot extends PhotoCropSetup {
  const PhotoCropNoRoot();
}

/// On the web, Cropper.js is not loaded: the crop page would strand the
/// user, so the crop is unavailable.
final class PhotoCropNoScript extends PhotoCropSetup {
  const PhotoCropNoScript();
}

/// The web crop box: as wide as the screen allows (16 px each side, at most
/// 500), as tall as [ratio] (width / height) asks, never taller than the
/// screen minus 200 (app bar + the page's padded action row). Ints, as
/// [CropperSize] takes. The plugin's default 500 x 500 clips a phone.
CropperSize photoCropWebSize(Size screen, double ratio) {
  final width = math.max(1, math.min(screen.width - 32, 500).floor());
  final height = math.max(
    1,
    math.min(width / ratio, screen.height - 200).floor(),
  );
  return CropperSize(width: width, height: height);
}

/// Crop settings for Android, iOS and the web, or why there are none.
///
/// [ratio] is width / height of the crop (avatar 1, banner 3) and sizes the
/// web box; [androidInitPreset] is the preset uCrop opens on.
/// [scriptPresent] is a seam for tests (the VM always has "the script").
PhotoCropSetup photoCropUiSettings({
  required String title,
  required bool lockRatio,
  bool circle = false,
  double ratio = 3 / 4,
  CropAspectRatioPreset? androidInitPreset,
  bool Function() scriptPresent = photoCropScriptPresent,
}) {
  final root = rootNavigatorKey.currentContext;
  if (root == null) return const PhotoCropNoRoot();
  if (!scriptPresent()) return const PhotoCropNoScript();

  final screen = MediaQuery.maybeSizeOf(root) ?? const Size(360, 640);
  final style = circle ? CropStyle.circle : CropStyle.rectangle;
  return PhotoCropReady([
    AndroidUiSettings(
      toolbarTitle: title,
      toolbarColor: AppColors.bg,
      toolbarWidgetColor: AppColors.textPrimary,
      backgroundColor: AppColors.bg,
      activeControlsWidgetColor: AppColors.accent,
      cropStyle: style,
      initAspectRatio: androidInitPreset,
      lockAspectRatio: lockRatio,
      hideBottomControls: false,
    ),
    IOSUiSettings(
      title: title,
      aspectRatioLockEnabled: lockRatio,
      resetAspectRatioEnabled: !lockRatio,
      rotateButtonsHidden: false,
      cropStyle: style,
    ),
    WebUiSettings(
      context: root,
      presentStyle: WebPresentStyle.page,
      viewwMode: WebViewMode.mode_1,
      dragMode: WebDragMode.move,
      rotatable: true,
      zoomable: true,
      size: photoCropWebSize(screen, ratio),
      translations: WebTranslations(
        title: title,
        rotateLeftTooltip: 'Rotate left',
        rotateRightTooltip: 'Rotate right',
        cancelButton: 'Cancel',
        cropButton: 'Done',
      ),
    ),
  ]);
}

/// The user-facing reason when the crop cannot run (the web script did not
/// load). Generic in every build (rule 17).
/// Shown after "Upload failed: " (`profile_content.dart`).
const String kPhotoCropUnavailableMessage =
    'the photo editor did not load. Reload the page and try again.';

/// Debug-only log for the crop paths (rule 17: no detail in release).
void photoCropLog(String message) {
  if (kDebugMode) debugPrint('[photo_crop] $message');
}
