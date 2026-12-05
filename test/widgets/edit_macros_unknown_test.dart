// test/widgets/edit_macros_unknown_test.dart
//
// Programme step 6d-i (plan docs/plans/custom-food-logged-unknown.md): the
// extracted Edit Macros sheet and its "unknown" handling.
//
// A field the entry remembers as unknown shows the stored (known-part) total with
// a caption, or BLANK with the hint "unknown" when that total is 0; Save writes
// such a field only when the user changed its text to another number (a typed 0
// included); an untouched one is omitted so its fractional stored total is never
// rewritten from the rounded prefill; the caption names what is unknown; a Save
// after an account change refuses; nothing overflows at 320 px and text scale 1.3.
//
// Mutants (each reddens a test below): the prefill blank for a MIXED meal; the
// blank prefill missing for a total of 0; Save treating an unchanged field as
// typed; a typed 0 treated as untouched; the caption missing / wrong list; the
// hint missing; the owner guard removed; an unknown field always sent.
//
// TWO testWidgets, ORDER LOAD-BEARING (root CLAUDE.md section 4.9): the first
// renders the fonts with NO path_provider mock; the second mocks path_provider
// and opens real Hive, awaiting the writer inside `runAsync`.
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
import 'package:icanbefitter/features/nutrition/widgets/edit_macros_sheet.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this._tmp);
  final String _tmp;
  @override
  Future<String?> getApplicationDocumentsPath() async => _tmp;
  @override
  Future<String?> getTemporaryPath() async => _tmp;
}

const _uid = 'eeee8888-eeee-eeee-eeee-eeeeeeeeeeee';
const _other = 'ffff9999-ffff-ffff-ffff-ffffffffffff';

