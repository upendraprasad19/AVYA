// Web implementation of the crop-script check (plan docs/plans/photo-crop.md).
// Selected by the conditional import in photo_crop.dart keyed
// `dart.library.js_interop` (precedent: razorpay_web_checkout_web.dart).
//
// image_cropper_for_web builds `Cropper` (Cropper.js, vendored in
// web/vendor/cropperjs/ and loaded by web/index.html) inside a delayed
// future and swallows a crop error, so a missing script would strand the
// user on a crop page whose only exit cancels. The app asks this first.

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Whether `window.Cropper` exists.
bool cropperScriptLoaded() => globalContext.has('Cropper');

/// On the web the crop output is an in-memory blob URL, not a file: nothing
/// to delete here (the page frees it on reload).
Future<void> deleteCropOutput(String path) async {}
