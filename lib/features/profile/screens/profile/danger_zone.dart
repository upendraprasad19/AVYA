part of 'screen.dart';

extension _DangerZone on _ProfileScreenState {

  // ── #9 Leaving the service (was "Danger Zone") ─────────────────────

  Widget _buildDangerZone(VoidCallback onNotifications) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: LeavingSection(
          onNotifications: onNotifications,
          onDelete: () => context.push('/profile/delete-account'),
        ),
      );
}
