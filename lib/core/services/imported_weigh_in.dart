import 'package:icanbefitter/features/profile/services/weigh_in_profile_write.dart';

import '../utils/ist_date.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';

/// A weight read from Health Connect / HealthKit, with the moment it was measured.
typedef ImportedWeight = ({double kg, DateTime measuredAt});

/// Stores [reading] as the weigh-in of the day it was MEASURED on, unless that day has one, and, when no later weigh-in
/// exists, as the profile's weight too (OI-713). Until then the last reading of seven days was stored as today's
/// weigh-in, every day again, and the profile never heard of it.
///
/// True when it wrote a weigh-in. Nothing is written for a day after today, for a weight the app would refuse, or on a
/// phone that holds no profile yet: the sync runs before the restore, and a row stored now would go up over the one the
/// account has for that day. The next launch reads the same seven days again.
Future<bool> storeImportedWeighIn(ImportedWeight reading, {DateTime? now}) async {
  final owner = HiveUserSession.currentOwnerFullId;
  final kg = reading.kg;
  if (!kg.isFinite || kg <= 0 || kg > 500) return false;
  final wall = now ?? nowWall();
  final day = istDateStr(reading.measuredAt);
  if (day.compareTo(istDateStr(wall)) > 0) return false;

  final profile = HiveService.instance.userBox.get('profile');
  if (profile is! Map || profile['current_weight_kg'] is! num) return false;

  final box = HiveService.instance.healthBox;
  final key = 'weight_$day';
  if (box.get(key) != null) return false;
  await box.put(key, {
    'type': 'weight_log',
    'date': day,
    'weight_kg': kg,
    'source': 'health_connect',
    'created_at': wall.toUtc().toIso8601String(),
  });

  final newest = !box.keys.any((k) => k is String && k.startsWith('weight_') && k.compareTo(key) > 0);
  if (newest) await writeWeighInToProfile(kg, owner: owner);
  return true;
}
