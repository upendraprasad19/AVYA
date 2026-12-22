// AS2b1 (OI-299): the Captain's Log: what the user's own logs say about them,
// each entry with how much data stands behind it. Built only from Hive (the
// reads are synchronous, so there is no loading state). Free for every user.
// Opened from REPORTS on Profile, behind `enable_captains_log`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/captains_log_news_provider.dart';
import '../providers/captains_log_provider.dart';
import '../services/captains_log.dart';
import '../services/captains_log_flag.dart';
import '../services/proposals_flag.dart';
import '../widgets/captains_log/captains_log_entry_card.dart';
import '../widgets/proposal_cards.dart';
import '../widgets/stopped_proposals.dart';

class CaptainsLogScreen extends ConsumerStatefulWidget {
  const CaptainsLogScreen({super.key});

  @override
  ConsumerState<CaptainsLogScreen> createState() => _CaptainsLogScreenState();
}

class _CaptainsLogScreenState extends ConsumerState<CaptainsLogScreen> {
  /// The entries Home has been told of in this opening.
  final _told = <CaptainsLogKind>{};

  /// After a frame that shows an entry Home has not been told of: it is not
  /// news there any more (AS2c). Also one that becomes known while the log is
  /// open (a retry, a meal logged from another screen). The switch is asked
  /// first, so the notifier is not even created while it is off.
  void _tellHome(CaptainsLog log) {
    if (!CaptainsLogFlag.enabled) return;
    final known = knownKindsOf(log);
    if (_told.containsAll(known)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(captainsLogNewsProvider.notifier).opened(known)) {
        _told.addAll(known);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(captainsLogProvider);
    if (read != null) _tellHome(read);
    final log = read ?? const CaptainsLog([]);
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        leading: IconButton(
          key: const Key('captains_log_back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.go('/profile'),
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
                  : CaptainsLogCopy.introEmpty,
              style: AppTypography.bodyM
                  .copyWith(color: AppColors.textDim, height: 1.4),
            ),
            const SizedBox(height: 14),
            // AS3a: the open proposals (dark).
            if (ProposalsFlag.enabled) const ProposalCards(limit: 3),
            for (final entry in log.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: CaptainsLogEntryCard(
                  key: ValueKey('captains_log_${entry.kind.name}'),
                  entry: entry,
                ),
              ),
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
            // AS3b-2: the suggestions turned off (dark).
            if (ProposalsFlag.enabled) const StoppedProposals(),
          ],
        ),
      ),
    );
  }
}
