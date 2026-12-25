import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// The parts of an "own items" section that every tab draws the same way:
/// YOUR FOODS on Nutrition and YOUR EXERCISES on Train (OI-714, diagnose
/// `4d9a2f`). This file holds no section widget; each tab keeps its own list.
///
/// Both parts exist because the same two `Row`s were typed twice and both ran
/// off the right edge of a narrow phone. The rule they hold:
///
///   * a LABEL gives way (one line, an ellipsis);
///   * a SENTENCE wraps (it is never cut);
///   * an ACTION never shrinks and never leaves the screen.
///
/// A sentence never goes in a `Row`: a `Row` cannot wrap.

/// The no-break space, built from its code point and never typed: an invisible
/// character in a source file is a trap (root CLAUDE.md 4.9). The words of an
/// action are joined with it so that a line breaks BEFORE the action, never
/// inside it.
final String _noBreakSpace = String.fromCharCode(0xA0);

/// The height of the strip of item chips: 68 at the normal text size, of which
/// 46 is the chip's two lines of text, so it grows with the system text size
/// and the second line is never cut.
double ownItemsStripHeight(BuildContext context) =>
    22 + 46 * smallTextScale(context);

/// The header of an own-items section: a mono title on the left and one gold
/// pill on the right. When the two do not fit (a narrow phone with very large
/// system text) the TITLE shortens with an ellipsis; the pill keeps its place
/// at the right edge and its whole label.
class OwnItemsHeader extends StatelessWidget {
  const OwnItemsHeader({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.mono.copyWith(
              color: AppColors.textMute,
              letterSpacing: 2,
            ),
          ),
        ),
        GestureDetector(
          onTap: onAction,
          child: WardChip(label: actionLabel, tone: WardChipTone.gold),
        ),
      ],
    );
  }
}

/// The one-sentence hint of an EMPTY own-items section, with the action named
/// inside the sentence and tappable there: "[lead][action][tail]".
///
/// It is ONE paragraph, so it wraps at any width and text size. Only the
/// action's own words take the tap. The pattern is the app's existing one for
/// tappable words in a sentence (the consent lines of the welcome and sign-in
/// screens): a `TapGestureRecognizer` owned and disposed by the state.
///
/// NOT a `WidgetSpan`: the framework scales a `WidgetSpan` child by the system
/// text size and a `Text` inside it scales again, so the action would be drawn
/// at the scale squared.
class OwnItemsEmptyHint extends StatefulWidget {
  const OwnItemsEmptyHint({
    super.key,
    required this.lead,
    required this.action,
    required this.tail,
    required this.onAction,
  });

  /// The words before the action, with their trailing space.
  final String lead;

  /// The tappable words, as the section's pill names them.
  final String action;

  /// The words after the action, with their leading space.
  final String tail;

  final VoidCallback onAction;

  @override
  State<OwnItemsEmptyHint> createState() => _OwnItemsEmptyHintState();
}

class _OwnItemsEmptyHintState extends State<OwnItemsEmptyHint> {
  late final TapGestureRecognizer _tap;

  @override
  void initState() {
    super.initState();
    // Read at tap time: a rebuilt parent's new callback is the one called.
    _tap = TapGestureRecognizer(debugOwner: this)
      ..onTap = () => widget.onAction();
  }

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The sentence style is the Text's OWN style, so the system "Bold text"
    // setting is merged into it by the framework, as for any Text. The action
    // names its weight itself, so it follows the setting by hand: a Text in
    // the action's style would be drawn bold, not extra bold, with it on.
    final actionWeight = MediaQuery.boldTextOf(context)
        ? FontWeight.bold
        : FontWeight.w800;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: widget.lead),
            TextSpan(
              text: widget.action.replaceAll(' ', _noBreakSpace),
              semanticsLabel: widget.action,
              style: TextStyle(
                color: AppColors.accent,
                fontWeight: actionWeight,
              ),
              recognizer: _tap,
            ),
            TextSpan(text: widget.tail),
          ],
        ),
        style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
      ),
    );
  }
}
