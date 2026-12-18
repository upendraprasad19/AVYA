import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:icanbefitter/core/services/provider_retry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/razorpay_service.dart';
import 'package:icanbefitter/core/services/usage_counter_service.dart';
import 'app.dart';

/// PROD entry point — production Supabase + Razorpay live key + clean logo.
/// Run with: flutter run --dart-define-from-file=.env.prod --flavor prod -t lib/main_prod.dart
/// Build with: flutter build apk --dart-define-from-file=.env.prod --flavor prod -t lib/main_prod.dart
///
/// Heavy services (SeedService, Supabase, OneSignal) are deferred to
/// SplashScreen so the UI appears instantly — same pattern as main.dart.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Initialize Hive — registers adapters and opens all 10 boxes.
  //    Must complete before runApp() so Riverpod providers can read boxes.
  await HiveService.instance.init();

  // 2. Usage-counter reset. NO session is open yet, so this call returns at
  //    once (a4d71c): the daily reset of a user's counters runs from the day
  //    rollover once the session opens (restoring screen / app resume). Kept as
  //    a harmless no-op; it must never stamp the shared configBox again.
  await UsageCounterService.instance.checkAndResetCounters();

  // 3. Initialize Razorpay checkout handler (no-op on web).
  RazorpayService.instance.initialize();

  // SeedService, Supabase, and OneSignal are deferred to SplashScreen
  // so the UI appears immediately instead of after a 30-50s black screen.

  runApp(
    const ProviderScope(
      retry: appProviderRetry,
      child: ICanBeFitterApp(),
    ),
  );
}
