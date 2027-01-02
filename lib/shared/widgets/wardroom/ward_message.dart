import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/typography.dart';

/// The background of a [wardMessage]: the theme's own, done (green), failed or
/// refused (red). One with an UNDO stays plain.
enum WardMessageTone { plain, ok, bad }

/// The one short message at the bottom of the screen. Returns the bar; the
/// caller shows it on its own messenger, which it often took before an await:
/// `messenger.showSnackBar(wardMessage('Saved.'))`.
///
/// 14 px, dark on green and red (founder, 2027-01-02: pale text there had a
/// contrast of 2.2 and 3.5). Line and corners come from the theme. It always
/// leaves by itself, with an [action] too: Flutter keeps a bar with an action and
/// ignores its duration otherwise, and a late tap on an old UNDO restored an old
/// delete (OI-676).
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
      content: Text(
        text,
        style: AppTypography.body.copyWith(
          color: tone == WardMessageTone.plain
              ? AppColors.textPrimary
              : AppColors.bgDeep,
        ),
      ),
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
              textColor: action.textColor ?? AppColors.bgDeep,
              onPressed: action.onPressed,
            ),
      onVisible: onVisible,
    );
