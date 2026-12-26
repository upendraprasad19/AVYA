// OI-191, door 2: Edit Profile. The goal and the target weight must agree at
// Save, and changing the goal in the form must not leave a target that breaks it.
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
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:icanbefitter/features/profile/screens/edit_profile_screen.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;
import '../helpers/large_text.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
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

void main() {
  late Directory tempDir;
  var hiveReady = false;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('edit_profile_goal_target_');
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
      await MigratedKey.delete('prediction_stale');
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
  String textOf(WidgetTester t, String label) =>
      t.widget<TextField>(field(label)).controller!.text;

  Future<void> chooseGoal(WidgetTester tester, String label) async {
    final dd = find.widgetWithText(DropdownButtonFormField<String>, 'Goal');
    await tester.ensureVisible(dd);
    await tester.tap(dd);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  /// Taps SAVE and lets the real Hive I/O behind the save chain finish: the
  /// fake-async zone of a testWidgets never completes a disk write by itself.
  Future<void> tapSave(WidgetTester tester) async {
    await tester.ensureVisible(find.text('SAVE'));
    await tester.tap(find.text('SAVE'));
    // The Save leaves fire-and-forget work behind (profile sync, snapshot push,
    // prediction refresh). Drain it in real time AND pump the fake clock, so no
    // operation on the user box is still pending when the next test re-opens it.
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<Map<dynamic, dynamic>> storedProfile(WidgetTester tester) async =>
      (await tester.runAsync(
              () async => HiveService.instance.userBox.get('profile')))!
          as Map;

  testWidgets('the form opens on the stored target when it fits the goal',
      (tester) async {
    await boot(tester, _profile());
    expect(textOf(tester, 'Target Weight (kg)'), '71.0');
  });

  testWidgets('goal Cut -> Build prefills the seed (current + 3 kg)',
      (tester) async {
    await boot(tester, _profile());
    await chooseGoal(tester, 'Build');
    expect(textOf(tester, 'Target Weight (kg)'), '78.0');
  });

  testWidgets('Cut 71 -> Build -> Cut restores 71 (a valid target is never lost)',
      (tester) async {
    await boot(tester, _profile());
    await chooseGoal(tester, 'Build');
    expect(textOf(tester, 'Target Weight (kg)'), '78.0');
    await chooseGoal(tester, 'Cut');
    expect(textOf(tester, 'Target Weight (kg)'), '71.0');
  });

  testWidgets('a typed valid target survives a goal change', (tester) async {
    await boot(tester, _profile());
    await tester.enterText(field('Target Weight (kg)'), '80.0');
    await chooseGoal(tester, 'Build');
    expect(textOf(tester, 'Target Weight (kg)'), '80.0');
  });

  testWidgets('a legacy 0.0 target opens as the goal\'s seed', (tester) async {
    await boot(tester, _profile(target: 0.0));
    expect(textOf(tester, 'Target Weight (kg)'), '70.0');
  });

  testWidgets('Save with a contradicting typed target shows the popup and writes nothing',
      (tester) async {
    await boot(tester, _profile());
    await chooseGoal(tester, 'Build');
    await tester.enterText(field('Target Weight (kg)'), '70.0');
    await tapSave(tester);
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsOneWidget);
    expect(find.textContaining('higher than your current weight'), findsOneWidget);
    expect(find.textContaining('Adjust it and save.'), findsOneWidget);
    final p = await storedProfile(tester);
    expect(p['primary_goal'], 'lose_fat');
    expect(p['target_weight_kg'], 71.0);
  });

  testWidgets('Save with an empty target shows the missing message', (tester) async {
    await boot(tester, _profile());
    await tester.enterText(field('Target Weight (kg)'), '');
    await tapSave(tester);
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsOneWidget);
    expect(find.text('Enter your target weight to save.'), findsOneWidget);
    expect((await storedProfile(tester))['target_weight_kg'], 71.0);
  });

  testWidgets('Save after a goal change writes goal, the seeded target and new targets',
      (tester) async {
    await boot(tester, _profile());
    await chooseGoal(tester, 'Build');
    await tapSave(tester);
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsNothing);
    final p = await storedProfile(tester);
    expect(p['primary_goal'], 'build_muscle');
    expect(p['target_weight_kg'], 78.0, reason: 'an untouched prefilled target saves exactly the seed');
    final expected = recomputeDerivedTargets(
      <String, dynamic>{
        ..._profile(),
        'primary_goal': 'build_muscle',
        'target_weight_kg': 78.0,
      },
      now: DateTime.now(),
      bodyFatCalcDisabled: false,
    )!;
    expect(p['daily_calories'], expected['daily_calories'],
        reason: 'the targets follow the goal (the same recompute Edit Profile has always run)');
    expect(p['daily_calories'], isNot(2000));
    expect(MigratedKey.read<bool>('prediction_stale'), isTrue,
        reason: 'a goal-only change marks the free prediction stale');
  });

  testWidgets('imperial: an untouched Save of a valid Maintain 75 / 78 kg pair neither refuses nor drifts',
      (tester) async {
    await boot(tester, _profile(goal: 'general_fitness', target: 78.0), metric: false);
    expect(textOf(tester, 'Weight (lbs)'), '165');
    expect(textOf(tester, 'Target Weight (lbs)'), '172');
    await tapSave(tester);
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsNothing,
        reason: '165 / 172 lbs re-read as 74.84 / 78.02 kg (3.18 apart) without the stored-kg rule');
    final p = await storedProfile(tester);
    expect(p['current_weight_kg'], 75.0);
    expect(p['target_weight_kg'], 78.0);
  });

  testWidgets('a legacy strength profile with a valid target: an untouched Save is not a goal change',
      (tester) async {
    await boot(tester, _profile(goal: 'strength', target: 80.0));
    await tapSave(tester);
    expect(MigratedKey.read<bool>('prediction_stale'), isNot(true));
  });
  testWidgets('imperial: the prefill shows pounds, saves the exact seed kg, and Build -> Cut restores the stored target',
      (tester) async {
    await boot(tester, _profile(), metric: false);
    expect(textOf(tester, 'Target Weight (lbs)'), '157');
    await chooseGoal(tester, 'Build');
    expect(textOf(tester, 'Target Weight (lbs)'), '172');
    await chooseGoal(tester, 'Cut');
    expect(textOf(tester, 'Target Weight (lbs)'), '157',
        reason: 'the original 71.0 kg fits Cut again and comes back');
    await chooseGoal(tester, 'Build');
    await tapSave(tester);
    final p = await storedProfile(tester);
    expect(p['target_weight_kg'], 78.0, reason: 'the seed, not 172 / 2.20462');
    expect(p['current_weight_kg'], 75.0);
  });

  testWidgets('a goal change while the weight field is empty prefills nothing, and Save stops at the weight',
      (tester) async {
    await boot(tester, _profile());
    await tester.enterText(field('Weight (kg)'), '');
    await chooseGoal(tester, 'Build');
    expect(textOf(tester, 'Target Weight (kg)'), '71.0');
    await tapSave(tester);
    expect(find.text('Weight must be between 30 and 300 kg.'), findsOneWidget);
    expect((await storedProfile(tester))['primary_goal'], 'lose_fat');
  });

  testWidgets('the weight edited after the goal change: the seed no longer fits and Save refuses',
      (tester) async {
    await boot(tester, _profile());
    await chooseGoal(tester, 'Build');
    expect(textOf(tester, 'Target Weight (kg)'), '78.0');
    await tester.enterText(field('Weight (kg)'), '80');
    await tester.tap(find.text('SAVE'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsOneWidget);
    expect(find.textContaining('(80.0 kg)'), findsOneWidget);
    expect((await storedProfile(tester))['primary_goal'], 'lose_fat');
  });

  testWidgets('a legacy strength profile whose target breaks the healed Build goal opens on the seed',
      (tester) async {
    await boot(tester, _profile(goal: 'strength', target: 70.0));
    expect(textOf(tester, 'Target Weight (kg)'), '78.0');
  });

  testWidgets('a stored Build profile with a target below the current weight opens on the seed',
      (tester) async {
    await boot(tester, _profile(goal: 'build_muscle', target: 71.0));
    expect(textOf(tester, 'Target Weight (kg)'), '78.0');
  });

  testWidgets('a Cut user who reached the goal (72 kg target, 71.5 kg weigh-in) is asked for a new target on open',
      (tester) async {
    // The daily weigh-in writes current_weight_kg without a check, so a reached
    // goal breaks the strict Cut rule. The field shows the new seed (visible, never
    // silent) and a Save with it succeeds.
    await boot(tester, _profile(weight: 71.5, target: 72.0));
    expect(textOf(tester, 'Target Weight (kg)'), '66.5');
    await tapSave(tester);
    final p = await storedProfile(tester);
    expect(p['target_weight_kg'], 66.5);
    expect(p['current_weight_kg'], 71.5);
  });

  testWidgets('Maintain: exactly 3.0 kg away saves, 3.1 kg is refused (through the form)',
      (tester) async {
    await boot(tester, _profile(goal: 'general_fitness', target: 75.0));
    await tester.enterText(field('Target Weight (kg)'), '78.0');
    await tapSave(tester);
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsNothing);
    expect((await storedProfile(tester))['target_weight_kg'], 78.0);
  });

  testWidgets('Maintain: 3.1 kg away is refused with the window in the message',
      (tester) async {
    await boot(tester, _profile(goal: 'general_fitness', target: 75.0));
    await tester.enterText(field('Target Weight (kg)'), '78.1');
    await tester.tap(find.text('SAVE'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsOneWidget);
    expect(find.textContaining('(72.0–78.0 kg)'), findsOneWidget);
    expect((await storedProfile(tester))['target_weight_kg'], 75.0);
  });

  testWidgets('imperial: the refusal speaks pounds', (tester) async {
    await boot(tester, _profile(goal: 'general_fitness', target: 75.0), metric: false);
    await tester.enterText(field('Target Weight (lbs)'), '200');
    await tester.tap(find.text('SAVE'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('target_weight_dialog')), findsOneWidget);
    expect(find.textContaining('(159–172 lbs)'), findsOneWidget);
    expect(find.textContaining('kg'), findsNothing);
  });

  testWidgets('re-selecting the goal already chosen leaves a typed target alone', (tester) async {
    await boot(tester, _profile());
    await tester.enterText(field('Target Weight (kg)'), '90');
    await chooseGoal(tester, 'Cut');
    expect(textOf(tester, 'Target Weight (kg)'), '90');
  });

  testWidgets('an untouched stored target below the typing range does not block the Save',
      (tester) async {
    await boot(tester, _profile(weight: 50.0, target: 28.0));
    await tapSave(tester);
    expect(find.textContaining('Target weight must be between'), findsNothing);
    expect((await storedProfile(tester))['target_weight_kg'], 28.0);
  });

  // ── number-field 3a-2: the shared number field ─────────────────────────

  testWidgets('3a-2: the tap that focuses the weight field selects its text',
      (tester) async {
    await boot(tester, _profile());
    await tester.ensureVisible(field('Weight (kg)'));
    await tester.tap(field('Weight (kg)'));
    await tester.pump();
    final c = tester.widget<TextField>(field('Weight (kg)')).controller!;
    expect(c.text, '75.0');
    expect(c.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4));
  });

  testWidgets('3a-2: an untouched prefilled 72.55 kg saves the stored kg '
      'unchanged (never the one-decimal text)', (tester) async {
    await boot(tester, _profile(weight: 72.55, target: 68.0));
    await tapSave(tester);
    expect((await storedProfile(tester))['current_weight_kg'], 72.55);
  });

  testWidgets('3a-2: imperial height is total inches with one decimal: the '
      'prefilled 68.9 edits to 69.9', (tester) async {
    await boot(tester, _profile(), metric: false);
    expect(textOf(tester, 'Height (in)'), '68.9');
    await tester.enterText(field('Height (in)'), '69.9');
    await tester.pump();
    expect(textOf(tester, 'Height (in)'), '69.9');
    await tester.enterText(field('Height (in)'), '69.95');
    await tester.pump();
    expect(textOf(tester, 'Height (in)'), '69.9',
        reason: 'a second decimal is refused, the text kept');
 
    // Cleared and retyped: one decimal is allowed from an empty field too.
    await tester.enterText(field('Height (in)'), '');
    await tester.pump();
    await tester.enterText(field('Height (in)'), '70.5');
    await tester.pump();
    expect(textOf(tester, 'Height (in)'), '70.5');
  });

  // B-pass 522 P2-1: every Edit Profile field's own digit limits, each typed
  // into an EMPTY field (an edit of a prefilled value is judged by the old
  // value's digits, which would hide a limit).
  testWidgets('3a-2: each field takes its longest real value and refuses '
      'one digit more', (tester) async {
    await boot(tester, _profile());
    Future<String> typed(String label, String text) async {
      await tester.ensureVisible(field(label));
      await tester.enterText(field(label), '');
      await tester.pump();
      await tester.enterText(field(label), text);
      await tester.pump();
      return textOf(tester, label);
    }

    for (final (label, ok, refused) in const [
      ('Height (cm)', '185', ['1850', '185.5']),
      ('Weight (kg)', '100.5', ['1000', '100.55']),
      ('Target Weight (kg)', '100.5', ['1000', '100.55']),
      ('Body Fat % (optional)', '18.5', ['181', '18.55']),
    ]) {
      expect(await typed(label, ok), ok, reason: '$label takes $ok');
      for (final r in refused) {
        await tester.enterText(field(label), '');
        await tester.pump();
        await tester.enterText(field(label), r);
        await tester.pump();
        expect(textOf(tester, label), '', reason: '$label refuses $r');
      }
    }
  });

  testWidgets('3a-2: a stored body fat longer than 2.1 (22.333333) stays '
      'editable', (tester) async {
    await boot(tester, {..._profile(), 'body_fat_percent': 22.333333});
    const label = 'Body Fat % (optional)';
    expect(textOf(tester, label), '22.333333');
    await tester.ensureVisible(field(label));
    await tester.enterText(field(label), '22.33333');
    await tester.pump();
    expect(textOf(tester, label), '22.33333',
        reason: 'judged by the old value\'s own digits');
  });

  testWidgets(
      'large text on a 320-wide phone: the Edit Profile dropdowns and option rows stay inside the screen (scale 1.3)',
      (tester) async {
    useLargeTextPhone(tester, textScale: 1.3);
    final reports = await collectOverflows(() async {
      await boot(tester, _profile());
      useLargeTextPhone(tester, textScale: 1.3);
      await tester.pumpAndSettle();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(find.widgetWithText(DropdownButtonFormField<String>, 'Goal'),
        findsOneWidget);
    expect(textsPastTheEdge(tester), isEmpty);
  });
}
