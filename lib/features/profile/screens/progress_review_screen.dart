// AS6e-1d (OI-300): the Progress Review. Opened from the Captain's Log and from Home. Plan
// docs/plans/athlete-state-as6e1b-review-app.md.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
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
  /// The server has been asked since this screen opened, and since the facts
  /// were last missing or flagged. What it said before that is not drawn: it may
  /// say less now.
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _photos = ref.read(reviewPhotosProvider)();
    _openAfterFrame();
  }

  /// The list of the user's photos, on its way: on a new phone nothing but Home's
  /// weight card has asked for it, and a review keeps what it was written with.
  late final Future<void> _photos;

  /// A tap waits for [_photos], up to six seconds: the button says so.
  bool _preparing = false;

  ReviewInputs get _inputs => ref.read(progressReviewInputsProvider);

  static bool _free(ReviewInputs i) => i is ReviewInputsRead && i.flags.isEmpty;

  void _openAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _open());

  void _open() {
    if (!mounted) return;
    // Home's notice has done its work.
    ref.read(progressReviewNewsProvider.notifier).markRead();
    _asked = _free(_inputs);
    ref.read(progressReviewProvider.notifier).open(_inputs);
  }

  /// A free user is asked first, with the numbers of this moment. The notifier
  /// decides: without a yes, or with one to anything else, nothing is sent.
  Future<void> _ask() async {
    setState(() => _preparing = true);
    await _photos;
    if (!mounted) return;
    setState(() => _preparing = false);
    final view = reviewViewOf(_inputs, ref.read(progressReviewProvider));
    final yes = view.asksFirst ? await askForFreeReview(context) : null;
    // A sheet that went by itself is no request for another kind of review.
    if (!mounted || view.asksFirst && yes == null) return;
    await ref.read(progressReviewProvider.notifier).ask(_inputs, yes: yes);
  }

  Future<void> _editProfile() async {
    final inputs = ref.read(progressReviewInputsProvider);
    await openEditProfile(GoRouter.of(context),
        inputs is ReviewInputsRead ? inputs.gapSpot : null);
    if (mounted) _open();
  }

  @override
  Widget build(BuildContext context) {
    final inputs = ref.watch(progressReviewInputsProvider);
    final state = ref.watch(progressReviewProvider);
    ref.watch(userProfileProvider.select((p) => p[kUnitsSystemKey]));
    final free = _free(inputs);
    if (!free) _asked = false;
    final view = reviewViewOf(
        inputs,
        free && !_asked
            ? (
                owner: state.owner,
                run: state.run,
                standing: null,
                problem: null,
                passing: null,
                busy: state.busy,
              )
            : state);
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
          onPressed: () => context.go('/profile/captains-log'),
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
                preparing: _preparing,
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
                onOpenAll: () => context.push('/profile/captains-log/progress-review/all'),
                onEditProfile: _editProfile,
              ),
              // AS6e-3a: what the user can change now.
              if (view.stage == ReviewStage.done) const ReviewCards(),
            ],
          ),
        ),
      ),
    );
  }
}
