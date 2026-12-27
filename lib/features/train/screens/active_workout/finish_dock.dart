part of 'screen.dart';

// ── Finish dock: the finish panel and the fixed FINISH button ────
//
// It sits UNDER the exercise list, never over it. The screen decides when it
// shows (`_withFinishDock`); docs/superpowers/specs/2026-12-27-workout-finish-panel-design.md.

/// From the change that leaves everything logged to the panel.
const Duration kFinishPanelDelay = Duration(seconds: 1);

const _dockDecoration = BoxDecoration(
  color: AppColors.card,
  border: Border(top: BorderSide(color: AppColors.accent, width: 0.5)),
);

class _FixedFinishButton extends StatelessWidget {
  const _FixedFinishButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('finish_fixed_button'),
        decoration: _dockDecoration,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: WardButton(
          label: WardroomCopy.activeFinishButton,
          onPressed: onPressed,
        ),
      );
}

/// Everything is logged: complete, add an exercise, or not yet. It owns the
/// duration boxes, which start from [finishSeconds] each time it opens.
class _FinishPanel extends StatefulWidget {
  const _FinishPanel({
    super.key,
    required this.data,
    required this.maxHeight,
    required this.onComplete,
    required this.onAddExercise,
    required this.onNotYet,
  });

  final ActiveWorkoutData data;
  final double maxHeight;
  final void Function(int durationSeconds) onComplete;
  final VoidCallback onAddExercise;
  final VoidCallback onNotYet;

  @override
  State<_FinishPanel> createState() => _FinishPanelState();
}

class _FinishPanelState extends State<_FinishPanel> {
  late final int _start = finishSeconds(widget.data);
  late final TextEditingController _minCtrl =
      TextEditingController(text: '${_start ~/ 60}');
  late final TextEditingController _secCtrl = TextEditingController(
      text: (_start % 60).toString().padLeft(2, '0'));

  @override
  void dispose() {
    _minCtrl.dispose();
    _secCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kg = widget.data.liveVolumeKg;
    final summary = [
      countLabel(workingSetCounts(widget.data).saved, 'set'),
      if (kg > 0)
        WardroomCopy.activeLogToastKgTemplate.replaceAll('{kg}', formatKg(kg)),
    ].join(WardroomCopy.activeLogToastSeparator);
    final duration = finishDurationSeconds(_minCtrl.text, _secCtrl.text);
    return Container(
      key: const Key('finish_panel'),
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      decoration: _dockDecoration,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Read out when it appears: nothing else says the panel opened.
            Semantics(
              liveRegion: true,
              container: true,
              child: Text(
                WardroomCopy.activeFinishPanelTitle,
                style: AppTypography.h2.copyWith(fontSize: 18),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              summary,
              style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
            ),
            const SizedBox(height: 10),
            _FinishDurationBoxes(
              minCtrl: _minCtrl,
              secCtrl: _secCtrl,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 10),
            WardButton(
              label: WardroomCopy.activeFinishPanelComplete,
              onPressed:
                  duration == null ? null : () => widget.onComplete(duration),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: WardButton(
                    label: WardroomCopy.activeAddExercise,
                    variant: WardButtonVariant.outline,
                    size: WardButtonSize.small,
                    onPressed: widget.onAddExercise,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: WardButton(
                    label: WardroomCopy.activeFinishPanelNotYet,
                    variant: WardButtonVariant.ghost,
                    size: WardButtonSize.small,
                    onPressed: widget.onNotYet,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
