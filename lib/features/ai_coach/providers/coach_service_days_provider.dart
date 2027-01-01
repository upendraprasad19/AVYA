import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/rank_rules.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

/// The days of service the coach's header names: the number of the Service
/// Record and the rank ladder (`rankServiceDaysOf`, the same two arguments).
/// Asked at each build, so a tab left open overnight counts on. Null when
/// nothing tells it.
final coachServiceDaysProvider = Provider<int? Function()>((ref) {
  final profile = ref.watch(userProfileProvider);
  return () {
    String? created;
    try {
      created = SupabaseService.instance.currentUser?.createdAt;
    } catch (_) {
      // No client yet: the onboarding stamp alone decides.
    }
    return rankServiceDaysOf(
      profile['onboarding_completed_at'],
      created == null ? null : DateTime.tryParse(created),
      nowWall(),
    );
  };
});
