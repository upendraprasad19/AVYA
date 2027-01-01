import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/payment_copy.dart';
import 'package:icanbefitter/core/copy/pro_benefits.dart';
import 'package:icanbefitter/core/copy/progress_photo_copy.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/bare_input_decoration.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/play_billing_service.dart';
import 'package:icanbefitter/core/services/rating_ask.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/promo_price.dart';
import 'package:icanbefitter/shared/widgets/paywall_play_body.dart';
import 'package:icanbefitter/shared/widgets/paywall_unavailable_body.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart' show subscriptionInfoProvider;
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

/// Shows the single, reusable paywall bottom sheet.
///
/// This is the ONLY paywall UI in the app. Never create custom paywall modals.
///
/// Usage:
/// ```dart
/// showPaywallSheet(context, feature: 'AI Food Analysis');
/// ```
void showPaywallSheet(BuildContext context, {required String feature}) {
  RatingAsk.instance.paywallShown();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    transitionAnimationController: AnimationController(
      vsync: Navigator.of(context),
      duration: const Duration(milliseconds: 350),
    ),
    useSafeArea: true,
    builder: (_) => PaywallSheet(feature: feature),
  );
}

/// TRUE when [feature] is a general "go PRO" affordance rather than a specific
/// locked feature.
///
/// Matched trimmed + case-insensitively so a call site passing `'pro'` or
/// `'PRO Upgrade'` cannot slip a tautology back into the letterhead.
bool isGenericUpgradeLabel(String feature) {
  final f = feature.trim().toLowerCase();
  // Derived from the constants, never re-typed. A literal 'pro upgrade' here
  // could silently drift from `genericUpgradeProfile` and leave that surface
  // rendering the tautology again.
  return f.isEmpty ||
      f == PaywallSheet.genericUpgrade.toLowerCase() ||
      f == PaywallSheet.genericUpgradeProfile.toLowerCase();
}

/// The paywall hero letterhead title for [feature].
///
/// A specific gated feature names itself ("Progress Photos is a PRO feature").
/// A general upgrade prompt must NOT, or the letterhead reads "PRO is a PRO
/// feature" — which is exactly what the Profile upgrade chip, the subscription
/// card and the expiry renew banner rendered before this existed.
///
/// Pure and top-level so it is directly testable without pumping the sheet,
/// whose `initState` fires telemetry and whose tree needs Riverpod + Hive.
String paywallLetterheadTitle(String feature) => isGenericUpgradeLabel(feature)
    ? 'Unlock every PRO feature'
    : '$feature is a PRO feature';

class PaywallSheet extends ConsumerStatefulWidget {
  /// Sentinel for entry points that are a GENERAL upgrade prompt rather than a
  /// specific locked feature — the Profile upgrade chip, the subscription card,
  /// and the expiry renew banner. The user tapped "upgrade"; they did not walk
  /// into a gate.
  ///
  /// Without this, those call sites fed a bare label into the
  /// `'<feature> is a PRO feature'` letterhead and rendered the tautologies
  /// "PRO is a PRO feature" / "PRO Upgrade is a PRO feature" — on the three
  /// highest-intent surfaces in the app. See [_featureTitle].
  static const String genericUpgrade = 'PRO';

  /// The Profile FREE PLAN → UPGRADE chip's sentinel.
  ///
  /// Deliberately a DIFFERENT string from [genericUpgrade], and that difference
  /// is load-bearing (Hermes L1). `initState` logs `paywall_shown` with
  /// `feature=<raw value>`, so collapsing this site onto `'PRO'` — which the
  /// first version of this fix did — would have merged the Profile chip's
  /// funnel segment into the same bucket as the subscription card and the
  /// renew banner, silently ending a conversion series that predates this
  /// batch. A query filtering `feature=PRO Upgrade` would return zero from
  /// that build forward.
  ///
  /// [isGenericUpgradeLabel] matches BOTH, so the letterhead is fixed for both
  /// while telemetry stays distinguishable. The paywall's own diagnose-doc
  /// (c2b8e5) promised exactly this preservation; the first cut broke it.
  static const String genericUpgradeProfile = 'PRO Upgrade';

