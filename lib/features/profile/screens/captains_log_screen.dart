// AS2b1 (OI-299): the Captain's Log: what the user's own logs say about them,
// each entry with how much data stands behind it. Built only from Hive (the
// reads are synchronous, so there is no loading state). Free for every user.
// Opened from REPORTS on Profile.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/captains_log_news_provider.dart';
import '../providers/captains_log_provider.dart';
import '../providers/own_logs_back.dart';
import '../services/captains_log.dart';
import '../widgets/burn_correction_line.dart';
import '../widgets/captains_log/captains_log_entry_card.dart';
import '../widgets/captains_log/low_food_day_card.dart';
import '../widgets/profile_row.dart';
import '../widgets/proposal_cards.dart';
import '../widgets/stopped_proposals.dart';

class CaptainsLogScreen extends ConsumerStatefulWidget {
  const CaptainsLogScreen({super.key});

  @override
  ConsumerState<CaptainsLogScreen> createState() => _CaptainsLogScreenState();
}

class _CaptainsLogScreenState extends ConsumerState<CaptainsLogScreen> {
  /// The entries Home has been told of in this opening; null until it has heard
  /// that the log is open at all (AS4a-2: a log with nothing known yet too).
  Set<CaptainsLogKind>? _told;

  /// After a frame that shows an entry Home has not been told of: it is not
  /// news there any more (AS2c). Also one that becomes known while the log is
  /// open (a retry, a meal logged from another screen). Refused while the own
  /// logs are not back: the log is built again on a restore's tick, and Home
  /// hears it then.
  void _tellHome(CaptainsLog log) {
    final known = knownKindsOf(log);
    if (_told?.containsAll(known) ?? false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(captainsLogNewsProvider.notifier).opened(known)) {
        _told = {...?_told, ...known};
      }
    });
  }

  Widget _card(CaptainsLogEntry entry, {bool logsBack = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: CaptainsLogEntryCard(
          key: ValueKey('captains_log_${entry.kind.name}'),
          entry: entry,
          logsBack: logsBack,
        ),
      );

  /// The burn has its question under it, once the user's days are all here.
  List<Widget> _withQuestion(CaptainsLogEntry entry, Widget card, bool back) => [
        card,
        if (back && entry.kind == CaptainsLogKind.dailyBurn)
          const LowFoodDayCard(),
      ];

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(captainsLogProvider);
    // Under a Progress Review opened from Home the log is built, not seen.
    final seen = ModalRoute.isCurrentOf(context) ?? true;
    if (read != null && seen) _tellHome(read);
    final log = read ?? const CaptainsLog([]);
    final logsBack = ref.watch(ownLogsBackProvider);
    final coming = [
      for (final e in log.entries)
        if (e.state == CaptainsLogState.needsMore) e,
    ];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        leading: IconButton(
          key: const Key('captains_log_back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/profile'),
        ),
        title: Text(
          CaptainsLogCopy.title,
          style: AppTypography.body.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              log.hasKnown
                  ? CaptainsLogCopy.introKnown
                  : logsBack
                      ? CaptainsLogCopy.introEmpty
                      : CaptainsLogCopy.introWaiting,
              style: AppTypography.bodyM
                  .copyWith(color: AppColors.textDim, height: 1.4),
            ),
            const SizedBox(height: 14),
            // AS3a: the open proposals.
            const ProposalCards(limit: 3),
            const BurnCorrectionLine(),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: WardCard(
                margin: EdgeInsets.zero,
                padding: EdgeInsets.zero,
                child: ProfileRow(
                  icon: Icons.fact_check_outlined,
                  title: ProgressReviewCopy.title,
                  subtitle: ProgressReviewCopy.rowSubtitle,
                  trailing: const ProfileRowChevron(),
                  showBorder: false,
                  onTap: () => context.go('/profile/captains-log/progress-review'),
                ),
              ),
            ),
            for (final entry in log.entries)
              if (entry.state != CaptainsLogState.needsMore)
                ..._withQuestion(entry, _card(entry), logsBack),
            if (log.hasFailed)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: WardButton(
                  key: const Key('captains_log_retry'),
                  label: CaptainsLogCopy.tryAgain,
                  variant: WardButtonVariant.outline,
                  onPressed: () => retryCaptainsLog(ref),
                ),
              ),
            // AS4a-2: what the log cannot say yet, and how far it is.
            if (coming.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 10),
                child: Semantics(
                  header: true,
                  child: const WardEyebrow(
                    CaptainsLogCopy.comingTitle,
                    key: Key('captains_log_coming'),
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
              for (final entry in coming)
                ..._withQuestion(
                    entry, _card(entry, logsBack: logsBack), logsBack),
            ],
            // AS3b-2: the suggestions turned off.
            const StoppedProposals(),
          ],
        ),
      ),
    );
  }
}
