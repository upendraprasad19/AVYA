// goal-change-targets B3: Edit Profile tells the user, with exact numbers, when a Save moved the
// calorie / protein targets (and says nothing when no derivation input really changed).
//
// Harness copied from edit_profile_goal_target_test.dart (OI-191, door 2).
//
// The FIRST pump of EditProfileScreen in this repo. Harness recipe (and the
// font-priming order) from test/widgets/diet_plan_screen_no_modal_test.dart:
// the first testWidgets renders every font family with NO path_provider mock;
// Hive opens lazily inside tester.runAsync in the tests after it.
//
// Stubs: real Hive on a temp dir + a user session; DietStrategyFlags off (else
// initState reads macroTargetsProvider and build watches the subscription
// chain); a SupabaseClient that never connects (`_save` reads client.auth);
// a GoRouter ancestor (a successful Save ends in context.go('/profile')).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/router/tab_reset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/equipment_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart' show todayWeightLoggedProvider, weightHistoryProvider;
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_strategy_flags.dart';
import 'package:icanbefitter/features/profile/screens/edit_profile_screen.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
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

class _FakeImagePicker extends ImagePickerPlatform
    with MockPlatformInterfaceMixin {
  int picks = 0;
  @override
  Future<XFile?> getImageFromSource(
      {required ImageSource source,
      ImagePickerOptions options = const ImagePickerOptions()}) async {
    picks++;
    return XFile.fromData(Uint8List.fromList(const [1, 2, 3]));
  }
}

const _user = 'ffff6666-ffff-ffff-ffff-ffffffffffff';

Map<String, dynamic> _profile({
  String goal = 'lose_fat',
  Object? weight = 75.0,
  Object? target = 71.0,
}) =>
    {
      'full_name': 'Test Recruit',
      'primary_goal': goal,
      'current_weight_kg': weight,
      'target_weight_kg': target,
      'height_cm': 175.0,
      'gender': 'male',
      'date_of_birth': '1995-06-15',
      'activity_level': 'moderate',
      'lifestyle_activity': 'moderate',
      'days_per_week': 4,
      'fitness_experience': 'intermediate',
      'equipment_access': 'full_gym',
      'pace_preference': 'balanced',
      'physique_focus': 'balanced',
      'injuries': ['none'],
      'daily_calories': 2000,
      'protein_grams': 150,
    };

bool unsaved(WidgetTester tester) =>
    tester.widget<UnsavedChanges>(find.byType(UnsavedChanges)).isUnsaved();

