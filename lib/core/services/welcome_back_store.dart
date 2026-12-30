/// When Home's welcome-back card was put away, and which missed day's question
/// was opened from it (plan docs/plans/2026-12-30-welcome-back.md). On the phone
/// only: a second phone may greet once more.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../utils/ist_date.dart';
import 'error_telemetry.dart';
import 'hive_service.dart';
import 'hive_user_session.dart';

class WelcomeBackStore {
  WelcomeBackStore._();
  static final WelcomeBackStore instance = WelcomeBackStore._();

  /// One JSON string in `workoutBox`: it goes with the account's boxes, and the
  /// walks that take every Map of the box do not see it.
  static const String key = 'welcome_back';
  static const String killSwitch = 'disable_welcome_back';

  /// Goes up with every change.
  final ValueNotifier<int> revision = ValueNotifier(0);

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return true;
    }
  }

  static final RegExp _day = RegExp(r'^20\d\d-\d\d-\d\d$');

  String? _read(String field) {
    try {
      final raw = HiveService.instance.workoutBox.get(key);
      final map = raw is String ? jsonDecode(raw) : null;
      final v = map is Map ? map[field] : null;
      return v is String && _day.hasMatch(v) ? v : null;
    } catch (_) {
      return null; // no session, or not readable: never put away
    }
  }

  /// The IST day it was last put away.
  String? get doneOn => _read('done_on');

  /// The missed day whose question was opened from it on [doneOn].
  String? get ask => _read('ask');

  void putAway({String? ask}) {
    if (HiveUserSession.currentOwnerFullId == null) return;
    // Readable at once: Hive fills the box before it writes the file.
    unawaited(HiveService.instance.workoutBox
        .put(key, jsonEncode({'done_on': istTodayStr(), 'ask': ?ask}))
        .catchError((Object e, StackTrace st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'welcome_back_write'));
    }));
    revision.value++;
  }
}
