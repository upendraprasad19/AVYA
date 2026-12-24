import 'package:flutter/widgets.dart';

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
/// many points it [needs].
bool textRoomIsTight(BuildContext context, {double needs = 270}) =>
    MediaQuery.sizeOf(context).width < needs * smallTextScale(context);
