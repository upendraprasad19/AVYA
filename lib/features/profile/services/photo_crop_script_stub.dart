// Non-web stub for the crop-script check (plan docs/plans/photo-crop.md).
// Selected by the conditional import in photo_crop.dart; off the web the
// cropper is native (uCrop / TOCropViewController) and needs no script.

import 'dart:io';

/// Always true off the web.
bool cropperScriptLoaded() => true;

/// Deletes the cropper's output file once its bytes were read: uCrop and
/// TOCropViewController write the cropped body photo into the app cache and
/// never remove it (B-pass 521 F4). Best effort: a failure keeps the file.
Future<void> deleteCropOutput(String path) async {
  try {
    await File(path).delete();
  } catch (_) {}
}
