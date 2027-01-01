part of 'screen.dart';

extension _CompactHeader on _AiCoachScreenState {
  /// One row over the picture (founder 2027-01-01): the moving compass, the
  /// name with the Captain's four bars, the days of service with the PRO tag
  /// under the bars, and the menu. The upgrade door of a free account is in
  /// the menu and, near the daily limit, over the text box.
  Widget _buildCompactHeader(bool isPro) {
    // OI-479 — "Clear conversation" is disabled while a reply is in flight
    // (text `send` and `sendWithMedia` both hold this flag).
    final isSending = ref.watch(sendMessageProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          CoachCompass(thinking: isSending || _isUploadingMedia),
          const SizedBox(width: 12),
          Expanded(
            child: CoachNameBlock(
              isPro: isPro,
              serviceDays: ref.watch(coachServiceDaysProvider)(),
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(
              Icons.more_vert,
              color: AppColors.textPrimary,
              size: 22,
            ),
            color: AppColors.cardHi,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
              side: const BorderSide(color: AppColors.line),
            ),
            onSelected: (value) {
              switch (value) {
                case 'clear':
                  unawaited(confirmClearCoachConversation(context, ref));
                  break;
                case 'upgrade':
                  showPaywallSheet(context,
                      feature: 'Higher daily AI coach limit');
                  break;
              }
            },
            itemBuilder: (context) =>
                coachHeaderMenuItems(isPro: isPro, isSending: isSending),
          ),
        ],
      ),
    );
  }
}

/// "Aye Captain" and "Day N of service", with the Captain's bars and the PRO
/// tag in ONE column beside them: the same left and right edge, so the tag
/// never seems to cross the rank. Shrinks as a whole when it has no room.
class CoachNameBlock extends StatelessWidget {
  const CoachNameBlock({
    super.key,
    required this.isPro,
    required this.serviceDays,
  });

  final bool isPro;

  /// Null or 0: nothing tells the days yet, so the line says nothing.
  final int? serviceDays;

  static const double _badgeWidth = 36;
  static const List<Shadow> _shadow = [
    Shadow(color: AppColors.inkShadow, blurRadius: 6, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    final days = serviceDays ?? 0;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(children: [
            Text(
              'Aye Captain',
              maxLines: 1,
              softWrap: false,
              style: AppTypography.h3
                  .copyWith(fontSize: 18, height: 1.2, shadows: _shadow),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 13),
              child: SizedBox(
                key: ValueKey('coach_rank_bars'),
                width: _badgeWidth,
                height: 15,
                // The app's own Captain insignia, cut to its four bars.
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: ClipRect(
                    child: Align(
                      widthFactor: 0.7,
                      heightFactor: 0.52,
                      child: WardRankInsignia(rankCode: 'Capt', size: 48),
                    ),
                  ),
                ),
              ),
            ),
          ]),
          if (days > 0 || isPro)
            TableRow(children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  days > 0 ? 'Day $days of service' : '',
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.body.copyWith(
                    fontSize: 12.5,
                    height: 1.2,
                    color: AppColors.textPrimary.withValues(alpha: 0.9),
                    shadows: _shadow,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 13, top: 4),
                child: isPro
                    ? const CoachProTag(width: _badgeWidth, height: 17)
                    : const SizedBox(width: _badgeWidth),
              ),
            ]),
        ],
      ),
    );
  }
}

/// OI-479 (diagnose 5970aa) — "Clear conversation". HIDES the thread (the
/// marker in `CoachChatClear`); nothing is deleted and the coach keeps its
/// long-term memory. Asks first. A reply that started while the dialog was
/// open (a retry tap, a photo upload finishing into `sendWithMedia`) cancels
/// the clear: that turn's row predates the marker, so its reply would vanish.
/// Pending action cards (meal / workout / tool APPLY) are deliberately left
/// alone (coordinator call C2: they are actions, not conversation).
///
/// A top-level function so a widget test can drive it with a real `ref`.
Future<void> confirmClearCoachConversation(
    BuildContext context, WidgetRef ref) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.card,
      title: Text(
        'Clear this chat?',
        style: AppTypography.body.copyWith(
          fontWeight: FontWeight.w800,
          color: AppColors.textPrimary,
        ),
      ),
      content: Text(
        'Messages leave this screen. Your coach still remembers your '
        'goals, injuries and preferences.',
        style: AppTypography.body.copyWith(color: AppColors.textDim),
      ),
      actions: [
        TextButton(
          key: const ValueKey('coach_clear_cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('CANCEL'),
        ),
        TextButton(
          key: const ValueKey('coach_clear_confirm'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('CLEAR', style: TextStyle(color: AppColors.accent)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  if (ref.read(sendMessageProvider)) return;
  // The header runs this unawaited: a throw here (the user box closed by a
  // sign-out mid-flow) would reach the zone as an uncaught error. Report it
  // and tell the user nothing was cleared (B-pass F2).
  final bool cleared;
  try {
    cleared = await CoachChatClear.clear();
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'coach_chat_clear_failed'));
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            "Couldn't clear this chat. Try again.",
            style: AppTypography.body.copyWith(color: AppColors.bad),
          ),
          backgroundColor: AppColors.card,
        ),
      );
    }
    return;
  }
  if (!cleared || !context.mounted) return;
  ref.invalidate(chatHistoryProvider);
}

/// The AI Coach overflow menu (OI-466). A top-level function, not a member of
/// the `_CompactHeader` extension, so a test can pump the exact entries the
/// real header offers: it needs no `ref` and no `context`. The menu holds, on
/// a free account, the door to PRO, and `Clear conversation`. The coach lives
/// in the app only, so there is no channel switch in this menu (OI-466,
/// OI-683). A build that sells nothing (ADR-0022) keeps the door as plain
/// information, without gold.
///
/// OI-479: `Clear conversation` is disabled while [isSending] (a reply is in
/// flight); it opens a confirmation dialog in the header's handler.
List<PopupMenuEntry<String>> coachHeaderMenuItems({
  required bool isPro,
  bool isSending = false,
}) {
  PopupMenuItem<String> item(String value, IconData icon, String label,
          {required Color ink, bool enabled = true, bool strong = false}) =>
      PopupMenuItem(
        value: value,
        enabled: enabled,
        child: Row(
          children: [
            Icon(icon, size: 18, color: strong ? ink : AppColors.textDim),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                label,
                style: AppTypography.body.copyWith(
                  color: ink,
                  fontWeight: strong ? FontWeight.w700 : null,
                ),
              ),
            ),
          ],
        ),
      );
  return [
    if (!isPro && showsUpgradeAffordance())
      item('upgrade', Icons.star, 'Upgrade to PRO',
          ink: AppColors.accent, strong: true)
    else if (!isPro)
      item('upgrade', Icons.info_outline, PurchaseCopy.seeWhatProIncludes,
          ink: AppColors.textPrimary),
    item('clear', Icons.delete_outline, 'Clear conversation',
        ink: AppColors.textPrimary, enabled: !isSending),
  ];
}
