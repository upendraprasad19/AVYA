// test/contracts/exercise_plate_sheet_test.dart
//
// The shape rule asserted through the RENDERED widget — a resolver unit test
// passes even if the sheet ignores isPair.
//
// ⚠ Two harness traps, both documented at length in
// test/contracts/exercise_plate_widgets_test.dart and reproduced in shape here:
//  1. Hive is opened LAZILY inside runAsync, never in setUpAll. A testWidgets
//     body is a fake-async zone where real disk I/O never completes.
//  2. The FIRST test renders an AppTypography style with NO path_provider mock
//     installed, so GoogleFonts fails and caches the failure the ordinary way.
//     Once the mock is up, GoogleFonts follows it into its fetch-and-save path
//     and the network failure surfaces as a test error instead.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_monogram.dart';
import 'package:icanbefitter/shared/widgets/exercise_plate/exercise_plate_sheet.dart';

Directory? _tempDir;

Future<void> _ensureHive() async {
  if (_tempDir != null) return;
  final dir = await Directory.systemTemp.createTemp('plate_sheet');
  _tempDir = dir;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => dir.path,
  );
  Hive.init(dir.path);
  await HiveService.instance.init();
  final lib =
      (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();
  await HiveService.instance.exerciseBox
      .putAll({for (final e in lib) e['id'] as String: e});
  // Since the OI-149 repair (Batch A, 2026-10-22) no bundled row carries a
  // numeric breathing_cue, so the guard is exercised on a synthetic copy of
  // Surya Namaskar that differs ONLY in that field.
  // Since library v31 (docs/plans/2026-12-02-media-codex-95.md) the real Surya Namaskar and Wall Sit carry an animation too, so
  // every assertion below that needs a row WITHOUT one uses a synthetic copy with its media keys removed (the E001 precedent
  // below). The mirror (the real rows resolve an animation) is pinned in exercise_media_fallback_chain_test.dart.
  final surya = lib.firstWhere((e) => e['name'] == 'Surya Namaskar');
  Map<String, dynamic> noMedia(Map<String, dynamic> row) => {
        for (final e in row.entries)
          if (!e.key.startsWith('media_')) e.key: e.value,
      };
  await HiveService.instance.exerciseBox.put('TEST_NUMERIC_BREATHING', {
    ...noMedia(surya),
    'id': 'TEST_NUMERIC_BREATHING',
    'name': 'Synthetic Numeric Breathing',
    'breathing_cue': '12',
  });
  await HiveService.instance.exerciseBox.put('TEST_NO_ART', {
    ...noMedia(surya),
    'id': 'TEST_NO_ART',
    'name': _noArt,
  });
  final wallSit = lib.firstWhere((e) => e['name'] == 'Wall Sit');
  await HiveService.instance.exerciseBox.put('TEST_PLATE_ONLY_HOLD', {
    ...noMedia(wallSit),
    'id': 'TEST_PLATE_ONLY_HOLD',
    'name': _plateOnlyHold,
  });
  // Since the OI-443 data step (seed v17) the real Barbell Bench Press (E001) carries an animation, and the sheet then shows the
  // animation box instead of the START / END drawings (and needs a ProviderScope this harness does not give). The plate-only
  // assertions below use a synthetic COPY of that row with its media keys removed, so a later batch that maps another real row
  // cannot silently change what they prove. The mirror (the real E001 shows ONE animation view and no plates) is pinned in
  // exercise_media_fallback_chain_test.dart.
  final bench = lib.firstWhere((e) => e['name'] == 'Barbell Bench Press');
  await HiveService.instance.exerciseBox.put('TEST_PLATE_ONLY_PAIR', {
    for (final e in bench.entries)
      if (!e.key.startsWith('media_')) e.key: e.value,
    'id': 'TEST_PLATE_ONLY_PAIR',
    'name': _plateOnlyPair,
  });
}

const _plateOnlyPair = 'Synthetic Plate Only Pair';
const _plateOnlyHold = 'Synthetic Plate Only Hold';
const _noArt = 'Synthetic No Art';

List<Map<String, dynamic>> _library() =>
    (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync())
            as List)
        .cast<Map<String, dynamic>>();

