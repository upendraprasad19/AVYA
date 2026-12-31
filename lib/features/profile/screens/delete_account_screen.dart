// lib/features/profile/screens/delete_account_screen.dart
//
// DPDP-compliant hard-delete flow (Task H1, APK Test #11).
//
// Two-step confirm:
//   Step 1 — Blast-radius page. Lists exactly what is deleted and what
//             stays (DPDP §6 disclosure requirement). Gold "KEEP MY
//             ACCOUNT" is the safe-path CTA. Red-outlined "CONTINUE TO DELETE" advances
//             to step 2.
//   Step 2 — Type-to-confirm. User must enter their first name (case-
//             insensitive) followed by the word DELETE (case-sensitive,
//             uppercase only). Enables the final "IRREVERSIBLE — DELETE
//             MY ACCOUNT" button (AppColors.bad background).
//
// On confirm:
//   1. Invokes delete-account Edge Function with confirmation token
//      'DELETE-MY-ACCOUNT-<userId.substring(0,8)>'.
//   2. The account is gone (200, or the sign-in service knows no such user):
//      UserRepository.instance.clearAllData() + auth.signOut() + '/sign-in'.
//   3. Anything else: a sentence for the case, no Hive wipe. A deletion that
//      did not happen is reported (OI-753): the user cannot do more about it.
//   The course of 2 and 3 is services/account_deletion.dart.

import 'dart:async';

import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SignOutScope;

import 'package:icanbefitter/core/services/deleted_account_watch.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/name_format.dart' show deleteConfirmationMatches, firstNameOf;
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/widgets/paywall_play_body.dart'
    show playManageOpenerProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/account_deletion.dart';
import 'package:icanbefitter/features/profile/providers/leaving_facts_provider.dart';
import 'package:icanbefitter/features/profile/services/leaving_words.dart';

