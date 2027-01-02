import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:icanbefitter/core/copy/referral_copy.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/utils/referral_code_input.dart';
import 'package:icanbefitter/features/profile/providers/referral_eligibility_provider.dart';
import 'package:icanbefitter/features/profile/providers/referral_summary_provider.dart';
import 'package:icanbefitter/features/profile/repositories/referral_repository.dart';
import 'package:icanbefitter/features/profile/widgets/referrer_counters_block.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

/// Bottom sheet that shows the user's referral code with an EXPIRES IN N DAYS
/// countdown. After expiry, the badge changes to EXPIRED and the button
/// becomes REGENERATE → which asks the server for a fresh 7-day code via
/// [SupabaseService.regenerateReferralCode]. A load or regenerate that gets no
/// code shows [ReferralCopy.codeIssueFailed] with a Retry (OI-348 B2: it used
/// to do nothing at all).
class InviteFriendsSheet extends ConsumerStatefulWidget {
  const InviteFriendsSheet({
    super.key,
    this.loadCodeForTest,
    this.whatsAppShareForTest,
    this.launchForTest,
  });

  /// Test seam: replaces the referral-code load (the sheet's widget tests have
  /// no Supabase client, so without it only the REGENERATE state renders).
  /// Always null in production.
  @visibleForTesting
  final Future<({String code, DateTime expiresAt})?> Function()?
  loadCodeForTest;

  /// Test seam: forces the web-only WhatsApp button on or off (`kIsWeb` is
  /// false under `flutter test`). Always null in production.
  @visibleForTesting
  final bool? whatsAppShareForTest;

  /// Test seam: receives the WhatsApp link instead of the real launcher.
  /// Always null in production.
  @visibleForTesting
  final Future<bool> Function(Uri uri)? launchForTest;

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.card),
        ),
      ),
      builder: (_) => const InviteFriendsSheet(),
    );
  }

  @override
  ConsumerState<InviteFriendsSheet> createState() => _InviteFriendsSheetState();
}

class _InviteFriendsSheetState extends ConsumerState<InviteFriendsSheet> {
  String? _code;
  DateTime? _expiresAt;
  bool _loading = true;
  bool _regenerating = false;

  /// The last load or regenerate got no code from the server.
  bool _issueFailed = false;

  // U8 fix: "Apply someone else's code" section
  final _applyController = TextEditingController();
  bool _applying = false;
  String? _applyError;
  String? _applySuccess;