Map<String, dynamic> _meal(
  String key, {
  required num protein,
  num carbs = 10,
  num fat = 4,
  List<String> unknown = const [],
  String slot = 'breakfast',
}) => {
  'id': key,
  'log_key': key,
  'date': '2026-12-05',
  'meal_type': slot,
  'total_calories': 250,
  'total_protein': protein,
  'total_carbs': carbs,
  'total_fat': fat,
  'total_fiber': 2,
  'items': [
    {
      'name': 'Home dal',
      'quantity_g': 150.0,
      'calories': 250.0,
      'protein': protein.toDouble(),
      'carbs': carbs.toDouble(),
      'fat': fat.toDouble(),
      'fiber': 2.0,
      if (unknown.isNotEmpty) 'unknown': unknown,
    },
  ],
  'source': 'manualSearch',
  'logged_at': '2026-12-05T03:00:00.000Z',
  'created_at': '2026-12-05T02:30:00.000Z',
  'entry_id': 'e-$key',
  if (unknown.isNotEmpty) 'unknown_fields': unknown,
};

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = Directory.systemTemp.createTempSync('edit_macros_unknown_');
  });

  tearDownAll(() async {
    GuardedBox.testBypassOwnership = false;
    await HiveUserSession.closeAll();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('pure rules', () {
    test('editMacrosInitialText: blank only for an unknown field at 0', () {
      final mixed = editMacrosInitialText(
        _meal('a', protein: 12.6, unknown: ['protein']),
      );
      expect(mixed['protein'], '12', reason: 'M: blank for a MIXED meal');
      final blank = editMacrosInitialText(
        _meal('b', protein: 0, fat: 0, unknown: ['protein', 'fat']),
      );
      expect(blank['protein'], '', reason: 'M: blank prefill missing');
      expect(blank['fat'], '');
      expect(blank['carbs'], '10', reason: 'a known field keeps its total');
      expect(blank['calories'], '250');
      final known = editMacrosInitialText(_meal('c', protein: 0));
      expect(known['protein'], '0', reason: 'a KNOWN 0 stays 0');
    });

    test('editMacrosSavePlan: unknown fields only when typed', () {
      const initial = {
        'calories': '250',
        'protein': '12',
        'carbs': '10',
        'fat': '',
        'fiber': '2',
      };
      final untouched = editMacrosSavePlan(
        initial: initial,
        current: {...initial, 'calories': '300'},
        unknown: ['protein', 'fat'],
      );
      expect(untouched.calories, 300);
      expect(untouched.protein, isNull, reason: 'M: unchanged sent as typed');
      expect(untouched.fat, isNull);
      expect(untouched.carbs, 10);
      expect(untouched.stated, isEmpty);

      final typed = editMacrosSavePlan(
        initial: initial,
        current: {...initial, 'protein': '0', 'fat': '7'},
        unknown: ['protein', 'fat'],
      );
      expect(typed.protein, 0, reason: 'M: a typed 0 read as untouched');
      expect(typed.fat, 7);
      expect(typed.stated, {'protein', 'fat'});

      final known = editMacrosSavePlan(
        initial: initial,
        current: {...initial, 'carbs': ''},
        unknown: const [],
      );
      expect(known.carbs, 0, reason: 'a known field clears to 0 as before');
      expect(known.stated, isEmpty);
    });

    test('editMacrosUnknownCaption names what is unknown', () {
      expect(
        editMacrosUnknownCaption(['protein']),
        'Protein: partly unknown in this meal; the number shown leaves it out.',
      );
      expect(
        editMacrosUnknownCaption(['protein', 'fat']),
        'Protein and fat: partly unknown in this meal; the number shown '
        'leaves them out.',
      );
      expect(
        editMacrosUnknownCaption(['protein', 'carbs', 'fat']),
        startsWith('Protein, carbs and fat: '),
      );
    });
  });

  // ---- FIRST, and Hive-free / path_provider-free by design. ----
  testWidgets('primes google_fonts fallbacks before path_provider is mocked', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Text('w', style: GoogleFonts.getFont('DM Sans')),
            Text(
              'w',
              style: GoogleFonts.getFont(
                'DM Sans',
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'w',
              style: GoogleFonts.getFont(
                'DM Sans',
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'w',
              style: GoogleFonts.getFont(
                'DM Sans',
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              'w',
              style: GoogleFonts.getFont(
                'JetBrains Mono',
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'w',
              style: GoogleFonts.getFont(
                'JetBrains Mono',
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final w in [
              FontWeight.w400,
              FontWeight.w500,
              FontWeight.w600,
              FontWeight.w700,
            ])
              Text('w', style: GoogleFonts.getFont('Fraunces', fontWeight: w)),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets(
    'the sheet: prefill, caption, hint, untouched save, typed save, owner guard, '
    '320 px',
    (tester) async {
      PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
      tester.view.physicalSize = const Size(1200, 2800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        Hive.init(tempDir.path);
        GuardedBox.testBypassOwnership = true;
        await HiveService.instance.init();
        await HiveUserSession.openForUser(_uid);
        await HiveService.instance.nutritionBox.clear();
      });

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        final closing = HiveUserSession.closeAll();
        var done = false;
        unawaited(closing.whenComplete(() => done = true));
        for (var i = 0; i < 40 && !done; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
        }
        await closing;
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      Future<void> seed(Map<String, dynamic> meal) async {
        await tester.runAsync(() async {
          await HiveService.instance.nutritionBox.put(meal['id'], meal);
        });
      }

      Map<String, dynamic> stored(String key) => Map<String, dynamic>.from(
        HiveService.instance.nutritionBox.get(key) as Map,
      );

      Future<void> openSheet(
        Map<String, dynamic> meal, {
        double width = 1200,
        double scale = 1.0,
      }) async {
        tester.view.physicalSize = Size(width, 2800);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              key: UniqueKey(),
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => TextButton(
                    key: const Key('open_sheet'),
                    onPressed: () => showEditMacrosSheet(ctx, meal),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('open_sheet')));
        await tester.pumpAndSettle();
      }

      Finder field(String f) => find.byKey(Key('edit_macros_field_$f'));
      TextField tf(String f) => tester.widget<TextField>(field(f));
      String text(String f) => tf(f).controller!.text;

      Future<void> save() async {
        await tester.tap(find.byKey(const Key('edit_macros_save')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pumpAndSettle();
      }

      // ── A mixed entry: the stored (known-part) total, the caption, the hint ──
      final mixed = _meal('nlog_mixed', protein: 12.6, unknown: ['protein']);
      await seed(mixed);
      await openSheet(mixed);
      expect(text('protein'), '12');
      expect(tf('protein').decoration!.hintText, 'unknown');
      expect(tf('carbs').decoration!.hintText, isNull);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('edit_macros_unknown_caption')))
            .data,
        editMacrosUnknownCaption(['protein']),
      );

      // Untouched unknown field + a changed calories value: the save goes
      // through; the stored 12.6 is rounded to 13 by the writer, never to the prefill "12".
      await tester.enterText(field('calories'), '300');
      await save();
      var row = stored('nlog_mixed');
      expect(row['total_calories'], 300);
      expect(
        row['total_protein'],
        13,
        reason: 'M: an unknown field always sent (rounded 12 would land)',
      );
      expect(row['unknown_fields'], ['protein']);

      // ── A fully unknown pair: blank + hint, typed 0 clears only that one ──
      final blank = _meal(
        'nlog_blank',
        protein: 0,
        fat: 0,
        unknown: ['protein', 'fat'],
      );
      await seed(blank);
      await openSheet(blank);
      expect(
        text('protein'),
        '',
        reason: 'a fully unknown value must not read 0',
      );
      expect(text('fat'), '');
      expect(tf('protein').decoration!.hintText, 'unknown');
      expect(tf('fat').decoration!.hintText, 'unknown');
      expect(
        tester
            .widget<Text>(find.byKey(const Key('edit_macros_unknown_caption')))
            .data,
        editMacrosUnknownCaption(['protein', 'fat']),
      );
      await tester.enterText(field('protein'), '0');
      await save();
      row = stored('nlog_blank');
      expect(
        row['unknown_fields'],
        ['fat'],
        reason: 'M: a typed 0 read as untouched keeps protein unknown',
      );
      expect(row['total_protein'], 0);
      expect(row['total_fat'], 0, reason: 'the untouched fat total stays');

      // ── A typed value on a mixed field clears the entry key, keeps the item ──
      final carbs = _meal(
        'nlog_carbs',
        protein: 8,
        carbs: 8,
        unknown: ['carbs'],
      );
      await seed(carbs);
      await openSheet(carbs);
      await tester.enterText(field('carbs'), '20');
      await save();
      row = stored('nlog_carbs');
      expect(row['total_carbs'], 20);
      expect(row.containsKey('unknown_fields'), isFalse);
      expect(
        ((row['items'] as List).single as Map)['unknown'],
        ['carbs'],
        reason: 'the item keeps what its own food could not tell',
      );

      // ── A known entry shows no caption and no hint ──
      final known = _meal('nlog_known', protein: 20);
      await seed(known);
      await openSheet(known);
      expect(
        find.byKey(const Key('edit_macros_unknown_caption')),
        findsNothing,
      );
      expect(tf('protein').decoration!.hintText, isNull);

      // ── The owner guard: a Save after an account change refuses ──
      final guarded = _meal('nlog_guard', protein: 12.6, unknown: ['protein']);
      await seed(guarded);
      await openSheet(guarded);
      await tester.enterText(field('calories'), '999');
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(_other);
      });
      // The SAME key exists in the other account's box, so a Save that is not
      // refused has a row to write to (without it the write finds nothing and
      // the guard could be removed unseen).
      await seed(guarded);
      await save();
      expect(
        stored('nlog_guard')['total_calories'],
        250,
        reason: 'M: owner guard removed (the other account\'s box was written)',
      );
      await tester.runAsync(() async {
        await HiveUserSession.openForUser(_uid);
      });
      expect(stored('nlog_guard')['total_calories'], 250);

      // ── 320 px at text scale 1.3: no overflow with the caption showing ──
      final narrow = _meal(
        'nlog_narrow',
        protein: 0,
        fat: 0,
        unknown: ['protein', 'carbs', 'fat'],
      );
      await seed(narrow);
      for (final (w, sc) in [(320.0, 1.3), (360.0, 1.0)]) {
        await openSheet(narrow, width: w, scale: sc);
        expect(
          tester.takeException(),
          isNull,
          reason:
              'M: the slot chips back in one Row overflow at 320 and 360 px '
              '($w px, scale $sc)',
        );
        expect(
          find.byKey(const Key('edit_macros_unknown_caption')),
          findsOneWidget,
        );
      }
    },
  );
}
