import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/spacing.dart';

/// What a [showWardSheet] is painted on.
enum WardSheetSurface {
  /// `card`, rounded at the top.
  card,

  /// The page colour, rounded at the top.
  page,

  /// Nothing: the sheet paints itself.
  clear,
}

/// The one way to open a bottom sheet. Its inside is a `SheetFrame`, which
/// brings the handle and the close button.
///
/// [tall] lets it grow past 9/16 of the screen, and keeps it below the status
/// bar. A sheet with a text field needs it.
Future<T?> showWardSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  WardSheetSurface surface = WardSheetSurface.card,
  bool tall = true,
  bool enableDrag = true,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: tall,
      useSafeArea: tall,
      enableDrag: enableDrag,
      backgroundColor: switch (surface) {
        WardSheetSurface.card => AppColors.card,
        WardSheetSurface.page => AppColors.bg,
        WardSheetSurface.clear => Colors.transparent,
      },
      shape: surface == WardSheetSurface.clear
          ? null
          : const RoundedRectangleBorder(
              borderRadius:
                  BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
            ),
      builder: builder,
    );
