import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../profile/providers/photo_check_in_provider.dart';
import '../../profile/services/photo_check_in_flow.dart';

/// The weekly photo check-in row on the weight sheet (weight photo timeline,
/// slice 1; plan `docs/plans/weight-photo-checkin.md`, 3.4).
///
/// Open (no photo held this IST week): the label and an ADD PHOTO button.
/// Done: the label with a tick; a user with no weekly limit also gets ADD
/// ANOTHER PHOTO. A free user's done state has no control, and nothing here
/// sells or names the paid tier (founder decision D4).
///
/// Whether the ROW exists is decided once by the sheet (latched in its
/// `initState`); everything that changes afterwards changes inside this
/// widget, so the sheet's autofocused weight field is never re-created.
///
/// An outcome's message is drawn INSIDE the row while the sheet is open (a
/// snackbar would sit behind the modal sheet) and as a snackbar, through the
/// messenger captured before the first await, when SAVE has already closed
/// the sheet during the upload.
class WeightPhotoCheckInRow extends ConsumerStatefulWidget {
  const WeightPhotoCheckInRow({super.key, required this.currentWeight});

  /// The weight to store with the photo, read at the moment of the tap. Null
  /// when the sheet holds no weight the user typed now or logged today.
  final double? Function() currentWeight;

  /// Test seam: the calls the add flow makes (null in production).
  @visibleForTesting
  static PhotoCheckInDeps? debugDepsForTests;

  @override
  ConsumerState<WeightPhotoCheckInRow> createState() =>
      _WeightPhotoCheckInRowState();
}

class _WeightPhotoCheckInRowState extends ConsumerState<WeightPhotoCheckInRow> {
  bool _busy = false;
  String? _message;

  Future<void> _onAdd() async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    final outcome = await runPhotoCheckIn(
      context,
      weightKg: widget.currentWeight(),
      deps: WeightPhotoCheckInRow.debugDepsForTests ?? const PhotoCheckInDeps(),
    );
    final text = switch (outcome) {
      PhotoCheckInOutcome.added => ProgressPhotoCopy.checkInSaved,
      PhotoCheckInOutcome.weeklyUsed => ProgressPhotoCopy.checkInWeeklyUsed,
      PhotoCheckInOutcome.tryLater => ProgressPhotoCopy.checkInTryLater,
      PhotoCheckInOutcome.failed => ProgressPhotoCopy.checkInFailed,
      PhotoCheckInOutcome.cancelled => null,
    };
    if (mounted) {
      setState(() {
        _busy = false;
        // The done state already says a photo is in.
        _message = outcome == PhotoCheckInOutcome.added ? null : text;
      });
      return;
    }
    if (text == null) return;
    messenger.showSnackBar(
      wardMessage(
        text,
        tone: switch (outcome) {
          PhotoCheckInOutcome.added => WardMessageTone.ok,
          PhotoCheckInOutcome.failed => WardMessageTone.bad,
          _ => WardMessageTone.plain,
        },
        floating: true,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(photoCheckInProvider);
    final done = state.doneThisWeek;
    final showAdd = !done || state.canAddMore;
    return Container(
      key: const ValueKey('weight_photo_check_in_row'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.bgRaise,
        borderRadius: BorderRadius.circular(AppRadius.sharp),
        border: Border.all(color: AppColors.line2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Icon(
                  done ? Icons.check_circle : Icons.photo_camera_outlined,
                  size: 18,
                  color: done ? AppColors.ok : AppColors.accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    done
                        ? ProgressPhotoCopy.checkInDone
                        : ProgressPhotoCopy.checkInOpen,
                    style: AppTypography.monoXs.copyWith(
                      color: AppColors.textDim,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: SizedBox(
                      key: ValueKey('weight_photo_check_in_busy'),
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.accent),
                    ),
                  )
                else if (showAdd)
                  TextButton(
                    key: const ValueKey('weight_photo_check_in_add'),
                    onPressed: _onAdd,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      foregroundColor: AppColors.accent,
                    ),
                    child: Text(
                      done
                          ? ProgressPhotoCopy.checkInAddAnother
                          : ProgressPhotoCopy.checkInAdd,
                      style: AppTypography.mono.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(right: 6, bottom: 6),
              child: Text(
                _message!,
                key: const ValueKey('weight_photo_check_in_message'),
                style: AppTypography.bodyS.copyWith(color: AppColors.textDim),
              ),
            ),
        ],
      ),
    );
  }
}
