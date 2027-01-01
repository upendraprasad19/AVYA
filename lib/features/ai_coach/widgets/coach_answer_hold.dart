import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../repositories/coach_interaction_repository.dart';
import 'chat_bubble.dart' show coachPlainText;

/// Under the newest answer while it is marked not helpful: the next words of the
/// user say why.
const String kCoachNotHelpfulLine = 'Noted. Tell me what was off.';

enum _Choice { copy, helpful, notHelpful }

/// Press and hold an answer of the coach: Copy, Helpful, Not helpful (plan
/// docs/plans/coach-helpful.md). A right click, Enter or the menu key on the
/// focused answer, and a screen reader's actions open or do the same.
class CoachAnswerHold extends StatefulWidget {
  const CoachAnswerHold({
    super.key,
    required this.replyKey,
    required this.text,
    required this.onMarked,
    required this.child,
  });

  /// The answer's row in the chat store.
  final String replyKey;

  /// The answer as it is shown, with its colour marks.
  final String text;

  /// The mark is stored: draw the thumb.
  final VoidCallback onMarked;
  final Widget child;

  @override
  State<CoachAnswerHold> createState() => _CoachAnswerHoldState();
}

class _CoachAnswerHoldState extends State<CoachAnswerHold> {
  bool _ring = false;
  bool _open = false;

  ({bool can, bool? helpful}) get _mark =>
      CoachInteractionRepository.instance.helpfulOf(widget.replyKey);

  Future<void> _menu(Offset at) async {
    if (_open) return;
    _open = true;
    // A menu does not know of the keyboard and could open behind it.
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(HapticFeedback.selectionClick());
    final mark = _mark;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final _Choice? choice;
    try {
      choice = await showMenu<_Choice>(
        context: context,
        color: AppColors.cardHi,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: const BorderSide(color: AppColors.line),
        ),
        position: RelativeRect.fromRect(
          overlay.globalToLocal(at) & Size.zero,
          Offset.zero & overlay.size,
        ),
        items: [
          _row(_Choice.copy, Icons.copy_rounded, 'Copy'),
          if (mark.can) ...[
            _row(
              _Choice.helpful,
              Icons.thumb_up_outlined,
              'Helpful',
              on: mark.helpful == true,
            ),
            _row(
              _Choice.notHelpful,
              Icons.thumb_down_outlined,
              'Not helpful',
              on: mark.helpful == false,
            ),
          ],
        ],
      );
    } finally {
      _open = false;
    }
    if (choice != null && mounted) await _do(choice);
  }

  PopupMenuItem<_Choice> _row(
    _Choice value,
    IconData icon,
    String words, {
    bool on = false,
  }) {
    final ink = on ? AppColors.accent : AppColors.textPrimary;
    return PopupMenuItem(
      value: value,
      child: Semantics(
        selected: on,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: ink),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                words,
                style: AppTypography.body.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _do(_Choice choice) async {
    if (choice == _Choice.copy) {
      final messenger = ScaffoldMessenger.of(context);
      await Clipboard.setData(ClipboardData(text: coachPlainText(widget.text)));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Copied.'),
          duration: Duration(milliseconds: 1500),
        ),
      );
      return;
    }
    final want = choice == _Choice.helpful;
    // The same choice again takes the mark away.
    final next = _mark.helpful == want ? null : want;
    await CoachInteractionRepository.instance.markHelpful(
      widget.replyKey,
      next,
    );
    if (mounted) widget.onMarked();
  }

  void _menuAtBubble() {
    final box = context.findRenderObject()! as RenderBox;
    _menu(box.localToGlobal(const Offset(12, 12)));
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Copy'): () => _do(_Choice.copy),
        if (_mark.can) ...{
          const CustomSemanticsAction(label: 'Helpful'): () =>
              _do(_Choice.helpful),
          const CustomSemanticsAction(label: 'Not helpful'): () =>
              _do(_Choice.notHelpful),
        },
      },
      child: FocusableActionDetector(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.contextMenu): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.f10, shift: true):
              ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _menuAtBubble(),
          ),
        },
        onShowFocusHighlight: (on) => setState(() => _ring = on),
        child: GestureDetector(
          onLongPressStart: (d) => _menu(d.globalPosition),
          onSecondaryTapDown: (d) => _menu(d.globalPosition),
          // The row is as wide as the chat; only the bubble itself answers.
          behavior: HitTestBehavior.deferToChild,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.sharp),
              border: _ring ? Border.all(color: AppColors.accent) : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
