import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';

/// The background of a [wardMessage]: the theme's own, done, or failed.
enum WardMessageTone { plain, ok, bad }

/// The one short message at the bottom of the screen. Returns the bar; the
/// caller shows it on its own messenger, which it often took before an await:
/// `messenger.showSnackBar(wardMessage('Saved.'))`.
///
/// Text, line and corners come from the theme's `snackBarTheme`. It always
/// leaves by itself, with an [action] too.
SnackBar wardMessage(
  String text, {
  Key? key,
  WardMessageTone tone = WardMessageTone.plain,
  bool floating = false,
  Duration duration = const Duration(seconds: 4),
  SnackBarAction? action,
  VoidCallback? onVisible,
}) =>
    SnackBar(
      key: key,
      content: Text(text),
      backgroundColor: switch (tone) {
        WardMessageTone.plain => null,
        WardMessageTone.ok => AppColors.ok,
        WardMessageTone.bad => AppColors.bad,
      },
      behavior: floating ? SnackBarBehavior.floating : null,
      duration: duration,
      persist: false,
      action: action == null || tone == WardMessageTone.plain
          ? action
          : SnackBarAction(
              key: action.key,
              label: action.label,
              // The theme's gold cannot be read on these two.
              textColor: action.textColor ?? AppColors.textPrimary,
              onPressed: action.onPressed,
            ),
      onVisible: onVisible,
    );
