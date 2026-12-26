/// What a progress-photo crop answered, and the pure rule that turns it into
/// the upload (plan `docs/plans/photo-crop.md`, PR 2b, Change 1b).
///
/// This file imports nothing but `dart:typed_data` and `XFile`, so the
/// repository can take a [PhotoCropper] without reaching the crop plugin, the
/// router or a `BuildContext` (those live in `photo_crop.dart`).
library;

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart' show XFile;

/// The answer of one crop.
sealed class PhotoCropResult {
  const PhotoCropResult();
}

/// The user confirmed a crop: [bytes] is a JPEG.
final class PhotoCropped extends PhotoCropResult {
  const PhotoCropped(this.bytes);
  final Uint8List bytes;
}

/// The user backed out of the crop (or there was no screen to crop on).
final class PhotoCropCancelled extends PhotoCropResult {
  const PhotoCropCancelled();
}

/// The cropper could not run. The photo is uploaded as it was picked (fail
/// open: a broken cropper must never stop a photo from saving).
final class PhotoCropUnavailable extends PhotoCropResult {
  const PhotoCropUnavailable(this.error);
  final Object error;
}

/// Crops a picked photo. Production: `cropProgressPhoto` (`photo_crop.dart`).
typedef PhotoCropper = Future<PhotoCropResult> Function(XFile picked);

/// The type of a cropped photo: the cropper always writes JPEG (uCrop with
/// `compressFormat: jpg`; the web plugin's canvas `toBlob('image/jpeg')`).
const ({String ext, String mime}) kCroppedPhotoType =
    (ext: 'jpg', mime: 'image/jpeg');

/// What to upload after a crop: the crop's JPEG; the ORIGINAL bytes and type
/// when the cropper was unavailable; null (upload nothing) when cancelled.
({Uint8List bytes, ({String ext, String mime}) type})? resolveCroppedUpload({
  required PhotoCropResult result,
  required Uint8List originalBytes,
  required ({String ext, String mime}) originalType,
}) =>
    switch (result) {
      PhotoCropped(:final bytes) => (bytes: bytes, type: kCroppedPhotoType),
      PhotoCropUnavailable() => (bytes: originalBytes, type: originalType),
      PhotoCropCancelled() => null,
    };
