// Non-web stub for the crop-script check (plan docs/plans/photo-crop.md).
// Selected by the conditional import in photo_crop.dart; off the web the
// cropper is native (uCrop / TOCropViewController) and needs no script.

/// Always true off the web.
bool cropperScriptLoaded() => true;