  /// The feature token for every "phases after Phase I" gate (graduation,
  /// phase unlock card, plan-expired card, the phase variant sheet). Letterhead:
  /// "Phase Progression is a PRO feature".
  ///
  /// Was `'Phases 2-12'` until 2026-11-25 (OI-348 Landing 3a, P1: phases do
  /// not stop at XII). The `paywall_shown feature=` funnel value changes with
  /// it on purpose: pre-launch, testing accounts only (root CLAUDE.md §1), so
  /// no real series is cut (see the [genericUpgradeProfile] note on why such
  /// a change is otherwise not made silently).
  static const String phaseProgressionFeature = 'Phase Progression';

  final String feature;

  const PaywallSheet({super.key, required this.feature});

  @override
  ConsumerState<PaywallSheet> createState() => _PaywallSheetState();
}

class _PaywallSheetState extends ConsumerState<PaywallSheet> {
  String _selectedPlan = 'yearly';
  bool _isProcessing = false;

  // Promo code state
  final TextEditingController _promoController = TextEditingController();
  bool _promoValidating = false;
  bool _promoApplied = false;
  int _promoDiscountPct = 0;
  String? _promoError;

  // Audit 2026-05-12 P2-C — paywall funnel events. `_upgradeTapped`
  // distinguishes "user closed without action" from "user tapped upgrade
  // (paywall_upgrade_tapped already fired in _handleUpgrade)".
  bool _upgradeTapped = false;

  /// The neutral card's inline failure line (CHECK MY PRO STATUS could not
  /// reach the server). Null = none. Purchase mode keeps its snackbar.
  String? _statusMessage;

  /// OI-519: this sheet draws the Google Play body (a Play build WITH its SDK
  /// key). Decided once in [initState].
  late final bool _playBody;

  /// Something can be bought from THIS sheet: the Razorpay body, or the Play
  /// body. A Play build without its key sells nothing: every line of the
  /// neutral body applies to it exactly as to `none`.
  bool get _sells => PurchaseMode.current.showsRazorpay || _playBody;

  static final List<String> _proBenefits = ProBenefits.all;

  /// The hero letterhead title. Delegates to the pure, tested
  /// [paywallLetterheadTitle].
  String get _featureTitle => _freeAiEndsSoon
      ? PurchaseCopy.freeAiEndsTitle
      : paywallLetterheadTitle(widget.feature);

  /// Opened from Home's card in the last free days, before the end.
  bool get _freeAiEndsSoon =>
      widget.feature == PurchaseCopy.freeAiEndedFeature &&
      ref.watch(freeAiStateProvider) == FreeAiState.endsSoon;

  /// Feature-specific compelling copy for the paywall subtitle.
  String get _featureSubtitle {
    switch (widget.feature) {
      case PaywallSheet.phaseProgressionFeature:
        return 'You crushed Phase 1. Unlock progressive phases to keep building strength and muscle.';
      case 'Higher daily AI coach limit':
        return 'Dedicated coaching with higher daily limits.';
      case 'Scan Meal':
        return 'Snap a photo of your plate and get instant macro breakdown.';
      case 'Cart Auditor':
        return 'Audit your grocery cart for macro-friendly swaps and better nutrition.';
      case 'AI Food Analysis':
        return 'Let AI analyse what you ate and log it instantly with accurate macros.';
      case 'Weekly AI Report':
        return 'Receive detailed weekly nutrition insights powered by AI.';
      case ProgressPhotoCopy.paywallFeature:
        return ProgressPhotoCopy.paywallSubtitle;
      case 'Morning Alert':
        return 'Wake up to AI-personalised motivation and daily plan reminders.';
      case 'Photo Analysis':
        return 'Send photos to your AI coach for instant meal analysis, form checks, and more.';
      case 'Protein Alerts':
        return 'Get a nudge when your protein is falling short, while the day can still be saved.';
      case 'Plateau Check':
        return 'Get told the moment your progress stalls, with the change that breaks it.';
      case 'Diet Strategy':
        return 'Low carb and keto targets, set for your goal.';
      case 'Diet Supplements':
        return 'A daily supplement card and a protein shake in your plan.';
      case ProposalCopy.paywallFeature:
        return ProposalCopy.paywallSubtitle;
      case PurchaseCopy.freeAiEndedFeature:
        return _freeAiEndsSoon
            ? PurchaseCopy.freeAiEndsSoon
            : PurchaseCopy.freeAiEnded;
      case 'More Templates':
        return PurchaseCopy.templateLimit(purchaseUi: _sells);
      case 'Day Swaps':
        return 'Life happens. Move a workout to another day this week without losing your plan.';
      default:
        // A binary that sells nothing never says "upgrade" (ADR-0022).
        return _sells
            ? 'Upgrade to PRO and unlock your full potential.'
            : PurchaseCopy.defaultSubtitle;
    }
  }

