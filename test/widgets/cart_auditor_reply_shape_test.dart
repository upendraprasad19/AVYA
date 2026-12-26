// OI-553: the Cart Auditor screen shows the server's normalised reply.
//
// The server (supabase/functions/_shared/cart_reply.ts normalizeCartReply)
// and this reader are pinned against ONE file,
// supabase/functions/_shared/testdata/cart_reply_fixture.json (written by
// capture_cart_reply_fixture.ts from the normaliser): expected_new is a reply in
// the shape the new prompt asks for, expected_old one the model sent in the old
// shape. Each must show a score ring, one green check per "good" item, one
// amber warning per "swap" item, and every swap line.
//
// HARNESS NOTE (root CLAUDE.md 4.9, GoogleFonts + path_provider): the first test
// renders every font family the section uses BEFORE setUpHiveForTests installs
// its path_provider mock.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/nutrition/widgets/cart_auditor_section.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/large_text.dart';

class _Sub extends SubscriptionInfoNotifier {
  @override
  SubscriptionInfoData build() => const SubscriptionInfoData(isPro: true);
}

class _CartIdle extends CartAuditorNotifier {
  @override
  CartAuditorState build() => const CartAuditorState();
}

class _Cart extends CartAuditorNotifier {
  _Cart(this.result);
  final Map<String, dynamic> result;
  @override
  CartAuditorState build() => CartAuditorState(result: result);
}

final Map<String, dynamic> _fixture = jsonDecode(File(
        'supabase/functions/_shared/testdata/cart_reply_fixture.json')
    .readAsStringSync()) as Map<String, dynamic>;

void main() {
  testWidgets('typography warmup — GoogleFonts caches before any Hive mock',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          Text('a', style: AppTypography.body),
          Text('b', style: AppTypography.bodySm),
          Text('c', style: AppTypography.mono),
          Text('d', style: AppTypography.monoXs),
          Text('e', style: AppTypography.h3),
        ]),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('a'), findsOneWidget);
  });

  group('the Cart Auditor result view reads the normalised reply', () {
    late Directory dir;
    setUp(() async {
      dir = await setUpHiveForTests();
    });
    tearDown(() async {
      await tearDownHiveForTests(dir);
    });

    Future<void> pumpResult(WidgetTester tester, Map<String, dynamic> result) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cartAuditorProvider.overrideWith(() => _Cart(result)),
          cartAuditorRemainingProvider.overrideWithValue(5),
          subscriptionInfoProvider.overrideWith(_Sub.new),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: CartAuditorSection())),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    void expectShown(Map<String, dynamic> reply) {
      final items = (reply['items'] as List).cast<Map<String, dynamic>>();
      final good = items.where((i) => i['verdict'] == 'good').length;
      final swap = items.where((i) => i['verdict'] == 'swap').length;
      expect(good + swap, items.length, reason: 'every verdict is good or swap');
      expect(find.byIcon(Icons.check_circle), findsNWidgets(good));
      expect(find.byIcon(Icons.warning_amber_rounded), findsNWidgets(swap));
      for (final i in items) {
        expect(find.text(i['name'] as String), findsOneWidget);
      }
      final score = reply['health_score'] as int;
      expect(find.text('$score'), findsOneWidget);
      expect(find.text('/100'), findsOneWidget);
      for (final s in (reply['swap_suggestions'] as List).cast<Map<String, dynamic>>()) {
        expect(find.text('${s['from']} → ${s['to']} (${s['reason']})'), findsOneWidget);
      }
    }

    testWidgets('a reply in the new shape: score, green and amber rows, the swap line',
        (tester) async {
      final reply = _fixture['expected_new'] as Map<String, dynamic>;
      expect((reply['items'] as List).cast<Map<String, dynamic>>().any((i) => i['verdict'] == 'good'), isTrue);
      expect((reply['swap_suggestions'] as List), isNotEmpty);
      await pumpResult(tester, reply);
      expectShown(reply);
    });

    testWidgets('a reply the model sent in the old shape: mapped, so it shows a score and green rows too',
        (tester) async {
      final reply = _fixture['expected_old'] as Map<String, dynamic>;
      expect((reply['items'] as List).cast<Map<String, dynamic>>().any((i) => i['verdict'] == 'good'), isTrue);
      await pumpResult(tester, reply);
      expectShown(reply);
    });

    testWidgets('the raw old-shape reply (the bug): no score ring and every row amber',
        (tester) async {
      final raw = _fixture['model_old'] as Map<String, dynamic>;
      await pumpResult(tester, raw);
      expect(find.text('/100'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.byIcon(Icons.warning_amber_rounded),
          findsNWidgets((raw['items'] as List).length));
    });


    testWidgets(
        'large text on a 320-wide phone: the CART ANALYSIS score ring keeps its numbers inside (scale 1.6)',
        (tester) async {
      final reply = _fixture['expected_new'] as Map<String, dynamic>;
      useLargeTextPhone(tester, textScale: 1.6);
      final reports = await collectOverflows(() async {
        await pumpResult(tester, reply);
      });
      expect(reports, isEmpty);
      final score = reply['health_score'] as int;
      expect(find.text('$score'), findsOneWidget);
      expect(find.text('/100'), findsOneWidget);
      expect(tester.getBottomRight(find.text('/100')).dx, lessThanOrEqualTo(320));
      // the numbers stay inside the 56-point ring
      final ring = tester.getRect(find.byType(WardRing));
      expect(tester.getBottomRight(find.text('/100')).dy,
          lessThanOrEqualTo(ring.bottom + 0.5));
      expect(tester.getTopLeft(find.text('$score')).dy,
          greaterThanOrEqualTo(ring.top - 0.5));
    });

    testWidgets(
        'large text on a 320-wide phone: the UPLOAD SCREENSHOT button stays inside the screen (scale 1.6)',
        (tester) async {
      useLargeTextPhone(tester, textScale: 1.6);
      final reports = await collectOverflows(() async {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            cartAuditorProvider.overrideWith(_CartIdle.new),
            cartAuditorRemainingProvider.overrideWithValue(5),
            subscriptionInfoProvider.overrideWith(_Sub.new),
          ],
          child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(child: CartAuditorSection())),
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      });
      final mine = reportsIn(reports, ['cart_auditor_section.dart']);
      expect(mine, isEmpty, reason: mine.join('\n'));
      final f = find.text('UPLOAD SCREENSHOT');
      expect(f, findsOneWidget, reason: 'the words are still there');
      expect(tester.getBottomRight(f).dx, lessThanOrEqualTo(320));
      expect(tester.getTopLeft(f).dx, greaterThanOrEqualTo(0));
    });
  });
}
