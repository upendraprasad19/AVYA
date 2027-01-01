import 'package:flutter/material.dart';

/// For a field that stands in a box of its own. The app's theme gives every
/// field an outline and a fill, and `border: InputBorder.none` alone does not
/// take them away: the theme's enabled and focused borders still win, so such a
/// field drew a second frame inside its box.
extension BareInputDecoration on InputDecoration {
  InputDecoration get bare => copyWith(
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
      );
}
