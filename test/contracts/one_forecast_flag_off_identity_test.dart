// AS1b3 (OI-711), T0: with `enable_one_forecast` OFF (the default) every
// forecast site runs the code it ran before this landing.
//
//  (a) the flag: only a stored bool `true` is ON; its one writer; the test
//      override;
//  (b) `oneForecastOr`: OFF never calls the forecast arm;
//  (c) each site's LEGACY body is textually what it was on main at the base
//      commit (test/fixtures/one_forecast_legacy_slices.json, captured with
//      `git show 217cd16a6:<file>`, whitespace collapsed);
//  (d) who may name the flag and the provider, and where inside each site.
//
// That the provider is never CREATED with the switch off is asserted where
// the sites are pumped: one_forecast_sites_test.dart (the Reports line, the
// weight card, the photo viewer), one_forecast_profile_screen_test.dart,
// one_forecast_nutrition_screen_test.dart, and Test J's neighbour in
// day_rollover_provider_invalidation_behavioral_test.dart.
//
// The flip commit deletes this file and the fixture
// (docs/ship_dark_pending_review.yaml, OI-711).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/profile/services/one_forecast_flag.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/read_screen_source.dart';

String _collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Every Dart file under lib/, comment-stripped, keyed by its '/' path.
Map<String, String> _lib() => {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart'))
          f.path.replaceAll('\\', '/'): readSourceFileStripped(f.path),
    };

List<String> _filesNaming(Map<String, String> lib, RegExp name) =>
    [for (final e in lib.entries) if (name.hasMatch(e.value)) e.key]..sort();

/// The index just past the bracket that closes the one opened at [open].
int _closeOf(String s, int open) {
  const pairs = {'(': ')', '{': '}'};
  final want = pairs[s[open]]!;
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    if (s[i] == s[open]) depth++;
    if (s[i] == want) {
      depth--;
      if (depth == 0) return i + 1;
    }
  }
  throw StateError('unbalanced from $open');
}

const _p = 'lib/features/profile';
// AS2b2 (OI-299): behind its own flag, `enable_captains_log`.
const _captainsLogFile =
    'lib/features/profile/providers/captains_log_provider.dart';
const _flagFile = '$_p/services/one_forecast_flag.dart';
const _providerFile = '$_p/providers/goal_forecast_provider.dart';
const _devPanel = 'lib/features/dev/dev_panel_screen.dart';

// The six sites that read the provider behind the switch.
const _exprSites = [
  'lib/features/nutrition/screens/nutrition_screen.dart',
  '$_p/screens/profile/journey_timeline.dart',
  '$_p/screens/photo_timeline_viewer.dart',
  'lib/features/home/widgets/home_weight_trend_card.dart',
];
const _ifSites = [
  '$_p/screens/profile/nutrition_targets.dart',
  '$_p/screens/profile/subscription_section.dart',
];

/// The whole forecast arm of each `oneForecastOr` site, whitespace-collapsed
/// (from `forecast:` up to the call's closing parenthesis).
const _legacyArms = {
  'lib/features/nutrition/screens/nutrition_screen.dart':
      'legacy: () => _projectionLine(profile),',
  '$_p/screens/profile/journey_timeline.dart': 'legacy: () => journey.etaText,',
  '$_p/screens/photo_timeline_viewer.dart':
      'legacy: () => ends == null ? null : journeyTrajectory( goal: goal, '
          'target: target, first: ends.first, last: ends.last) .etaText,',
  'lib/features/home/widgets/home_weight_trend_card.dart': 'legacy: () => null,',
};
const _sentenceArm = 'forecast: () => ref.watch(goalForecastProvider)?.sentence,';
const _forecastArms = {
  'lib/features/nutrition/screens/nutrition_screen.dart': _sentenceArm,
  '$_p/screens/profile/journey_timeline.dart': _sentenceArm,
  '$_p/screens/photo_timeline_viewer.dart': _sentenceArm,
  'lib/features/home/widgets/home_weight_trend_card.dart':
      'forecast: () { final view = ref.watch(goalForecastProvider); '
          'return view == null ? null : '
          'forecastReachedOverride(view.forecast.kind); },',
};