  @override
  void initState() {
    super.initState();
    _load();
    // The sheet opening is one of the credit-notice triggers. The network call
    // is single-flight only while two calls OVERLAP: the counters block mounts
    // after the code loads, so a completed first call can be followed by a
    // second one (one extra RPC, no correctness impact).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(referralCreditNoticeProvider.notifier).check();
      }
    });
  }

  @override
  void dispose() {
    _applyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final result =
        await (widget.loadCodeForTest?.call() ??
            SupabaseService.instance.getOrCreateReferralCode());
    if (mounted) {
      setState(() {
        _code = result?.code;
        _expiresAt = result?.expiresAt;
        _issueFailed = result == null;
        _loading = false;
      });
    }
  }

  Future<void> _regenerate() async {
    setState(() {
      _regenerating = true;
      _issueFailed = false;
    });
    try {
      final result = await SupabaseService.instance.regenerateReferralCode();
      if (!mounted) return;
      setState(() {
        if (result != null) {
          _code = result.code;
          _expiresAt = result.expiresAt;
        }
        _issueFailed = result == null;
      });
    } finally {
      if (mounted) setState(() => _regenerating = false);
    }
  }

  Future<void> _applyCode() async {
    final code = _applyController.text.trim().toUpperCase();
    if (code.isEmpty) return;
    setState(() {
      _applying = true;
      _applyError = null;
      _applySuccess = null;
    });
    final result = await ReferralRepository.instance.redeem(code);
    if (!mounted) return;
    if (result.success) {
      if (!result.alreadyRedeemed) {
        // The plain verify is cached for 5 minutes and would return the stale
        // local state right after a grant; the eligibility CTA is stale too.
        try {
          await ref
              .read(subscriptionServiceProvider)
              .verifyFromServer(force: true);
        } catch (_) {
          // The grant is real; the entitlement catches up on its own path.
        }
        if (!mounted) return;
        ref.invalidate(referralEligibilityProvider);
      }
      if (!mounted) return;
      setState(() {
        _applying = false;
        _applySuccess = result.alreadyRedeemed
            ? ReferralCopy.codeAlreadyApplied
            : ReferralCopy.codeApplied;
        _applyController.clear();
      });
    } else {
      setState(() {
        _applying = false;
        _applyError = result.errorMessage ?? ReferralCopy.codeApplyFailed;
      });
    }
  }

  // No `https://` on purpose (diagnose `a91d4c`): WhatsApp on an iPhone keeps
  // ONLY the link of a text that holds the Play listing with its scheme, and
  // drops the code with the rest. Without the scheme the text arrives whole
  // and WhatsApp still shows the address as a tappable link.
  static const _playStore = referralPlayLink;

  Future<void> _share() async {
    final code = _code;
    if (code == null) return;
    await Share.share(referralInviteMessage(code: code, link: _playStore));
  }

  /// Web only (diagnose `7e3b9d`): a direct way into WhatsApp with the message
  /// pre-filled. No `await` before the launch: a browser opens a new tab only
  /// inside the tap itself.
  Future<void> _shareOnWhatsApp() async {
    final code = _code;
    if (code == null) return;
    final uri = referralWhatsAppUri(
        referralInviteMessage(code: code, link: _playStore));
    final launch = widget.launchForTest ??
        (Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
    final ok = await launch(uri);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        wardMessage('Could not open WhatsApp.', tone: WardMessageTone.bad),
      );
    }
  }

  bool get _showWhatsAppShare => widget.whatsAppShareForTest ?? kIsWeb;

  bool get _isExpired =>
      _expiresAt == null || _expiresAt!.isBefore(DateTime.now());

  int get _daysRemaining {
    if (_expiresAt == null) return 0;
    return inviteDaysLeft(_expiresAt!.difference(DateTime.now()));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            20,
            AppSpacing.gutter,
            28,
          ),
          child: _loading
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SheetTopBar(),
                    Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header row
                    Row(
                      children: [
                        // Expanded so the title wraps instead of overflowing at
                        // large text sizes (unit C added the 2x-text fit test).
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SHARE & GROW',
                                style: AppTypography.mono.copyWith(
                                  color: AppColors.accent,
                                  letterSpacing: 2.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text('Invite a Friend', style: AppTypography.h2),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: AppColors.textDim,
                            size: 20,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(width: 48, height: 1.5, color: AppColors.accent),
                    const SizedBox(height: 20),

                    // Code card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.33),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            _code ?? '—',
                            style: AppTypography.h2.copyWith(
                              color: AppColors.accent,
                              letterSpacing: 2,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _isExpired
                                ? 'EXPIRED'
                                : 'EXPIRES IN $_daysRemaining DAY${_daysRemaining == 1 ? '' : 'S'}',
                            style: AppTypography.mono.copyWith(
                              fontSize: 10,
                              letterSpacing: 1.4,
                              color: _isExpired
                                  ? AppColors.bad
                                  : AppColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_issueFailed) ...[
                      const SizedBox(height: 10),
                      Row(
                        key: const ValueKey('referral-code-issue-failed'),
                        children: [
                          Expanded(
                            child: Text(
                              ReferralCopy.codeIssueFailed,
                              style: AppTypography.bodySm.copyWith(
                                color: AppColors.bad,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _regenerating ? null : _regenerate,
                            child: Text(
                              ReferralCopy.codeIssueRetry,
                              style: AppTypography.mono.copyWith(
                                fontSize: 11,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w800,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),

                    // Description
                    Text(
                      ReferralCopy.inviteDescription,
                      style: AppTypography.bodyM.copyWith(
                        color: AppColors.textDim,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // CTA button — REGENERATE when expired, SHARE when valid
                    if (_isExpired)
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _regenerating ? null : _regenerate,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.bg,
                            disabledBackgroundColor: AppColors.accent
                                .withValues(alpha: 0.5),
                            shape: const StadiumBorder(),
                          ),
                          child: _regenerating
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.bg,
                                  ),
                                )
                              : Text(
                                  'REGENERATE  →',
                                  style: AppTypography.mono.copyWith(
                                    fontSize: 13,
                                    letterSpacing: 1.4,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.bg,
                                  ),
                                ),
                        ),
                      )
                    else
                      ...[
                      WardButton(label: 'Share My Code', onPressed: _share),
                      if (_showWhatsAppShare) ...[
                        const SizedBox(height: 12),
                        WardButton(
                          key: const ValueKey('referral-share-whatsapp'),
                          label: 'Share on WhatsApp',
                          variant: WardButtonVariant.outline,
                          onPressed: _shareOnWhatsApp,
                        ),
                      ],
                    ],

                    // Unit C (OI-336): the referrer's aggregates, BELOW the Share
                    // action so a late-arriving block never shifts the code.
                    const ReferrerCountersBlock(),

                    // U8 fix: Apply someone else's referral code
                    const SizedBox(height: 28),
                    Container(
                      width: double.infinity,
                      height: 1,
                      color: AppColors.border,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'GOT A CODE?',
                      style: AppTypography.mono.copyWith(
                        fontSize: 10,
                        letterSpacing: 2,
                        color: AppColors.textDim,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _applyController,
                            style: AppTypography.bodyM.copyWith(
                              color: AppColors.textPrimary,
                            ),
                            textCapitalization: TextCapitalization.characters,
                            maxLength: 20,
                            inputFormatters: const [
                              ReferralCodeInputFormatter(),
                            ],
                            decoration: InputDecoration(
                              hintText: AppConstants.referralCodeHint,
                              hintStyle: AppTypography.bodyM.copyWith(
                                color: AppColors.textMute,
                              ),
                              counterText: '',
                              filled: true,
                              fillColor: AppColors.input,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.card,
                                ),
                                borderSide: BorderSide(color: AppColors.border),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.card,
                                ),
                                borderSide: BorderSide(color: AppColors.border),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.card,
                                ),
                                borderSide: const BorderSide(
                                  color: AppColors.accent,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _applying ? null : _applyCode,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accentSoft,
                              foregroundColor: AppColors.accent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.card,
                                ),
                                side: BorderSide(
                                  color: AppColors.accent.withValues(
                                    alpha: 0.35,
                                  ),
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            child: _applying
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.accent,
                                    ),
                                  )
                                : Text(
                                    'APPLY',
                                    style: AppTypography.mono.copyWith(
                                      fontSize: 11,
                                      letterSpacing: 1.4,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.accent,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                    if (_applySuccess != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _applySuccess!,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.ok,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (_applyError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _applyError!,
                        style: AppTypography.bodySm.copyWith(
                          color: AppColors.bad,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      ReferralCopy.friendDisclosure,
                      key: const ValueKey('referral-friend-disclosure'),
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.textDim,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
        ),
      ),
    );
  }
}

/// PURE. The invite message the share sheet sends (OI-686).
///
/// The code stands alone on its own line between asterisks (WhatsApp shows it
/// bold; other apps show the asterisks, which every code field tolerates), and
/// the message says it can be pasted whole: each code field keeps only the
/// code (`ReferralCodeInputFormatter`). Pinned by
/// `test/contracts/referral_invite_message_test.dart`.
String referralInviteMessage({required String code, required String link}) =>
    '🎯 Try AVYA — premium fitness coaching with an AI coach who actually knows you.\n\n'
    'Your invite code:\n'
    '*$code*\n\n'
    'Sign up and enter it within 7 days → 7 days of PRO, free.\n'
    'Tip: copy this whole message and paste it into the code box in the app.\n\n'
    '📲 $link';

/// The Play listing as the invite message carries it: WITHOUT a scheme
/// (diagnose `a91d4c`, measured on the founder's iPhone 2026-12-14: with
/// `https://` WhatsApp kept only the link; without it the whole text arrived
/// and the address was still tappable).
const referralPlayLink =
    'play.google.com/store/apps/details?id=com.icanbefitter.icanbefitter';

/// PURE. WhatsApp's own share link carrying [message] whole (diagnose
/// `7e3b9d`): it opens the WhatsApp app (or WhatsApp Web) with the text
/// pre-filled and lets the person pick the chat. `api.whatsapp.com/send`, not
/// the short `wa.me`: the short address's redirect turns an emoji into U+FFFD
/// (diagnose `a91d4c`).
Uri referralWhatsAppUri(String message) => Uri.parse(
    'https://api.whatsapp.com/send?text=${Uri.encodeComponent(message)}');

/// The days a code still works, a day begun counted whole: a code of seven days made this second has 7, not 6.
@visibleForTesting
int inviteDaysLeft(Duration left) =>
    (left.inSeconds / Duration.secondsPerDay).ceil().clamp(0, 7);