class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() =>
      _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  // 1 = blast-radius page, 2 = type-to-confirm
  int _step = 1;
  bool _loading = false;

  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  // Validation state
  bool get _confirmValid {
    final profile = ref.read(userProfileProvider);
    final fullName = (profile['full_name'] as String?) ?? '';
    return deleteConfirmationMatches(_controller.text, fullName);
  }

  // ── Placeholder for tests — overridable ──────────────────────────
  @visibleForTesting
  Future<Map<String, dynamic>> invokeDeleteFunction(
      String confirmationToken) async {
    // §2.31 / Obs#9: callFunction refreshes the JWT before the authed invoke.
    // The raw invoke sent whatever (possibly stale, backgrounded-web) token
    // supabase-js held → delete-account 401'd → "Couldn't delete account".
    final response = await SupabaseService.instance.callFunction(
      'delete-account',
      body: {'confirmation_token': confirmationToken},
      // OI-649: an account cascade can run to the server's own 150 s cut-off; a
      // client limit under it would report a failure for a deletion that
      // succeeded, so it is the server's limit, not the 120 s default.
      timeout: const Duration(seconds: 150),
    );
    return response.data as Map<String, dynamic>? ?? {};
  }

  Future<void> _onConfirmDelete() async {
    if (!_confirmValid || _loading) return;
    setState(() => _loading = true);

    final userId = SupabaseService.instance.currentUser?.id ?? '';
    final token =
        'DELETE-MY-ACCOUNT-${userId.substring(0, userId.length >= 8 ? 8 : userId.length)}';

    // Taken now: after the sign-out the router may have left this screen.
    final messenger = ScaffoldMessenger.of(context);
    // What a session refused meanwhile means is found out below (OI-763).
    DeletedAccountWatch.ownDeletionStarted();
    String? asked;
    final code = await runAccountDeletion(
      askServer: () async {
        // Remembered only while the session is good: one that is refused before
        // the request says nothing about a deletion (OI-763).
        asked = await SupabaseService.instance.ensureFreshToken();
        if (asked != null) await DeletionAsked.remember(userId);
        return invokeDeleteFunction(token);
      },
      // A session that was dropped meanwhile leaves its last token.
      askWhoIAm: () {
        final auth = SupabaseService.instance.client.auth;
        return auth.getUser(auth.currentSession?.accessToken ?? asked);
      },
      stillThere: DeletionAsked.forget,
      release: [
        () async => SyncService.instance.cancelDelayedPushes(),
        // OI-51 round 1: account DELETION is the sharpest case of the scenario
        // this fix exists for -- the user is gone, but the handset kept
        // external_id and the Crashlytics id pointing at them. Bypassed the
        // notifier entirely, so it never reached the unbind.
        () async {
          await releaseDeviceSessionIdentity();
        },
      ],
      clearDevice: () async {
        final left = await UserRepository.instance.clearAllData();
        if (left.hasFailures) throw StateError('$left');
      },
      leave: [
        () async {
          await SupabaseService.instance.client.auth
              .signOut(scope: SignOutScope.global);
        },
      ],
      report: (e, st, reason) =>
          unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: reason)),
    );
    DeletedAccountWatch.ownDeletionEnded(
        accountGone: code == null || code == 'cleanup');
    if (mounted) {
      if (code == null || code == 'cleanup') {
        context.go('/sign-in');
      } else {
        setState(() => _loading = false);
      }
    }
    if (code != null && messenger.mounted) _showError(messenger, code);
  }

  void _showError(ScaffoldMessengerState messenger, String code) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(deleteAccountErrorText(code), style: AppTypography.body),
        backgroundColor: AppColors.bad,
        // Long enough to read an address.
        duration:
            Duration(seconds: deletionSettledByUser.contains(code) ? 4 : 10),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // ── Build ─────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new,
              color: AppColors.textPrimary, size: 20),
          onPressed: () {
            if (_step == 2) {
              // Back from step 2 goes to step 1
              setState(() {
                _step = 1;
                _controller.clear();
              });
            } else {
              context.pop();
            }
          },
        ),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: _step == 1 ? _buildStep1() : _buildStep2(),
        ),
      ),
    );
  }

  // ── Step 1 — blast radius ─────────────────────────────────────────

  TextStyle get _boxTitle => AppTypography.body
      .copyWith(color: AppColors.textPrimary, fontWeight: FontWeight.w700);

  Widget _buildStep1() {
    final facts = ref.watch(leavingFactsProvider);
    final proLoss =
        proLossWords(ref.watch(subscriptionInfoProvider), PurchaseMode.current);
    return SingleChildScrollView(
      key: const ValueKey('step1'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        12,
        AppSpacing.gutter,
        AppSpacing.stackXL,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Eyebrow
          Text(
            '⊙  ACCOUNT ERASURE  ·  DPDP',
            style: AppTypography.mono.copyWith(
              fontSize: 10,
              letterSpacing: 1.2,
              color: AppColors.bad,
            ),
          ),
          const SizedBox(height: 8),
          Container(width: 60, height: 1, color: AppColors.bad),
          const SizedBox(height: 20),

          // Title
          Text(
            'This is permanent.',
            style: AppTypography.h1,
          ),
          const SizedBox(height: 24),

          // ── What will be deleted ──────────────────────────────────
          Container(
            padding: const EdgeInsets.all(AppSpacing.cardPadding),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(
                  color: AppColors.bad.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('You will erase', style: _boxTitle),
                const SizedBox(height: 12),
                for (final (n, one, many) in [
                  (facts.workouts, 'workout', 'workouts'),
                  (facts.weeks, 'week of service', 'weeks of service'),
                ])
                  if (n != null && n > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text.rich(TextSpan(children: [
                        TextSpan(
                            text: '$n',
                            style: AppTypography.h2
                                .copyWith(color: AppColors.textPrimary)),
                        TextSpan(
                            text: '  ${n == 1 ? one : many}',
                            style: AppTypography.body
                                .copyWith(color: AppColors.textDim)),
                      ])),
                    ),
                const SizedBox(height: 4),
                ..._bullets([
                  'Your profile, workouts, meals, weight history, photos and '
                      'your ${facts.rankName == null ? '' : '${facts.rankName} '}rank.',
                  'You are signed out on every device.',
                ], color: AppColors.bad),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // OI-519: Google bills a Play subscription until it is cancelled in
          // Google Play. The server tries to cancel it on delete, best effort;
          // the user is told to cancel it first, with the link.
          if (PurchaseMode.current.showsPlayBilling &&
              ref.watch(subscriptionInfoProvider).isPlayStore) ...[
            Container(
              key: const ValueKey('delete-account-play-cancel'),
              padding: const EdgeInsets.all(AppSpacing.cardPadding),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PurchaseCopy.playDeleteCancelFirst,
                    style: AppTypography.body.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => ref.read(playManageOpenerProvider)(),
                    child: Text(
                      PurchaseCopy.playManageButton,
                      style: AppTypography.mono.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          if (proLoss != null) ...[
            Container(
              key: const ValueKey('delete-account-pro-loss'),
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.cardPadding),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border:
                    Border.all(color: AppColors.bad.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(proLoss.title, style: _boxTitle),
                  if (proLoss.body.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      proLoss.body,
                      style: AppTypography.body
                          .copyWith(color: AppColors.textDim, height: 1.4),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // ── What stays ────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(AppSpacing.cardPadding),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(AppRadius.card),
              border:
                  Border.all(color: AppColors.line2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('What stays', style: _boxTitle),
                const SizedBox(height: 12),
                ..._bullets([
                  // OI-519: a Play build never names the web payment provider.
                  PurchaseMode.current.showsPlayBilling
                      ? PurchaseCopy.playReceiptsKept
                      : 'Your Razorpay payment receipts (Razorpay retains these per Indian tax law).',
                  'Anonymous community contributions you\'ve made (custom exercises/foods you submitted to the public library — your name is removed but the entry remains).',
                  'Backups will purge within 30 days.',
                ], color: AppColors.textDim),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Cannot be undone note
          Center(
            child: Text(
              'This cannot be undone.',
              style: AppTypography.bodySm.copyWith(
                color: AppColors.textMute,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),

          const SizedBox(height: 32),

          // ── Primary CTA: keep account ─────────────────────────────
          ConstrainedBox(
            // 52 high, higher when large text takes a second line.
            constraints: const BoxConstraints(
                minWidth: double.infinity, minHeight: 52),
            child: ElevatedButton(
              onPressed: () => context.pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sharp),
                ),
                elevation: 0,
              ),
              child: Text(
                'KEEP MY ACCOUNT',
                style: AppTypography.mono.copyWith(
                  color: Colors.black,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.5,
                  fontSize: 11,
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ── Ghost CTA: continue to step 2 ────────────────────────
          ConstrainedBox(
            constraints: const BoxConstraints(
                minWidth: double.infinity, minHeight: 48),
            child: OutlinedButton(
              onPressed: () => setState(() => _step = 2),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.bad,
                side: BorderSide(color: AppColors.bad.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sharp),
                ),
              ),
              child: Text(
                'CONTINUE TO DELETE',
                textAlign: TextAlign.center,
                style: AppTypography.mono.copyWith(
                  color: AppColors.bad,
                  letterSpacing: 2.5,
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Step 2 — type-to-confirm ──────────────────────────────────────

  Widget _buildStep2() {
    final profile = ref.watch(userProfileProvider);
    final fullName = (profile['full_name'] as String?) ?? '';
    final firstName = firstNameOf(fullName);
    final hintName = firstName.isNotEmpty ? firstName : 'Avyaansh';

    return SingleChildScrollView(
      key: const ValueKey('step2'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        12,
        AppSpacing.gutter,
        AppSpacing.stackXL,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Eyebrow
          Text(
            '⊙  CONFIRM ERASURE',
            style: AppTypography.mono.copyWith(
              fontSize: 10,
              letterSpacing: 1.2,
              color: AppColors.bad,
            ),
          ),
          const SizedBox(height: 8),
          Container(width: 60, height: 1, color: AppColors.bad),
          const SizedBox(height: 20),

          // Title
          Text(
            'Type to confirm.',
            style: AppTypography.h1,
          ),
          const SizedBox(height: 8),

          Text(
            'This is irreversible. We need to be sure.',
            style: AppTypography.body.copyWith(
              color: AppColors.textDim,
            ),
          ),

          const SizedBox(height: 28),

          // Field label
          Text(
            'TYPE YOUR FIRST NAME + THE WORD DELETE',
            style: AppTypography.mono.copyWith(
              color: AppColors.textMute,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),

          // Text field
          TextFormField(
            controller: _controller,
            focusNode: _focusNode,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            style: AppTypography.body.copyWith(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: '$hintName DELETE',
              hintStyle: AppTypography.body.copyWith(
                color: AppColors.textGhost,
              ),
              filled: true,
              fillColor: AppColors.input,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                borderSide:
                    const BorderSide(color: AppColors.line2),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                borderSide:
                    const BorderSide(color: AppColors.line2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.card),
                borderSide:
                    BorderSide(color: AppColors.bad.withValues(alpha: 0.6)),
              ),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 14),
            ),
          ),

          const SizedBox(height: 8),

          // Inline hint
          Text(
            'e.g. "$hintName DELETE"  (DELETE must be uppercase)',
            style: AppTypography.bodySm.copyWith(color: AppColors.textMute),
          ),

          const SizedBox(height: 32),

          // Final delete button
          ConstrainedBox(
            // 52 high, higher when large text takes a second line.
            constraints: const BoxConstraints(
                minWidth: double.infinity, minHeight: 52),
            child: ElevatedButton(
              onPressed: _confirmValid && !_loading
                  ? _onConfirmDelete
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.bad,
                foregroundColor: Colors.white,
                disabledBackgroundColor:
                    AppColors.bad.withValues(alpha: 0.25),
                disabledForegroundColor:
                    Colors.white.withValues(alpha: 0.38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sharp),
                ),
                elevation: 0,
              ),
              child: _loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : Text(
                      'IRREVERSIBLE — DELETE MY ACCOUNT',
                      textAlign: TextAlign.center,
                      style: AppTypography.mono.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.8,
                        fontSize: 10,
                      ),
                    ),
            ),
          ),

          const SizedBox(height: 16),

          // Back link
          Center(
            child: TextButton(
              onPressed: _loading
                  ? null
                  : () => setState(() {
                        _step = 1;
                        _controller.clear();
                      }),
              child: Text(
                'BACK',
                style: AppTypography.mono.copyWith(
                  color: AppColors.textMute,
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helper ────────────────────────────────────────────────────────

  List<Widget> _bullets(List<String> texts, {required Color color}) {
    return texts
        .map(
          (t) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 8),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    t,
                    style: AppTypography.body
                        .copyWith(color: AppColors.textDim),
                  ),
                ),
              ],
            ),
          ),
        )
        .toList();
  }
}
