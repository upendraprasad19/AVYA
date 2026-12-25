import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The app's body is never wider: on the web and on a tablet it stands in the
/// middle of the screen at this width.
const double kAppBodyMaxWidth = 430;

/// How much larger than normal the system draws SMALL text (labels, body).
/// Newer Android versions enlarge big text less than small text, so the scale
/// is asked for a small size and never for a width or a height.
double smallTextScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) / 10;

/// Whether the screen is too narrow for its text size to hold a row of several
/// fixed parts on one line: under 270 points of width for each unit of text
/// scale. A 360-wide phone reaches it above text size 1.33, a 320-wide one
/// above 1.18; at the normal text size no phone does.
///
/// For a row whose parts cannot simply wrap (a day of the week list, a food
/// with its five numbers). A line of two parts uses `WardTwoEnds`, a sentence
/// or a label an `Expanded`. A row with more fixed parts than those says how
/// many points it [needs]; so does one that stands in a narrower box than the
/// screen. A wide browser window counts as [kAppBodyMaxWidth].
bool textRoomIsTight(BuildContext context, {double needs = 270}) =>
    math.min(MediaQuery.sizeOf(context).width, kAppBodyMaxWidth) <
    needs * smallTextScale(context);