int _cueLines(Map<String, dynamic> e) => (e['coaching_cues'] as List)
    .expand((c) => c.toString().split(';'))
    .where((c) => c.trim().isNotEmpty)
    .length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDownAll(() async {
    if (_tempDir == null) return;
    await Hive.close();
    if (_tempDir!.existsSync()) {
      try {
        _tempDir!.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  Future<void> open(WidgetTester t, String name, {Size? surface}) async {
    await t.runAsync(_ensureHive);
    if (surface != null) {
      await t.binding.setSurfaceSize(surface);
      addTearDown(() => t.binding.setSurfaceSize(null));
    }
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => ExercisePlateSheet.show(ctx, name),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  // ---- FIRST, and Hive-free by design: this is the empty state the sheet
  // renders for the 127 exercises with no drawing, and it primes the font
  // failure cache before any path_provider mock exists. ----
  testWidgets('the no-drawing empty state renders at the sheet size', (t) async {
    // Renders EVERY AppTypography style the sheet uses, not just the monogram's.
    // GoogleFonts caches per family+weight, so priming JetBrains Mono alone
    // leaves DM Sans (the cue lines) to fail on whichever test renders it first.
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ExerciseMonogram(name: 'Surya Namaskar', size: 96),
              Text('prime mono', style: AppTypography.mono),
              Text('prime monoXs', style: AppTypography.monoXs),
              Text('prime bodySm', style: AppTypography.bodySm),
              Text('prime body', style: AppTypography.body),
            ],
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('SN'), findsOneWidget);
  });

  testWidgets('a pair shows TWO plates labelled START and END', (t) async {
    await open(t, _plateOnlyPair);
    expect(find.byType(SvgPicture), findsNWidgets(2));
    expect(find.text('START'), findsOneWidget);
    expect(find.text('END'), findsOneWidget);
  });

  testWidgets('a hold shows ONE plate and never says END', (t) async {
    await open(t, _plateOnlyHold);
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.text('END'), findsNothing);
    expect(find.text('HOLD THIS POSITION'), findsOneWidget);
  });

  testWidgets('no artwork shows the monogram, not a broken box', (t) async {
    await open(t, _noArt);
    expect(find.byType(SvgPicture), findsNothing);
    expect(find.text('NO DRAWING YET'), findsOneWidget);
  });

  testWidgets('a REAL breathing cue renders', (t) async {
    // Barbell Bench Press carries "Inhale down, exhale on press" (verified
    // against the library; the synthetic plate-only copy carries the same
    // field). Without this positive half, the suppression test below would pass
    // on a sheet that never renders BREATHING at all.
    await open(t, _plateOnlyPair);
    expect(find.text('BREATHING'), findsOneWidget);
  });

  testWidgets('a NUMERIC breathing_cue is suppressed', (t) async {
    // A synthetic copy of Surya Namaskar whose breathing_cue is "12" — the shape
    // the 136 shifted rows had before the OI-149 repair (met_value pushed into
    // the field). Only the number differs from the real row below.
    await open(t, 'Synthetic Numeric Breathing');
    // Positive control: the synthetic row resolved (its cue renders), so the
    // missing heading is the guard's doing, not a failed lookup.
    expect(find.text('12 positions with coordinated breath'), findsOneWidget);
    expect(find.text('BREATHING'), findsNothing);
  });

  testWidgets("Surya Namaskar's repaired breathing cue renders", (t) async {
    // The mirror of the test above: the same row with its repaired text shows
    // BREATHING, so the suppression is caused by the number and nothing else (the no-media copy of the real row).
    await open(t, _noArt);
    expect(find.text('BREATHING'), findsOneWidget);
  });

  testWidgets('the sheet scrolls rather than overflowing at 320x480', (t) async {
    // The genuine worst case: an exercise WITH two plates (each AspectRatio 1)
    // AND the most cue lines. Picked from the data rather than by hand — the
    // first attempt named an exercise with no artwork at all, so it rendered
    // one monogram instead of two square plates and tested nothing.
    //
    // Only rows WITHOUT an animation: a row that has one renders the animation box (one square, not two plates) and the test
    // would test nothing again. The candidate set is asserted non-empty, so that a batch that maps every pair row fails here
    // instead of passing vacuously.
    final candidates = _library()
        .where((e) => e['demo_pair'] == true && e['coaching_cues'] is List && !e.containsKey('media_slug'))
        .toList();
    expect(candidates, isNotEmpty, reason: 'no plate-only pair row is left to be the worst case');
    final worst = candidates.reduce((a, b) => _cueLines(a) >= _cueLines(b) ? a : b);
    await open(t, worst['name'] as String, surface: const Size(320, 480));
    expect(t.takeException(), isNull, reason: 'RenderFlex overflow');
    expect(find.byType(SingleChildScrollView), findsWidgets);
  });
}