void main() {
  tearDown(() => OneForecastFlag.debugOverride = null);

  // ── (a) the flag ────────────────────────────────────────────────────────
  group('the flag', () {
    test('with no Hive at all it is OFF', () {
      expect(OneForecastFlag.debugOverride, isNull);
      expect(OneForecastFlag.enabled, isFalse);
    });

    group('on real Hive', () {
      late Directory tmp;
      setUp(() async => tmp = await setUpHiveForTests());
      tearDown(() async => tearDownHiveForTests(tmp));

      test('only a stored bool true is ON', () async {
        final box = HiveService.instance.configBox;
        expect(box.containsKey(kOneForecastFlag), isFalse);
        expect(OneForecastFlag.enabled, isFalse, reason: 'absent');
        for (final v in <Object>[false, 'true', 1, 'yes', 1.0, <Object>[true]]) {
          await box.put(kOneForecastFlag, v);
          expect(OneForecastFlag.enabled, isFalse, reason: '$v');
        }
        await box.put(kOneForecastFlag, true);
        expect(OneForecastFlag.enabled, isTrue);
      });

      test('the key is enable_one_forecast', () {
        expect(kOneForecastFlag, 'enable_one_forecast');
      });

      test('debugSet: ON stores the bool true, OFF deletes the key', () async {
        final box = HiveService.instance.configBox;
        await OneForecastFlag.debugSet(true);
        expect(identical(box.get(kOneForecastFlag), true), isTrue,
            reason: 'the bool, not a String');
        expect(OneForecastFlag.enabled, isTrue);
        await OneForecastFlag.debugSet(false);
        expect(box.containsKey(kOneForecastFlag), isFalse,
            reason: 'deleted, not a stored false');
        expect(OneForecastFlag.enabled, isFalse);
        // Idempotent both ways, and OFF clears whatever was stored.
        await OneForecastFlag.debugSet(true);
        await OneForecastFlag.debugSet(true);
        expect(OneForecastFlag.enabled, isTrue);
        await box.put(kOneForecastFlag, 'true');
        await OneForecastFlag.debugSet(false);
        expect(box.containsKey(kOneForecastFlag), isFalse);
      });

      test('the test override wins both ways; null restores the stored value',
          () async {
        await OneForecastFlag.debugSet(true);
        OneForecastFlag.debugOverride = false;
        expect(OneForecastFlag.enabled, isFalse);
        OneForecastFlag.debugOverride = null;
        expect(OneForecastFlag.enabled, isTrue);
        await OneForecastFlag.debugSet(false);
        OneForecastFlag.debugOverride = true;
        expect(OneForecastFlag.enabled, isTrue);
        OneForecastFlag.debugOverride = null;
        expect(OneForecastFlag.enabled, isFalse);
      });
    });
  });

  // ── (b) the one branch ──────────────────────────────────────────────────
  group('oneForecastOr', () {
    test('OFF: the legacy value, and the forecast arm is never called', () {
      var legacy = 0, forecast = 0;
      OneForecastFlag.debugOverride = false;
      final v = oneForecastOr<String>(
        legacy: () {
          legacy++;
          return 'old';
        },
        forecast: () {
          forecast++;
          return 'new';
        },
      );
      expect(v, 'old');
      expect((legacy, forecast), (1, 0));
    });

    test('ON: the forecast value, and the legacy arm is never called', () {
      var legacy = 0, forecast = 0;
      OneForecastFlag.debugOverride = true;
      final v = oneForecastOr<String?>(
        legacy: () {
          legacy++;
          return 'old';
        },
        forecast: () {
          forecast++;
          return null;
        },
      );
      expect(v, isNull);
      expect((legacy, forecast), (0, 1));
    });

    test('with no override and no Hive it is the legacy arm', () {
      expect(oneForecastOr<int>(legacy: () => 1, forecast: () => 2), 1);
    });
  });

  // ── (c) the legacy bodies are main's, textually ─────────────────────────
  group('each legacy body is what it was at the base commit', () {
    final fixture = jsonDecode(
            File('test/fixtures/one_forecast_legacy_slices.json').readAsStringSync())
        as Map<String, dynamic>;
    final names = [for (final k in fixture.keys) if (!k.startsWith('_')) k];

    test('the fixture holds the ten slices', () {
      expect(names, [
        'S1 Nutrition _projectionLine',
        'S2 MY TARGETS legacy block',
        'S3 tap gate legacy body',
        'S3 sheet legacy line',
        'S4 Reports line legacy body',
        'S4 Reports callout class',
        'S5 Journey rule call',
        'S6 viewer legacy expression',
        'N1 chart own rule',
        'maintain_as_of moved members',
      ]);
      expect(fixture['_base'], '217cd16a6');
    });

    for (final name in names) {
      test(name, () {
        final row = fixture[name] as Map<String, dynamic>;
        final start = row['start'] as String;
        final end = row['end'] as String?;
        var want = row['text'] as String;
        var path = row['file'] as String;
        var toEnd = end == null;
        if (name == 'maintain_as_of moved members') {
          // The three members MOVED: on main they end where the next doc
          // comment begins; in their new file they run to the end.
          path = '$_p/services/maintain_as_of.dart';
          expect(want.endsWith(end!), isTrue);
          want = want.substring(0, want.length - end.length).trim();
          toEnd = true;
        }
        final src = _collapse(File(path).readAsStringSync());
        expect(start.allMatches(src).length, 1,
            reason: 'the start marker must occur once in $path');
        final from = src.indexOf(start);
        final String got;
        if (toEnd) {
          got = src.substring(from);
        } else {
          // The end marker is searched FROM the start marker.
          final to = src.indexOf(end!, from + start.length);
          expect(to, greaterThan(from), reason: 'no end marker after the start');
          got = src.substring(from, to + end.length);
        }
        expect(got, want);
      });
    }
  });

  // ── (d) who names what, and where ───────────────────────────────────────
  group('source pins', () {
    final lib = _lib();

    test('the files that name the flag or its branch', () {
      expect(
        _filesNaming(lib, RegExp(r'\b(OneForecastFlag|oneForecastOr)\b')),
        [
          _devPanel,
          'lib/features/home/widgets/home_weight_trend_card.dart',
          'lib/features/nutrition/screens/nutrition_screen.dart',
          '$_p/screens/photo_timeline_viewer.dart',
          '$_p/screens/profile/journey_timeline.dart',
          '$_p/screens/profile/nutrition_targets.dart',
          '$_p/screens/profile/subscription_section.dart',
          _flagFile,
          '$_p/widgets/weight_projection_callout.dart',
        ]..sort(),
      );
    });

    test('the files that name the provider', () {
      expect(
        _filesNaming(lib, RegExp(r'\bgoalForecastProvider\b')),
        [
          'lib/core/services/day_rollover_service.dart',
          ..._exprSites,
          ..._ifSites,
          _providerFile,
          _captainsLogFile,
          // The weight that decides who sees the daily burn (AS4a-1) and whom a
          // calorie card may ask (AS4a-4): `weightKg`.
          '$_p/providers/daily_burn_provider.dart',
          '$_p/providers/proposals_provider.dart',
          // The same weight, and the forecast a review states (AS6e-1c).
          '$_p/providers/progress_review_inputs_provider.dart',
          '$_p/widgets/one_forecast_line.dart',
        ]..sort(),
      );
    });

    test('the Captain\'s Log takes the trend of the view and nothing else, and '
        'no forecast place reads the trend (AS2b2)', () {
      final trend = RegExp(r'\.trend\b');
      final readers = [
        for (final path
            in _filesNaming(lib, RegExp(r'\bgoalForecastProvider\b')))
          if (trend.hasMatch(lib[path]!)) path,
      ];
      expect(readers, [_captainsLogFile]);
      final log = lib[_captainsLogFile]!;
      expect(
          RegExp(r'(\w+)\(goalForecastProvider\)')
              .allMatches(log)
              .map((m) => m[1]),
          ['watch', 'invalidate']);
      expect('goalForecastProvider'.allMatches(log).length, 2);
      expect([
        for (final m in RegExp(r'\bview\b[.!?]*(\w*)').allMatches(log)) m[1],
      ], ['', '', '', 'trend'],
          reason: 'its declaration, its null check, that error text, .trend');
      expect(log.contains('OneForecastFlag'), isFalse);
    });

    test('the pace sheet reads no flag and no provider', () {
      final sheet = lib['$_p/screens/profile/pace_detail_sheet.dart']!;
      expect(sheet.contains('OneForecastFlag'), isFalse);
      expect(sheet.contains('oneForecastOr'), isFalse);
      expect(sheet.contains('goalForecastProvider'), isFalse);
      // It is handed the view by the tap gate.
      expect(sheet.contains('GoalForecastView? forecast,'), isTrue);
    });

    for (final path in _exprSites) {
      test('$path: the provider is read once, inside the forecast arm', () {
        final src = lib[path]!;
        expect('goalForecastProvider'.allMatches(src).length, 1);
        expect('oneForecastOr'.allMatches(src).length, 1);
        final call = src.indexOf('oneForecastOr');
        final open = src.indexOf('(', call);
        final close = _closeOf(src, open);
        final body = src.substring(open, close);
        final legacyAt = body.indexOf('legacy:');
        final forecastAt = body.indexOf('forecast:');
        final readAt = body.indexOf('goalForecastProvider');
        expect(legacyAt, greaterThan(0));
        expect(forecastAt, greaterThan(legacyAt),
            reason: 'legacy first, then forecast');
        expect(readAt, greaterThan(forecastAt),
            reason: 'the read is in the forecast arm, not the legacy arm');
        // And the flag is read nowhere else in the file.
        expect(src.contains('OneForecastFlag'), isFalse);
        // The forecast arm, whole: the provider's answer and nothing else. A
        // `?? <legacy>` after it would bring the second forecast back for a
        // view with no sentence (code review A2).
        // The legacy arm, whole (the slices of (c) end before it at two
        // sites; code review B2).
        expect(_collapse(body.substring(legacyAt, forecastAt)),
            _legacyArms[path],
            reason: 'the legacy arm of $path is the call it was on main');
        expect(_collapse(body.substring(forecastAt)), '${_forecastArms[path]} )',
            reason: 'the forecast arm of $path is exactly the provider read');
      });
    }

    for (final path in _ifSites) {
      test('$path: the provider is read once, inside the switch-on block', () {
        final src = lib[path]!;
        expect('goalForecastProvider'.allMatches(src).length, 1);
        const head = 'if (OneForecastFlag.enabled) {';
        expect(head.allMatches(src).length, 1);
        expect('OneForecastFlag'.allMatches(src).length, 1);
        final at = src.indexOf(head);
        final open = at + head.length - 1;
        final close = _closeOf(src, open);
        final readAt = src.indexOf('goalForecastProvider');
        expect(readAt, greaterThan(open));
        expect(readAt, lessThan(close));
      });
    }

    test('the legacy rule of each sentence site is named nowhere but in its '
        'legacy arm (a fallback at a USE of the variable would bring the '
        'second forecast back; code review, delta note n1)', () {
      final nutrition =
          lib['lib/features/nutrition/screens/nutrition_screen.dart']!;
      // The definition and the legacy arm.
      expect('_projectionLine('.allMatches(nutrition).length, 2);
      final journey = lib['$_p/screens/profile/journey_timeline.dart']!;
      // The record built without weigh-ins, and the legacy arm.
      expect('journey.etaText'.allMatches(journey).length, 1);
      expect(RegExp(r'\.etaText\b').allMatches(journey).length, 1);
      final viewer = lib['$_p/screens/photo_timeline_viewer.dart']!;
      expect('journeyTrajectory('.allMatches(viewer).length, 1);
      expect(RegExp(r'\betaText\b').allMatches(viewer).length, 1);
      // Each result is a `final`, so no later statement can replace it.
      expect(nutrition.contains('final projectionLine = oneForecastOr<String?>('),
          isTrue);
      expect(journey.contains('final etaText = oneForecastOr<String?>('),
          isTrue);
      expect(viewer.contains('final prediction = oneForecastOr<String?>('),
          isTrue);
    });

    test('MY TARGETS: the chevron defaults to shown, and only the switch-on '
        'block may change it (code review B2)', () {
      final src = lib['$_p/screens/profile/nutrition_targets.dart']!;
      const decl = 'var showChevron = true;';
      expect(decl.allMatches(src).length, 1);
      // One other assignment, inside the switch-on block.
      final assigns = RegExp(r'\bshowChevron\s*=(?!=)').allMatches(src).toList();
      expect(assigns.length, 2);
      const head = 'if (OneForecastFlag.enabled) {';
      final open = src.indexOf(head) + head.length - 1;
      final close = _closeOf(src, open);
      expect(assigns.first.start, lessThan(open), reason: 'the declaration');
      expect(assigns.last.start, greaterThan(open));
      expect(assigns.last.start, lessThan(close));
      // Read once, by the row.
      expect('if (showChevron) ...['.allMatches(src).length, 1);
      expect(RegExp(r'\bshowChevron\b').allMatches(src).length, 3);
    });

    test('the Reports line: one early return, before the legacy body', () {
      final src = lib['$_p/widgets/weight_projection_callout.dart']!;
      const ret = 'if (OneForecastFlag.enabled) return const OneForecastLine();';
      expect(ret.allMatches(src).length, 1);
      expect('OneForecastFlag'.allMatches(src).length, 1);
      expect(src.indexOf(ret), lessThan(src.indexOf('final targetWeight =')));
      expect(src.contains('goalForecastProvider'), isFalse);
    });

    test('the dev panel\'s toggle: its whole body', () {
      final panel = lib[_devPanel]!;
      const sig = 'Future<void> _toggleOneForecast() async {';
      final start = panel.indexOf(sig);
      expect(start, greaterThan(0));
      final end = panel.indexOf('\n  }\n', start);
      expect(end, greaterThan(start));
      expect(
        _collapse(panel.substring(start, end)),
        'Future<void> _toggleOneForecast() async { '
        'final next = !OneForecastFlag.enabled; '
        'await OneForecastFlag.debugSet(next); '
        'if (!mounted) return; '
        'ref.invalidate(userProfileProvider); '
        'ref.invalidate(weightHistoryProvider); '
        'setState(() {}); '
        "_toast('\$kOneForecastFlag = \${next ? 'ON' : 'OFF'}');",
      );
      expect('_toggleOneForecast'.allMatches(panel).length, 2,
          reason: 'the method and its one button');
    });

    test('one writer of the key, one caller of the writer, and the name '
        'counted per file', () {
      expect(_filesNaming(lib, RegExp(r'\bOneForecastFlag\.debugSet\(')),
          [_devPanel]);
      expect(_filesNaming(lib, RegExp(r'\b(put|delete)\(\s*kOneForecastFlag\b')),
          [_flagFile]);
      final uses = <String, int>{
        for (final e in lib.entries)
          if (RegExp(r'\bkOneForecastFlag\b').hasMatch(e.value))
            e.key: RegExp(r'\bkOneForecastFlag\b').allMatches(e.value).length,
      };
      expect(uses, {
        _devPanel: 2, // the row's label and the toast
        _flagFile: 4, // the declaration, the put, the delete, the read
      });
      // The literal itself appears once in the app.
      expect(_filesNaming(lib, RegExp("'enable_one_forecast'")), [_flagFile]);
    });

    test('no file under lib/ touches the test override but the flag file', () {
      expect(_filesNaming(lib, RegExp(r'\bdebugOverride\b')), [_flagFile]);
      // The declaration and the read in `enabled`.
      expect(RegExp(r'\bdebugOverride\b').allMatches(lib[_flagFile]!).length, 2);
    });

    test('nothing listens to the two providers the toggle invalidates', () {
      final listener = RegExp(
          r'\.listen(Manual)?\s*(<[^>(]*>)?\(\s*(userProfileProvider|weightHistoryProvider)\b');
      expect(_filesNaming(lib, listener), isEmpty,
          reason: 'the dev toggle invalidates both to redraw the open '
              'screens: a listener with a side effect would run on it');
    });

    test('under test/ the override is assigned only by the fixture helper '
        'and this file', () {
      final assign = RegExp(
          r'OneForecastFlag\s*\)?\s*\.\s*debugOverride\s*(\?\?|[|&^])?=(?!=)');
      final hits = <String>[
        for (final f in Directory('test').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              assign.hasMatch(readSourceFileStripped(f.path)))
            f.path.replaceAll('\\', '/'),
      ]..sort();
      expect(hits, [
        'test/contracts/one_forecast_flag_off_identity_test.dart',
        'test/helpers/one_forecast_fixture.dart',
      ]);
    });
  });
}
