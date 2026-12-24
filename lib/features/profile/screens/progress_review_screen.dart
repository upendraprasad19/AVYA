// AS6e-1d (OI-300): the Progress Review. Opened from REPORTS on Profile, behind
// `enable_progress_review`. Plan docs/plans/athlete-state-as6e1b-review-app.md.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/unit_prefs_rule.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../providers/captains_log_provider.dart';
import '../providers/profile_provider.dart' show userProfileProvider;
import '../providers/progress_review_inputs_provider.dart';
import '../providers/progress_review_news_provider.dart';
import '../providers/progress_review_provider.dart';
import '../services/progress_review_view.dart';
import '../services/proposals_flag.dart';
import '../widgets/progress_review/free_review_sheet.dart';
import '../widgets/progress_review/progress_review_body.dart';
import '../widgets/progress_review/review_cards.dart';

class ProgressReviewScreen extends ConsumerStatefulWidget {
  const ProgressReviewScreen({super.key});

  @override
  ConsumerState<ProgressReviewScreen> createState() =>
      _ProgressReviewScreenState();
}

class _ProgressReviewScreenState extends ConsumerState<ProgressReviewScreen> {
  @override
  void initState() {
    super.initState();
    _openAfterFrame();
  }

  ReviewInputs get _inputs => ref.read(progressReviewInputsProvider);

  void _openAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());

  void _open() {
    if (!mounted) return;
    // Home's notice has done its work.
    ref.read(progressReviewNewsProvider.notifier).markRead();
    ref.read(progressReviewProvider.notifier).open(_inputs);
  }

  /// A free user is asked first, with the numbers of this moment. The notifier
  /// decides: without a yes, or with one to anything else, nothing is sent.
  Future<void> _ask() async {
    final state = ref.read(progressReviewProvider);
    final view = reviewViewOf(_inputs, state);
    final owner = state.owner;
    final yes = view.asksFirst && owner != null
        ? await askForFreeReview(context, owner: owner, view: view)
        : null;
    if (!mounted) return;
    await ref.read(progressReviewProvider.notifier).ask(_inputs, yes: yes);
  }

  Future<void> _editProfile() async {
    await context.push('/profile/edit');
    _open();
  }

  @override
  Widget build(BuildContext context) {
    final inputs = ref.watch(progressReviewInputsProvider);
    final state = ref.watch(progressReviewProvider);
    ref.watch(userProfileProvider.select((p) => p[kUnitsSystemKey]));
    final view = reviewViewOf(inputs, state);
    // The logs came back, another account, a flag that went.
    if (view.stage == ReviewStage.checking && !view.busy) _openAfterFrame();
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.header,
        leading: IconButton(
          key: const Key('progress_review_back'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => context.go('/profile'),
        ),
        title: Text(
          ProgressReviewCopy.title,
          style: AppTypography.body.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ProgressReviewBody(
                view: view,
                period: state.standing?.period,
                profileGap: inputs is ReviewInputsRead && inputs.profileGap,
                log: inputs is ReviewInputsRead
                    ? ref.watch(captainsLogProvider)
                    : null,
                metric: UserRepository.instance.getUnitsMetric(),
                todayKey: istTodayStr(),
                onAsk: _ask,
                onOpen: _open,
                onRetryLog: () => retryCaptainsLog(ref),
                onOpenLog: () => context.go('/profile/captains-log'),
                onEditProfile: _editProfile,
              ),
              // AS6e-3a: what the user can change now.
              if (view.stage == ReviewStage.done && ProposalsFlag.enabled)
                const ReviewCards(),
            ],
          ),
        ),
      ),
    );
  }
}
