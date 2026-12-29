part of 'screen.dart';

extension _PrivacyDialog on _ProfileScreenState {

  // ── Privacy Dialog ──────────────────────────────────────────────

  void _showPrivacyDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: const BorderSide(color: AppColors.line2),
        ),
        title: Text(
          'Privacy & Permissions',
          style: AppTypography.h3.copyWith(color: AppColors.textPrimary),
        ),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your data is stored locally on your device. Supabase is used only for backups, AI, and community features. A Progress Review you ask for is kept in your account on our server. So is what you answer about a missed workout: the reason, sick days, what hurts, and words you type.',
              style: AppTypography.body
                  .copyWith(color: AppColors.textDim, height: 1.5),
            ),
            const SizedBox(height: 12),
            Text(
              'PERMISSIONS',
              style: AppTypography.mono.copyWith(
                color: AppColors.textMute,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '\u2022 Camera: Meal scanning\n\u2022 Microphone: Voice input. Your phone or browser turns speech into text and may send the audio to its provider.\n\u2022 Health Connect: Steps, sleep & weight\n\u2022 Photos: Only the ones you pick',
              style: AppTypography.bodySm
                  .copyWith(color: AppColors.textDim, height: 1.5),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () => _launchUrl('https://icanbefitter.com/privacy'),
              child: Row(
                children: [
                  const Icon(Icons.open_in_new, size: 14, color: AppColors.accent),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Read our Privacy Policy',
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => _launchUrl('https://icanbefitter.com/terms'),
              child: Row(
                children: [
                  const Icon(Icons.open_in_new, size: 14, color: AppColors.accent),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Terms of Service',
                      style: AppTypography.bodySm.copyWith(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'CLOSE',
              style: AppTypography.monoXs.copyWith(
                color: AppColors.accent,
                letterSpacing: 2.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