  @override
  void initState() {
    super.initState();
    // Audit 2026-05-12 P2-C — funnel event 1/3. Logs the feature gate
    // that surfaced the paywall so conversion analytics can attribute
    // upgrade taps to specific PRO features.
    unawaited(ErrorTelemetry.logEvent(
      'paywall_shown',
      message: 'feature=${widget.feature}',
    ));
    // ADR-0022: a sheet that sells nothing is a dead end for the user; count
    // it separately so the rate is measurable. `paywall_shown` above keeps its
    // exact message in every mode (the funnel series do not break).
    final mode = PurchaseMode.current;
    _playBody = mode.showsPlayBilling && ref.read(playStoreProvider).hasKey;
    if (!_sells) {
      unawaited(ErrorTelemetry.logEvent(
        'paywall_unavailable_shown',
        message: 'feature=${widget.feature}',
      ));
    }
    // OI-519: which body a Play build drew. Without the SDK key it falls back
    // to the neutral body, and that misbuild is counted on its own.
    if (mode.showsPlayBilling) {
      unawaited(ErrorTelemetry.logEvent(
        _playBody ? 'paywall_play_shown' : 'play_billing_key_missing',
        message: 'feature=${widget.feature}',
      ));
    }
  }

  @override
  void dispose() {
    _promoController.dispose();
    // Audit 2026-05-12 P2-C — funnel event 3/3. Fires only when the user
    // closed the sheet WITHOUT tapping UPGRADE TO PRO. Distinguishes
    // "dismiss" (didn't convert) from "upgrade tap in flight" (still
    // converting via Razorpay WebView).
    if (!_upgradeTapped) {
      unawaited(ErrorTelemetry.logEvent(
        'paywall_dismissed',
        message: 'feature=${widget.feature}',
      ));
    }
    super.dispose();
  }

  /// Validate promo code via the validate-promo Edge Function.
  Future<void> _validatePromoCode() async {
    final code = _promoController.text.trim();
    if (code.isEmpty) return;

    setState(() {
      _promoValidating = true;
      _promoError = null;
      _promoApplied = false;
      _promoDiscountPct = 0;
    });

    try {
      // Route through callFunction (refreshes the JWT first) — a raw invoke on an
      // aged/backgrounded web token 401s silently (§2.31); validate-promo is authed.
      // Surfaced by the multi-line-aware gate fix (Unit 1, 2026-06-13).
      // OI-414: validate-promo spends one check unit per call (until the hourly
      // limit), so a gateway 502/503/504 must not be sent again by the wrapper (the
      // user sees "Network error. Try again." and taps once more instead).
      final response = await SupabaseService.instance.callFunction(
          'validate-promo', body: {'code': code}, spendsQuotaPerCall: true);

      final data = response.data as Map<String, dynamic>?;
      if (data == null) {
        setState(() {
          _promoError = 'Unable to validate code';
          _promoValidating = false;
        });
        return;
      }

      if (data['valid'] == true) {
        setState(() {
          _promoApplied = true;
          _promoDiscountPct = (data['discount_pct'] as num).toInt();
          _promoError = null;
          _promoValidating = false;
        });
      } else {
        setState(() {
          _promoError = data['reason'] as String? ?? 'Invalid code';
          _promoApplied = false;
          _promoValidating = false;
        });
      }
    } catch (e) {
      setState(() {
        _promoError = 'Network error. Try again.';
        _promoValidating = false;
      });
    }
  }