void main() {
  late Directory tempDir;
  var hiveReady = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('edit_profile_target_impact_');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    DietStrategyFlags.debugEnabledOverride = null;
    SupabaseService.clientOverrideForTest = null;
    SyncService.pausedForSimulation = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  // FIRST, Hive-free and path_provider-free by design (see the file header).
  testWidgets('primes google_fonts fallbacks before path_provider is mocked',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SingleChildScrollView(child: Column(children: [
        for (final w in const [
          FontWeight.w400,
          FontWeight.w500,
          FontWeight.w600,
          FontWeight.w700,
          FontWeight.w800,
          FontWeight.w900,
        ]) ...[
          Text('warm', style: GoogleFonts.getFont('DM Sans', fontWeight: w)),
          Text('warm', style: GoogleFonts.getFont('JetBrains Mono', fontWeight: w)),
          Text('warm', style: GoogleFonts.getFont('Fraunces', fontWeight: w)),
        ],
      ])),
    ));
    await tester.pumpAndSettle();
  });

  /// Boots Hive and the session lazily, seeds [profile], pumps the screen.
  Future<void> boot(
    WidgetTester tester,
    Map<String, dynamic> profile, {
    bool metric = true,
  }) async {
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await tester.runAsync(() async {
      if (!hiveReady) {
        Hive.init(tempDir.path);
        hiveReady = true;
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
      await HiveUserSession.openForUser(_user);
      await HiveService.instance.userBox.clear();
      // OI-348 B9 (e9a6c1): the units setting is the profile's units_system.
      await HiveService.instance.userBox.put('profile', <String, dynamic>{
        ...profile,
        'units_system': metric ? 'metric' : 'imperial',
      });
    });
    SyncService.pausedForSimulation = true;
    DietStrategyFlags.debugEnabledOverride = false;
    SupabaseService.clientOverrideForTest =
        SupabaseClient('http://127.0.0.1:1', 'anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false));

    tester.view.physicalSize = const Size(900, 7000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const EditProfileScreen()),
      GoRoute(path: '/profile', builder: (_, __) => const Scaffold(body: Text('PROFILE'))),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => const Stream.empty()),
        authUserIdTokenProvider.overrideWithValue(_user),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    // Close the session while the test zone is still alive: box.close() waits
    // for every `watch()` subscription to receive its done event, and that
    // delivery runs in the zone of the subscriber (a provider in this tree).
    // Left to the next boot, `closeAll` waits on a dead zone forever.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      final closing = HiveUserSession.closeAll();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await closing;
    });
  }

  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<void> tapSave(WidgetTester tester) async {
    await tester.ensureVisible(find.text('SAVE'));
    await tester.tap(find.text('SAVE'));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> settleSave(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  final dialog = find.byKey(const ValueKey('target_impact_dialog'));

  Future<void> tapOk(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('target_impact_ok')));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the tab bar asks only after a change (plan tab-bar-home)',
      (tester) async {
    await boot(tester, _profile());
    expect(unsaved(tester), isFalse, reason: 'opened and touched nothing');
    final tile = find.text('Aggressive');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    expect(unsaved(tester), isTrue);
  });

  testWidgets('a pace-only edit shows "Targets updated" with exact from -> to numbers',
      (tester) async {
    await boot(tester, _profile());
    final tile = find.text('Aggressive');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tapSave(tester);
    expect(dialog, findsOneWidget);
    expect(find.text('Targets updated'), findsOneWidget);
    final after = Map<dynamic, dynamic>.from(
        (await tester.runAsync(() async => HiveService.instance.userBox.get('profile')))! as Map);
    String n(num v) => v.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    expect(find.text('Daily calories 2,000 \u2192 ${n(after['daily_calories'] as num)} kcal'), findsOneWidget);
    expect(find.text('Protein 150 \u2192 ${n(after['protein_grams'] as num)} g'), findsOneWidget);
    expect(after['daily_calories'], isNot(2000));
    await tapOk(tester);
  });

  testWidgets('an unchanged Save of an ISO-DOB, fractional-height profile with stale targets shows NO dialog',
      (tester) async {
    await boot(tester, {
      ..._profile(),
      'date_of_birth': '1995-06-15T00:00:00.000',
      'height_cm': 177.8,
    });
    await tapSave(tester);
    expect(find.text('PROFILE'), findsOneWidget, reason: 'the Save completed (context.go)');
    expect(dialog, findsNothing);
  });

  testWidgets('the job tapped here is the one the water rule reads (c1f7a3)',
      (tester) async {
    await boot(tester, {..._profile(), 'lifestyle_activity': 'desk_job'});
    Future<Map<dynamic, dynamic>> stored() async => Map.from((await tester
        .runAsync(() async => HiveService.instance.userBox.get('profile')))!
        as Map);
    final before = WaterTargetService.computeFromProfile(await stored());
    final tile = find.text('Very Active Job');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tapSave(tester);
    final after = await stored();
    expect(WaterTargetService.computeFromProfile(after), before + 800);
    expect(after['water_target_ml'], before + 800);
    await tapOk(tester);
  });

  testWidgets('a name-only edit shows no dialog', (tester) async {
    await boot(tester, _profile());
    await tester.enterText(field('Full Name'), 'Other Name');
    await tapSave(tester);
    expect(find.text('PROFILE'), findsOneWidget, reason: 'the Save completed (context.go)');
    expect(dialog, findsNothing);
  });

  // OI-713. One boot per test: a second one waits for the first one's box subscriptions.
  Future<List<Object?>> weighIns(WidgetTester tester) async => (await tester.runAsync(() async {
        final box = HiveService.instance.healthBox;
        return [
          for (final k in box.keys)
            if (k is String && k.startsWith('weight_')) (k, (box.get(k) as Map)['weight_kg'], (box.get(k) as Map)['source']),
        ];
      }))!;

  testWidgets('OI-713: a changed weight is a weigh-in of today', (tester) async {
    await boot(tester, _profile());
    await tester.runAsync(() => HiveService.instance.healthBox.clear());
    final container = ProviderScope.containerOf(tester.element(find.byType(EditProfileScreen)));
    expect(container.read(todayWeightLoggedProvider), isFalse);
    expect(container.read(weightHistoryProvider), isEmpty);
    await tester.enterText(field('Weight (kg)'), '78.4');
    await tapSave(tester);
    expect(await weighIns(tester), [('weight_${istDateStr(DateTime.now())}', 78.4, WriteSource.editSheet.code)]);
    expect(container.read(todayWeightLoggedProvider), isTrue, reason: 'Home reads the day again');
    expect(container.read(weightHistoryProvider), hasLength(1), reason: 'and its chart');
    await tapOk(tester);
  });

  testWidgets('OI-713: the weigh-in is stored before the profile', (tester) async {
    await boot(tester, _profile());
    await tester.runAsync(() => HiveService.instance.healthBox.clear());
    final gate = Completer<void>();
    // A red run must not leave the lock held: the session would never close.
    addTearDown(() => gate.isCompleted ? null : gate.complete());
    final held = ProfileWriteService.instance.debugHoldLockUntil(gate.future);
    await tester.enterText(field('Weight (kg)'), '78.4');
    await tapSave(tester);
    expect((HiveService.instance.userBox.get('profile') as Map)['current_weight_kg'], 75.0, reason: 'still waiting');
    expect(await weighIns(tester), hasLength(1));
    gate.complete();
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
    await held;
    expect((HiveService.instance.userBox.get('profile') as Map)['current_weight_kg'], 78.4);
    await tapOk(tester);
  });

  testWidgets('OI-713: a Save that leaves the weight alone logs none', (tester) async {
    await boot(tester, _profile());
    await tester.runAsync(() => HiveService.instance.healthBox.clear());
    await tester.enterText(field('Full Name'), 'Other Name');
    await tapSave(tester);
    expect(find.text('PROFILE'), findsOneWidget, reason: 'the Save completed');
    expect(await weighIns(tester), isEmpty);
  });

  testWidgets('OI-713: a Save that leaves the weight alone keeps the one an import wrote while the form was open',
      (tester) async {
    await boot(tester, _profile());
    await tester.runAsync(() => ProfileWriteService.instance.updateField('current_weight_kg', 74.3));
    await tester.enterText(field('Full Name'), 'Other Name');
    await tapSave(tester);
    expect(dialog, findsOneWidget, reason: 'the Save completed, on the new weight');
    expect((HiveService.instance.userBox.get('profile') as Map)['current_weight_kg'], 74.3);
    await tapOk(tester);
  });

  testWidgets('after an in-band weigh-in, an unrelated Save that rebases the targets on the raw weight says so',
      (tester) async {
    // 81.5 kg is the raw last weigh-in; the targets still stand on 80 kg (the basis).
    await boot(tester, {
      ..._profile(weight: 81.5),
      'targets_basis_weight_kg': 80.0,
    });
    await tester.enterText(field('Full Name'), 'Other Name');
    await tapSave(tester);
    expect(dialog, findsOneWidget,
        reason: 'the Save re-derived the targets from 81.5 kg, not 80 kg');
    await tapOk(tester);
  });

  testWidgets('a body-fat assessment persisted while the form is open is reported by the next Save',
      (tester) async {
    await boot(tester, _profile());
    final container = ProviderScope.containerOf(
        tester.element(find.byType(EditProfileScreen)));
    await tester.runAsync(() => container
        .read(userProfileProvider.notifier)
        .updateProfile(<String, dynamic>{'body_fat_percent': 24.0}));
    await tapSave(tester);
    expect(dialog, findsOneWidget,
        reason: 'the assessment already holds body_fat_percent when Save reads the profile');
    await tapOk(tester);
  });

  testWidgets('a Save that also reschedules shows "Already updated" inside the reschedule dialog and no second dialog',
      (tester) async {
    await boot(tester, _profile());
    await tester.runAsync(() async {
      await HiveService.instance.workoutBox
          .put('current_plan', <String, dynamic>{'plan': 'x'});
    });
    final five = find.text('5');
    await tester.ensureVisible(five.first);
    await tester.tap(five.first);
    await tester.pump();
    await tester.ensureVisible(find.text('SAVE'));
    await tester.tap(find.text('SAVE'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Reschedule Workouts?'), findsOneWidget);
    expect(find.text('ALREADY UPDATED'), findsOneWidget);
    expect(find.byKey(const ValueKey('target_impact_calories')), findsOneWidget);
    expect(dialog, findsNothing);
    await tester.tap(find.text('Keep Current Plan'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(dialog, findsNothing, reason: 'no second dialog follows');
  });

  testWidgets('O17: the question names what changed, and fits a small phone',
      (tester) async {
    final gym = EquipmentVocab.tierExcludableItems('full_gym');
    await boot(tester, {..._profile(), 'equipment_exclusions': gym});
    await tester.runAsync(() async {
      await HiveService.instance.workoutBox
          .put('current_plan', <String, dynamic>{'plan': 'x'});
    });
    await tester.ensureVisible(find.text('Knee'));
    await tester.tap(find.text('Knee'));
    await tester.ensureVisible(find.text('Full Gym'));
    await tester.tap(find.text('Full Gym'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Bodyweight Only').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tapSave(tester);
    expect(find.text('Reschedule Workouts?'), findsOneWidget);
    expect(find.text('Injuries: none → Knee'), findsOneWidget);
    final line = tester
        .widget<Text>(find.textContaining("Equipment you don't have: "))
        .data!;
    expect(line, contains('Barbell, '));
    expect(line, contains(' → '));

    while (tester.takeException() != null) {}
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump(const Duration(milliseconds: 400));
    while (tester.takeException() != null) {} // the form behind it
    final keep = find.text('Keep Current Plan');
    for (final f in [keep, find.text('Reschedule')]) {
      final r = tester.getRect(f);
      expect(r.top >= 0 && r.bottom <= 568, isTrue, reason: '$r');
    }
    // The last lines can be reached above the buttons.
    final last = find.textContaining('Regenerate future workouts');
    unawaited(Scrollable.ensureVisible(tester.element(last), alignment: 1));
    await tester.pump();
    expect(tester.getRect(last).bottom,
        lessThanOrEqualTo(tester.getRect(keep).top));
    await tester.tap(keep);
    await settleSave(tester);
    expect(find.text('Reschedule Workouts?'), findsNothing);
  });

  // Body fat piece 1: a free account's one photo estimate.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<_FakeImagePicker> tapAssess(WidgetTester tester) async {
    final picker = _FakeImagePicker();
    ImagePickerPlatform.instance = picker;
    await boot(tester, _profile());
    await tester.ensureVisible(find.text('AI Assess'));
    await tester.tap(find.text('AI Assess'));
    await settle(tester);
    return picker;
  }

  /// A loopback server for the scan function, and a signed-in client for it.
  Future<void> serve(WidgetTester tester, List<Map<String, dynamic>> sent,
      int status, Map<String, Object?> Function() answer) async {
    late HttpServer server;
    await tester.runAsync(() async {
      HttpOverrides.global = null;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final text = await utf8.decodeStream(req);
        final isScan = req.uri.path.endsWith('assess-body-composition');
        if (isScan) sent.add(jsonDecode(text) as Map<String, dynamic>);
        req.response.statusCode = isScan ? status : 404;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(isScan ? answer() : {}));
        await req.response.close();
      });
      final client = SupabaseClient('http://127.0.0.1:${server.port}', 'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false));
      await client.auth.setInitialSession(jsonEncode({
        'access_token': 'stub', 'token_type': 'bearer', 'expires_in': 3600,
        'expires_at': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
        'refresh_token': 'stub',
        'user': {'id': _user, 'aud': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-01-01T00:00:00Z'},
      }));
      SupabaseService.clientOverrideForTest = client;
    });
    addTearDown(() => tester.runAsync(() => server.close(force: true)));
  }

  testWidgets('a free user is told it is their one estimate, and declining picks nothing',
      (tester) async {
    final picker = await tapAssess(tester);
    expect(find.text('Your one free estimate'), findsOneWidget);
    expect(picker.picks, 0, reason: 'no photo before the yes');
    await tester.tap(find.text('Not now'));
    await settle(tester);
    expect(picker.picks, 0);
  });

  testWidgets('a free user who says yes sends use_free and gets the figure', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final picker = await tapAssess(tester);
    await serve(tester, sent, 200, () => {
          'bf_low': 18, 'bf_high': 22, 'assessed_at': DateTime.now().toUtc().toIso8601String(),
        });
    await tester.tap(find.text('Choose a photo'));
    await settle(tester);
    await settle(tester);
    expect(picker.picks, 1);
    expect(sent.single['use_free'], isTrue);
    expect((HiveService.instance.userBox.get('profile') as Map)['body_fat_percent'], 20.0);
    expect(find.widgetWithText(TextField, '20.0'), findsOneWidget);
    // The HTTP client's idle-connection timer.
    await tester.pump(const Duration(seconds: 16));
  });

  // A build that sells nothing must not say "go PRO" (ADR-0022).
  testWidgets('a used-up estimate offers no purchase in a build that sells nothing',
      (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.none;
    addTearDown(() => PurchaseMode.debugOverrideForTests = null);
    await tapAssess(tester);
    await serve(tester, [], 403, () => {'error': 'used', 'code': 'free_used'});
    await tester.tap(find.text('Choose a photo'));
    await settle(tester);
    await settle(tester);
    expect(find.textContaining('used your free photo estimate'), findsOneWidget);
    expect(find.textContaining('go PRO'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
  });

  testWidgets('a used-up answer is remembered: the next tap asks for no photo', (tester) async {
    final picker = await tapAssess(tester);
    await serve(tester, [], 403, () => {'error': 'used', 'code': 'free_used'});
    await tester.tap(find.text('Choose a photo'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Free estimate used'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await settle(tester);
    await tester.tap(find.text('AI Assess'));
    await settle(tester);
    expect(find.text('Free estimate used'), findsOneWidget);
    expect(find.text('Your one free estimate'), findsNothing);
    expect(picker.picks, 1);
    await tester.pump(const Duration(seconds: 16));
  });

  testWidgets('a phone that still says PRO is offered the free estimate when the server says free', (tester) async {
    ImagePickerPlatform.instance = _FakeImagePicker();
    await boot(tester, _profile());
    await tester.runAsync(() => HiveService.instance.configBox.put('isPro', true));
    addTearDown(() => tester.runAsync(() => HiveService.instance.configBox.delete('isPro')));
    await serve(tester, [], 403, () => {'error': 'PRO required', 'code': 'pro_required'});
    await tester.ensureVisible(find.text('AI Assess'));
    await tester.tap(find.text('AI Assess'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Your one free estimate'), findsOneWidget);
    await tester.pump(const Duration(seconds: 16));
  });
}
