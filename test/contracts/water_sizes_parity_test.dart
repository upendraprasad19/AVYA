// OI-591 (root CLAUDE.md rule 25: coach and app use one rule). The coach's
// tag instructions typed their own water sizes ("1 bottle=750ml") while the
// app's BOTTLE button logs 500 ml. The app's named sizes now live in ONE
// table (kWaterQuickSizes); the server's line is built from its port
// (WATER_QUICK_SIZES in supabase/functions/_shared/water_sizes.ts). Both are
// held to supabase/functions/_shared/testdata/water_sizes_fixture.json: here
// against the app's table and the port's source text, and in
// supabase/functions/_shared/water_sizes_test.ts against the port itself.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/water_sizes.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/home/widgets/water_quick_sheet.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';

import '../helpers/hive_test_setup.dart';

String _code(String path) => File(path)
    .readAsLinesSync()
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

class _CountingWater extends WaterIntakeNotifier {
  @override
  int build() => 0;
  @override
  Future<void> addWater(int ml) async => state = state + ml;
}

void main() {
  final fixture = jsonDecode(File(
    'supabase/functions/_shared/testdata/water_sizes_fixture.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final sizes = (fixture['sizes'] as List).cast<Map<String, dynamic>>();

  test('kWaterQuickSizes equals the fixture, in order', () {
    expect(
      [for (final s in kWaterQuickSizes) {'key': s.key, 'ml': s.ml}],
      sizes,
    );
    expect(kWaterQuickSizes.map((s) => s.label).toSet().length,
        kWaterQuickSizes.length);
    expect(waterQuickSize('bottle').ml, 500);
    expect(waterQuickSize('glass').ml, 250);
  });

  test('the server port WATER_QUICK_SIZES holds the same keys and ml', () {
    final src = _code('supabase/functions/_shared/water_sizes.ts');
    final table = src.substring(
      src.indexOf('export const WATER_QUICK_SIZES'),
      src.indexOf('];', src.indexOf('export const WATER_QUICK_SIZES')),
    );
    final rows = RegExp(r'\{ key: "([a-z_]+)", word: "[a-z ]+", ml: (\d+) \}')
        .allMatches(table)
        .map((m) => {'key': m.group(1), 'ml': int.parse(m.group(2)!)})
        .toList();
    expect(rows, sizes);
  });

  test('every app surface reads the table: no typed size is left', () {
    final sheet = _code('lib/features/home/widgets/water_quick_sheet.dart');
    expect(RegExp(r'_addWater\(\s*\d').hasMatch(sheet), isFalse,
        reason: 'a typed ml in the water sheet is a second copy');
    expect(sheet.contains('for (var i = 0; i < kWaterQuickSizes.length; i++)'),
        isTrue);
    for (final s in kWaterQuickSizes) {
      expect(sheet.contains("'${s.label}'"), isFalse,
          reason: 'the label ${s.label} comes from the table');
    }
    final card = _code('lib/features/nutrition/widgets/hydration_card.dart');
    expect(RegExp(r'_quickAddButton\(\s*[^w]').hasMatch(card.replaceFirst(
        'Widget _quickAddButton(WaterQuickSize size)', '')), isFalse);
    // B-pass 297678e87 finding 3: the sync part file keeps a typed glass
    // size for the cloud `glasses` column; it must equal the table's.
    final sync = _code('lib/core/services/sync/sync_nutrition.dart');
    final typed = RegExp(r"'glasses': \(raw / (\d+)\)\.round\(\),")
        .allMatches(sync)
        .toList();
    expect(typed, hasLength(1));
    expect(int.parse(typed.single.group(1)!), waterQuickSize('glass').ml);
    final provider =
        _code('lib/features/nutrition/providers/nutrition_provider.dart');
    expect(
        provider.contains(
            "Future<void> increment() async => addWater(waterQuickSize('glass').ml);"),
        isTrue);
    expect(
        provider.contains(
            "state = (state - waterQuickSize('glass').ml).clamp(0, 5000);"),
        isTrue);
  });

  testWidgets('typography warmup', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            for (final s in <TextStyle>[
              AppTypography.display, AppTypography.h1, AppTypography.h2,
              AppTypography.h3, AppTypography.body, AppTypography.bodySm,
              AppTypography.mono, AppTypography.monoXs, AppTypography.numeric,
              AppTypography.buttonLabel, AppTypography.displayItalicAccent,
              AppTypography.displayXL, AppTypography.displayL,
              AppTypography.displayM, AppTypography.titleL,
              AppTypography.titleM, AppTypography.titleS, AppTypography.bodyL,
              AppTypography.bodyM, AppTypography.bodyS, AppTypography.label,
              AppTypography.micro,
            ])
              Text('a', style: s),
          ]),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsWidgets);
  });

  group('the Home water sheet', () {
    late Directory dir;
    setUp(() async => dir = await setUpHiveForTests());
    tearDown(() async => tearDownHiveForTests(dir));

    testWidgets('shows one button per table entry: its ml and its name',
        (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        var closed = false;
        final closing =
            HiveUserSession.closeAll().whenComplete(() => closed = true);
        for (var i = 0; i < 80 && !closed; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)));
          await tester.pump();
        }
        await closing;
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [waterIntakeProvider.overrideWith(_CountingWater.new)],
        child: const MaterialApp(home: Scaffold(body: WaterQuickSheet())),
      ));
      await tester.pump();
      for (final s in sizes) {
        final size = waterQuickSize(s['key'] as String);
        expect(find.text('${s['ml']}ML'), findsOneWidget);
        expect(find.text(size.label), findsOneWidget);
      }
      // B-pass 297678e87 finding 1: each button LOGS the amount it shows.
      final c = ProviderScope.containerOf(
          tester.element(find.byType(WaterQuickSheet)));
      for (final s in sizes) {
        final before = c.read(waterIntakeProvider);
        await tester.tap(find.text('${s['ml']}ML'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(c.read(waterIntakeProvider) - before, s['ml'],
            reason: 'the ${s['ml']}ML button logs ${s['ml']} ml');
      }
      expect(tester.takeException(), isNull);
    });
  });
}