  /// Discounted charge in **paise**, by the one promo-price rule the server
  /// also charges by: `discountedPaise` (`lib/core/utils/promo_price.dart`,
  /// server port `supabase/functions/_shared/promo_price.ts`, OI-608; first
  /// aligned in the in-sync sweep 2026-06-07 / F35). Rounding at paise granularity here —
  /// not at rupee granularity — is what keeps the displayed price equal to the
  /// amount Razorpay is actually asked to charge. The old helper rounded in
  /// whole rupees, so e.g. ₹349 @ 15% displayed ₹297 while the server charged
  /// 29 665 paise (₹296.65).
  int _discountedPaise(int basePrice) {
    final basePaise = basePrice * 100;
    if (!_promoApplied || _promoDiscountPct <= 0) return basePaise;
    return discountedPaise(basePaise, _promoDiscountPct);
  }

  /// Discounted price in whole rupees, derived from the server-consistent
  /// paise figure (used for the coarse `monthlyCostOfYearly` / `savingsPercent`
  /// derivations where sub-rupee precision is immaterial). The user-facing
  /// price label uses [_formatPriceFromPaise] so it shows the exact charge.
  int _discountedPrice(int basePrice) => (_discountedPaise(basePrice) / 100).round();

  Future<void> _handleUpgrade() async {
    if (_isProcessing) return;

    // Audit 2026-05-12 P2-C — funnel event 2/3. Fires the moment the user
    // taps the UPGRADE TO PRO button, BEFORE Razorpay/network. Captures
    // intent independent of whether the payment ultimately succeeds.
    _upgradeTapped = true;
    unawaited(ErrorTelemetry.logEvent(
      'paywall_upgrade_tapped',
      message: 'feature=${widget.feature} plan=$_selectedPlan'
          '${_promoApplied ? " promo_pct=$_promoDiscountPct" : ""}',
    ));

    if (kIsWeb) {
      // §4.6 kill-switch — old pre-web-checkout behavior preserved verbatim.
      // ⚠ Per-browser scope (plan-review round-1 P2-7): configBox is
      // device-local, so this rolls back ONE browser, not the fleet; fleet
      // rollback = redeploy.
      if (ref.read(razorpayServiceProvider).webCheckoutDisabled) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Payments are only available in the mobile app. Download ICANBEFITTER to upgrade.',
              style: AppTypography.bodySm,
            ),
            backgroundColor: AppColors.card,
            duration: const Duration(seconds: 4),
          ),
        );
        return;
      }
      // Web checkout active — flow exactly like mobile: sheet pops,
      // openCheckout opens the browser checkout (razorpay_service web branch).
    }

    setState(() => _isProcessing = true);

    // Brief pause so the spinner is visible before Razorpay opens
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    Navigator.of(context).pop();
    // openCheckout is now async (waits for server-side order creation).
    // Fire-and-forget — the paywall sheet is dismissed above, and Razorpay
    // SDK callbacks fire from its own channel (not this future).
    // A7 / B5 D9-D10 — canonical provider path.
    unawaited(ref.read(razorpayServiceProvider).openCheckout(
      plan: _selectedPlan,
      promoCode: _promoApplied ? _promoController.text.trim() : null,
      discountPct: _promoApplied ? _promoDiscountPct : null,
      onSuccess: () {
        // PRO activated optimistically by RazorpayService._handlePaymentSuccess;
        // background confirmation happens automatically.
      },
      onFailure: () {
        // Payment failed or order creation failed — user can retry from any
        // PRO feature tap. RazorpayService already showed an appropriate
        // error snackbar.
      },
    ));
  }

  Future<void> _handleRestore() async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _statusMessage = null;
    });

    try {
      // A7 / B5 D9-D10 — canonical provider path.
      await ref.read(subscriptionServiceProvider).refreshFromSupabase();
      if (!mounted) return;
      Navigator.of(context).pop();
      final isPro = ref.read(subscriptionServiceProvider).isPro();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isPro
                ? 'PRO restored successfully'
                : 'No active subscription found. Contact support if this is wrong.',
            style: AppTypography.bodySm,
          ),
          backgroundColor: isPro ? AppColors.ok : AppColors.card,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      debugPrint('[PaywallSheet._handleRestore] $e');
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('paywall_restore_purchase_failed',
          message: clipped));
      if (!mounted) return;
      if (!_sells) {
        // The neutral card's only action failed: say so inside the card (a
        // snackbar would sit behind this modal sheet).
        setState(() {
          _isProcessing = false;
          _statusMessage = PurchaseCopy.checkStatusFailed;
        });
        return;
      }
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not verify purchase. Check your connection and try again.',
            style: AppTypography.bodySm,
          ),
          backgroundColor: AppColors.card,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // ADR-0022 / plan section 4: in a binary with no purchase UI the same sheet
    // renders the neutral body (no price, no promo, no purchase button). The
    // purchase build below is untouched.
    //
    // OI-519: a Play build draws the Play body FIRST (every price from Google
    // Play, no promo box, no website); without its SDK key it sells nothing
    // and draws the neutral body. The Razorpay body below is never reached.
    if (_playBody) {
      return PaywallPlayBody(
        title: _featureTitle,
        subtitle: _featureSubtitle,
        benefits: _proBenefits,
        feature: widget.feature,
        onUpgradeTapped: () => _upgradeTapped = true,
        onClose: () => Navigator.of(context).pop(),
      );
    }
    if (!_sells) {
      return PaywallUnavailableBody(
        title: _featureTitle,
        subtitle: _featureSubtitle,
        benefits: _proBenefits,
        isProcessing: _isProcessing,
        statusMessage: _statusMessage,
        onCheckStatus: _handleRestore,
        onClose: () => Navigator.of(context).pop(),
      );
    }

    // Format prices from AppConstants (never hardcode)
    final monthlyBase = AppConstants.monthlyPriceInr;
    final yearlyBase = AppConstants.yearlyPriceInr;
    final monthlyFinal = _discountedPrice(monthlyBase);
    final yearlyFinal = _discountedPrice(yearlyBase);

    // Display labels are derived from the server-consistent paise figure so the
    // shown price equals what Razorpay charges (in-sync sweep / F35). Shows
    // paise only when a promo produces a fractional rupee; whole-rupee prices
    // render exactly as before.
    final monthlyPrice = _formatPriceFromPaise(_discountedPaise(monthlyBase));
    final yearlyPrice = _formatPriceFromPaise(_discountedPaise(yearlyBase));
    final isReferralTrial = ref
        .watch(subscriptionInfoProvider.select((s) => s.isReferralTrial));
    final monthlyCostOfYearly = (yearlyFinal / 12).round();
    final savingsPercent = (((monthlyFinal * 12 - yearlyFinal) /
                (monthlyFinal * 12)) *
            100)
        .round();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
        border: Border(
          top: BorderSide(color: AppColors.line2, width: 1),
          left: BorderSide(color: AppColors.line2, width: 1),
          right: BorderSide(color: AppColors.line2, width: 1),
        ),
      ),
      child: SafeArea(
        child: SheetFrame(
          scrolls: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              AppSpacing.stackL,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [

                // Hero letterhead
                WardLetterhead(
                  eyebrow: 'GO PRO',
                  title: _featureTitle,
                  divider: false,
                  padding: EdgeInsets.zero,
                ),
                const SizedBox(height: AppSpacing.stackS),
                const WardRule(gold: true, margin: EdgeInsets.zero),
                const SizedBox(height: AppSpacing.stackM),

                // Subtitle
                Text(
                  _featureSubtitle,
                  style: AppTypography.body.copyWith(
                    color: AppColors.textDim,
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: AppSpacing.stackL),

                // Benefits list
                WardCard(
                  variant: WardCardVariant.inset,
                  padding: const EdgeInsets.all(AppSpacing.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'WHAT YOU UNLOCK',
                        style: AppTypography.mono.copyWith(
                          color: AppColors.textMute,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.stackS),
                      ..._proBenefits.map(
                        (benefit) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.check,
                                color: AppColors.accent,
                                size: 15,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  benefit,
                                  style: AppTypography.body.copyWith(
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSpacing.stackL),

                // Pricing cards — annual pre-selected
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedPlan = 'monthly'),
                        child: _PricingCard(
                          label: 'MONTHLY',
                          price: monthlyPrice,
                          period: 'PER MONTH',
                          isSelected: _selectedPlan == 'monthly',
                          originalPrice:
                              _promoApplied ? _formatPrice(monthlyBase) : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedPlan = 'yearly'),
                        child: _PricingCard(
                          label: 'YEARLY',
                          price: yearlyPrice,
                          period: 'PER YEAR',
                          isSelected: _selectedPlan == 'yearly',
                          savings: 'SAVE $savingsPercent%',
                          subtitle: '\u20B9$monthlyCostOfYearly/mo',
                          originalPrice:
                              _promoApplied ? _formatPrice(yearlyBase) : null,
                        ),
                      ),
                    ),
                  ],
                ),

                // OI-341 Piece B2b — a referral-trial user's paid days start
                // when the free days end (copy only; gates nothing).
                if (isReferralTrial) ...[
                  const SizedBox(height: AppSpacing.stackS),
                  Text(
                    PaymentCopy.trialStackingNotice,
                    key: const ValueKey('paywall-trial-stacking-notice'),
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
                  ),
                ],

                const SizedBox(height: AppSpacing.stackM),

                // Promo code input
                _buildPromoCodeSection(),

                const SizedBox(height: AppSpacing.stackM),

                // CTA button
                WardButton(
                  label: _isProcessing ? '...' : 'UPGRADE TO PRO',
                  onPressed: _isProcessing ? null : _handleUpgrade,
                  variant: WardButtonVariant.primary,
                  fullWidth: true,
                ),

                const SizedBox(height: AppSpacing.stackS),

                // Dismiss + Restore row
                // A Wrap: with large system text on a narrow phone RESTORE goes
                // to a second line instead of past the edge (OI-715).
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        'MAYBE LATER',
                        style: AppTypography.monoXs.copyWith(
                          color: AppColors.textMute,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    Text(
                      '·',
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.textGhost,
                      ),
                    ),
                    TextButton(
                      onPressed: _isProcessing ? null : _handleRestore,
                      child: Text(
                        'RESTORE',
                        style: AppTypography.monoXs.copyWith(
                          color: AppColors.accent,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Builds the promo code input field with Apply button + status.
  Widget _buildPromoCodeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Container(
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.input,
                  borderRadius: BorderRadius.circular(AppRadius.sharp),
                  border: Border.all(
                    color: _promoApplied
                        ? AppColors.ok.withValues(alpha: 0.45)
                        : _promoError != null
                            ? AppColors.bad.withValues(alpha: 0.45)
                            : AppColors.line2,
                    width: 2,
                  ),
                ),
                child: TextField(
                  controller: _promoController,
                  enabled: !_promoApplied && !_promoValidating,
                  textCapitalization: TextCapitalization.characters,
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                  decoration: InputDecoration(
                    hintText: 'PROMO CODE',
                    hintStyle: AppTypography.mono.copyWith(
                      color: AppColors.textMute,
                      letterSpacing: 2,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    isDense: true,
                  ).bare,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.stackS),
            SizedBox(
              height: 40,
              child: _promoValidating
                  ? const SizedBox(
                      width: 40,
                      child: Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                    )
                  : WardButton(
                      label: _promoApplied ? 'APPLIED' : 'APPLY',
                      onPressed:
                          _promoApplied ? null : _validatePromoCode,
                      variant: _promoApplied
                          ? WardButtonVariant.ghost
                          : WardButtonVariant.outline,
                      size: WardButtonSize.small,
                      fullWidth: false,
                    ),
            ),
          ],
        ),

        // Status message
        if (_promoApplied)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Row(
              children: [
                const Icon(Icons.check_circle, size: 14, color: AppColors.ok),
                const SizedBox(width: 4),
                Text(
                  '$_promoDiscountPct% off applied',
                  style: AppTypography.monoXs.copyWith(
                    color: AppColors.ok,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
        if (_promoError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              _promoError!,
              style: AppTypography.bodySm.copyWith(color: AppColors.bad),
            ),
          ),
      ],
    );
  }

  /// Format price with thousands separator for Indian rupees.
  static String _formatPrice(int price) {
    if (price >= 1000) {
      final thousands = price ~/ 1000;
      final remainder = price % 1000;
      if (remainder == 0) return '$thousands,000';
      return '$thousands,${remainder.toString().padLeft(3, '0')}';
    }
    return '$price';
  }

  /// Format a paise amount as an Indian-rupee price string, matching exactly
  /// what `create-razorpay-order` will charge (in-sync sweep / F35). Whole
  /// rupees render via [_formatPrice] (unchanged, no decimals); a fractional
  /// rupee from a promo shows two-decimal paise (e.g. 29 665 paise → "296.65").
  static String _formatPriceFromPaise(int paise) {
    final rupees = paise ~/ 100;
    final paiseRem = paise % 100;
    final whole = _formatPrice(rupees);
    if (paiseRem == 0) return whole;
    return '$whole.${paiseRem.toString().padLeft(2, '0')}';
  }
}

class _PricingCard extends StatelessWidget {
  final String label;
  final String price;
  final String period;
  final bool isSelected;
  final String? savings;
  final String? subtitle;
  final String? originalPrice;

  const _PricingCard({
    required this.label,
    required this.price,
    required this.period,
    required this.isSelected,
    this.savings,
    this.subtitle,
    this.originalPrice,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: isSelected ? AppColors.accentSoft : AppColors.input,
        borderRadius: BorderRadius.circular(AppRadius.sharp),
        border: Border.all(
          color: isSelected ? AppColors.accent : AppColors.line2,
          width: 2,
        ),
      ),
      child: Column(
        children: [
          if (savings != null)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(
                savings!,
                style: AppTypography.monoXs.copyWith(
                  color: AppColors.bgDeep,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          Text(
            label,
            style: AppTypography.mono.copyWith(
              color: AppColors.textMute,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 4),
          if (originalPrice != null) ...[
            Text(
              '\u20B9$originalPrice',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.textMute,
                decoration: TextDecoration.lineThrough,
                decorationColor: AppColors.textMute,
              ),
            ),
            const SizedBox(height: 2),
          ],
          // One line that shrinks to its card: a price is never cut (OI-715).
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '\u20B9',
                  style: AppTypography.h3.copyWith(
                    fontSize: 16,
                    color: originalPrice != null
                        ? AppColors.ok
                        : AppColors.textPrimary,
                  ),
                ),
                Text(
                  price,
                  style: AppTypography.h1.copyWith(
                    fontSize: 28,
                    color: originalPrice != null
                        ? AppColors.ok
                        : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            period,
            style: AppTypography.monoXs.copyWith(
              color: AppColors.textMute,
              letterSpacing: 1.5,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: AppTypography.bodySm.copyWith(
                color: AppColors.textMute,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
