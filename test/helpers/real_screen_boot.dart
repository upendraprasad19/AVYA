// A REAL screen on real Hive, for a widget test (AS1b3, OI-711): the boot of
// test/profile/profile_units_row_test.dart as an importable helper, so the
// Profile and Nutrition screens can be pumped whole. A COPY: that test keeps
// its own boot.
//
// The recipe (each line is load-bearing, see the units-row test and root
// CLAUDE.md 4.9): GoogleFonts are primed in a first test, before
// `path_provider` is mocked; Hive is opened lazily inside `runAsync`; the
// library seed is marked done (its thousands of writes, started in the
// fake-async zone, would keep `Hive.close()` waiting); the Supabase client
// never connects; sync is paused; the tear-downs are bounded.
//
// ONE boot per test file: a second boot waits on Hive file writes the first
// screen started in the fake-async zone. Change state inside the boot with
// [RealScreenBoot.seedState] and [RealScreenBoot.settle].
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/shared/providers/sync_state_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

class _IdleSync extends SyncStateNotifier {
  @override
  SyncState build() => const SyncIdle();
}

const kRealScreenUser = 'abab7777-ffff-ffff-ffff-ffffffffffff';

class RealScreenBoot {
  RealScreenBoot(this._prefix);
  final String _prefix;
  late Directory _tempDir;
  var _hiveReady = false;

  /// Registers the file's `setUpAll`, `tearDownAll` and the font-priming
  /// first test. Call once, at the top of `main()`, before any other test.
  void install() {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      _tempDir = Directory.systemTemp.createTempSync(_prefix);
    });

    tearDownAll(() async {
      GuardedBox.testBypassOwnership = false;
      DietStrategyFlags.debugEnabledOverride = null;
      SupabaseService.clientOverrideForTest = null;
      SyncService.pausedForSimulation = false;
      // Bounded: a shared-box write the screen started in the fake-async zone
      // never reports completion here, and an unbounded close waits forever.
      await Future.any<void>([
        HiveUserSession.closeAll(),
        Future<void>.delayed(const Duration(seconds: 5)),
      ]);
      await Future.any<void>([
        Hive.close(),
        Future<void>.delayed(const Duration(seconds: 5)),
      ]);
      try {
        if (_tempDir.existsSync()) _tempDir.deleteSync(recursive: true);
      } catch (_) {/* a box file still held open on Windows */}
    });

    testWidgets('primes google_fonts fallbacks before path_provider is mocked',
        (WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: SingleChildScrollView(
            child: Column(children: [
          for (final w in const [
            FontWeight.w400,
            FontWeight.w500,
            FontWeight.w600,
            FontWeight.w700,
            FontWeight.w800,
            FontWeight.w900,
          ]) ...[
            Text('warm', style: GoogleFonts.getFont('DM Sans', fontWeight: w)),
            Text('warm',
                style: GoogleFonts.getFont('JetBrains Mono', fontWeight: w)),
            Text('warm', style: GoogleFonts.getFont('Fraunces', fontWeight: w)),
          ],
        ])),
      ));
      await tester.pumpAndSettle();
    });
  }

  /// Lets the real event loop deliver the Hive file writes started in the
  /// fake-async zone, and moves the fake clock (Riverpod flushes an
  /// invalidate on a zero-duration timer).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Boots [home] for a signed-in user whose stored profile is [profile],
  /// weigh-ins [healthRows] and custom foods [customRows].
  Future<void> boot(
    WidgetTester tester, {
    required Widget home,
    required Map<String, dynamic> profile,
    Map<String, Map<String, dynamic>> healthRows = const {},
    Map<String, Map<String, dynamic>> customRows = const {},
    Size size = const Size(900, 9000),
  }) async {
    PathProviderPlatform.instance = _FakePathProvider(_tempDir.path);
    await tester.runAsync(() async {
      if (!_hiveReady) {
        Hive.init(_tempDir.path);
        _hiveReady = true;
      }
      for (final b in [
        HiveService.exerciseBoxName,
        HiveService.foodBoxName,
        HiveService.syncBoxName,
        HiveService.configBoxName,
        HiveService.migrationBoxName,
      ]) {
        if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
      }
      HiveService.debugMarkInitializedForTests();
      GuardedBox.testBypassOwnership = true;
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser(kRealScreenUser);
      final hive = HiveService.instance;
      await hive.userBox.clear();
      await hive.userBox.put('profile', profile);
      await hive.healthBox.clear();
      await hive.healthBox.putAll(healthRows);
      await hive.customBox.clear();
      await hive.customBox.putAll(customRows);
      await hive.configBox.delete('units_metric');
      // The library seed is irrelevant here, and its thousands of writes,
      // started in the fake-async zone, would keep `Hive.close()` waiting.
      await hive.configBox.putAll(<String, Object>{
        'seeded': true,
        'seeded_exercises': true,
        'seeded_foods': true,
        'exercise_library_version': 1 << 20,
        'food_library_version': 1 << 20,
      });
      await MigratedKey.write('prediction_text', 'seeded');
    });
    SyncService.pausedForSimulation = true;
    DietStrategyFlags.debugEnabledOverride = false;
    SupabaseService.clientOverrideForTest = SupabaseClient(
        'http://127.0.0.1:1', 'anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false));

    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => const Stream.empty()),
        authUserIdTokenProvider.overrideWithValue(kRealScreenUser),
        // The real notifier subscribes to the connectivity plugin and a
        // periodic drain timer; neither exists in a widget test.
        syncStateProvider.overrideWith(_IdleSync.new),
      ],
      child: MaterialApp(home: home),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      // Closing waits for the writes the test left queued, and those were
      // started in the fake-async zone: each moves on only when this loop
      // pumps. After a fixed 20 steps a longer queue was awaited forever (40
      // queued writes need 41). Bounded: the file's tear-down closes the rest.
      var closed = false;
      unawaited(HiveUserSession.closeAll().whenComplete(() => closed = true));
      for (var i = 0; !closed && i < 600; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
    });
  }

  /// Replaces the stored profile and weigh-ins inside a running boot, so the
  /// health box holds EXACTLY [healthRows] (nothing of an earlier state is
  /// left): clear, settle, put, settle. The caller then invalidates the providers it wants refreshed.
  Future<void> seedState(
    WidgetTester tester, {
    required Map<String, dynamic> profile,
    required Map<String, Map<String, dynamic>> healthRows,
  }) async {
    final hive = HiveService.instance;
    unawaited(hive.healthBox.clear());
    await settle(tester);
    unawaited(hive.healthBox.putAll(healthRows));
    unawaited(hive.userBox.put('profile', profile));
    await settle(tester);
  }

  /// The screen's provider container.
  ProviderContainer containerOf(WidgetTester tester, Finder screen) =>
      ProviderScope.containerOf(tester.element(screen));
}
