import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// Above the sign-in form after a sign-up that waits for the link in the mail.
class ConfirmationSentNotice extends StatelessWidget {
  const ConfirmationSentNotice({super.key, required this.email});

  final String email;

  @override
  Widget build(BuildContext context) => Semantics(
        // The bar it took the place of was read out as well.
        liveRegion: true,
        container: true,
        child: Container(
          key: const ValueKey('confirmation_sent_notice'),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(AppRadius.sharp),
            border: Border.all(color: AppColors.accent),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Check your email',
                style: AppTypography.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'We sent a confirmation link to $email. Open it (look in spam '
                'too), then come back and sign in here.',
                style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
              ),
            ],
          ),
        ),
      );
}
