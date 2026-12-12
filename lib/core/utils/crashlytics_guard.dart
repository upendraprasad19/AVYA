import 'package:flutter/foundation.dart';

/// Whether `FirebaseCrashlytics.instance` may be touched (OI-540; recurrence of
/// b2e9d3). Firebase and Crashlytics are initialised only off the web
/// (`main.dart`), so on web the instance throws; debug builds never report.
///
/// Pure so a VM test can drive the truth table: `kIsWeb` is a compile-time
/// constant a test cannot flip. Call sites use [crashlyticsAvailable], never
/// this function with their own arguments.
bool crashlyticsEnabled({required bool isWeb, required bool isDebug}) =>
    !isWeb && !isDebug;

/// The ONE guard every `FirebaseCrashlytics.instance` use outside `main.dart`
/// sits behind. A derived sweep (`crashlytics_guard_test.dart`) fails a use
/// without it.
bool get crashlyticsAvailable =>
    crashlyticsEnabled(isWeb: kIsWeb, isDebug: kDebugMode);
