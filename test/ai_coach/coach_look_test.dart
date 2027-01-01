// The coach tab since 2027-01-01 (docs/plans/coach-look.md, diagnose c4a7e2):
// the picture, the moving compass, the one-row header, the bubbles, the days,
// and that nothing typed or picked is dropped while a reply is under way.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/date_utils.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/ai_coach/widgets/chat_bubble.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_opening_bubble.dart';
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_backdrop.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_compass.dart';
import 'package:icanbefitter/features/ai_coach/widgets/coach_pro_tag.dart';
import 'package:icanbefitter/features/ai_coach/widgets/compass_tools_sheet.dart';
import 'package:icanbefitter/features/ai_coach/widgets/prompt_chip.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';

import '../helpers/large_text.dart';
import '../helpers/one_forecast_fixture.dart';
import '../helpers/real_screen_boot.dart';

final _sent = <String>[];
String? _opening;

class _Send extends SendMessageNotifier {
  @override
  Future<void> send(String message, {String? existingCoachKey, String? opening}) async {
    _sent.add(message);
    _opening = opening;
  }

  void busy(bool value) => state = value;
}

class _Sub extends SubscriptionInfoNotifier {
  static bool pro = false;
  @override
  SubscriptionInfoData build() => SubscriptionInfoData(isPro: pro);
}

double _contrast(Color ink, Color ground) {
  final a = ink.computeLuminance() + 0.05, b = ground.computeLuminance() + 0.05;
  return math.max(a, b) / math.min(a, b);
}

void main() {
  final rig = RealScreenBoot('coach_look_');
  rig.install();
  tearDown(() => PurchaseMode.debugOverrideForTests = null);

  testWidgets('the whole tab: header, picture, typing during a reply, orders',
      (tester) async {
    PurchaseMode.debugOverrideForTests = PurchaseMode.razorpay;
    final since = DateTime.now().toUtc().subtract(const Duration(days: 23));
    final over = await collectOverflows(() async {
      await rig.boot(tester,
          home: const AiCoachScreen(),
          profile: {
            ...kPlanOnlyState.profile,
            'onboarding_completed_at': since.toIso8601String(),
          },
          size: const Size(412, 915),
          overrides: [
            subscriptionInfoProvider.overrideWith(_Sub.new),
            sendMessageProvider.overrideWith(_Send.new),
            ownLogsBackProvider.overrideWith((ref) => true),
          ]);
      final c =
          ProviderScope.containerOf(tester.element(find.byType(AiCoachScreen)));
      final sender = c.read(sendMessageProvider.notifier) as _Send;
      bool soft() =>
          tester.widget<CoachBackdrop>(find.byType(CoachBackdrop)).soft;
      String field() =>
          tester.widget<TextField>(find.byType(TextField)).controller!.text;

      // A free account: no PRO tag, no count, the day of service.
      expect(find.text('Day 23 of service'), findsOneWidget);
      expect(find.byType(CoachProTag), findsNothing);
      expect(find.textContaining('left today'), findsNothing);

      // A short thread sits at the bottom, over the chips and the text box.
      expect(soft(), isFalse);
      final bubble = tester.getRect(find.byType(CoachOpeningBubble));
      final line = tester
          .widget<CoachOpeningBubble>(find.byType(CoachOpeningBubble))
          .opening
          .text;
      expect(bubble.top, greaterThan(500));
      expect(tester.getTopLeft(find.byType(PromptChip).first).dy - bubble.bottom,
          inInclusiveRange(0, 40));

      // A quick prompt sends its own words and leaves the draft alone.
      await tester.enterText(find.byType(TextField), 'my draft');
      await tester.tap(find.byType(PromptChip).first);
      await rig.settle(tester);
      expect(_sent, hasLength(1));
      expect(_opening, line, reason: 'the line he answers goes with it');
      expect(field(), 'my draft');
      _sent.clear();

      // The keyboard never moves the picture.
      final picture = find
          .descendant(
              of: find.byType(CoachBackdrop), matching: find.byType(Image))
          .first;
      final before = tester.getRect(picture);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await rig.settle(tester);
      expect(tester.getRect(find.byType(TextField)).bottom, lessThan(600));
      expect(tester.getRect(picture), before);
      tester.view.resetViewInsets();
      await rig.settle(tester);

      // While a turn holds the flag (a Retry, a photo): one can type, and
      // neither Enter nor the arrow drops the words.
      sender.busy(true);
      await rig.settle(tester);
      await tester.enterText(find.byType(TextField), 'two rotis');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await rig.settle(tester);
      expect(_sent, isEmpty);
      expect(field(), 'two rotis');
      // ... and a chip or a NEXT RANK button asks the same flag.
      (tester.widget<CoachComposer>(find.byType(CoachComposer)))
          .onSend('two rotis');
      await rig.settle(tester);
      expect(_sent, isEmpty);
      expect(field(), 'two rotis', reason: 'the words stay until they can go');
      expect(
          tester
              .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add))
              .onPressed,
          isNull);
      sender.busy(false);
      await rig.settle(tester);
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await rig.settle(tester);
      expect(_sent, ['two rotis']);
      expect(field(), isEmpty);

      // A free account taps Photo behind the +: the PRO sheet, as the
      // paperclip did.
      await tester.tap(find.byIcon(Icons.add));
      await rig.settle(tester);
      await rig.settle(tester);
      await tester.tap(find.text('Photo'));
      await rig.settle(tester);
      await rig.settle(tester);
      expect(find.byType(CompassToolsSheet), findsNothing);
      expect(find.byType(PaywallSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(PaywallSheet))).pop();
      await rig.settle(tester);
      await rig.settle(tester);

      // PRO: the tag stands under the bars, edge to edge, with a gap.
      _Sub.pro = true;
      c.invalidate(subscriptionInfoProvider);
      await rig.settle(tester);
      final bars =
          tester.getRect(find.byKey(const ValueKey('coach_rank_bars')));
      final tag = tester.getRect(find.byType(CoachProTag));
      expect(tag.left, bars.left);
      expect(tag.right, bars.right);
      expect(tag.top - bars.bottom, inInclusiveRange(3, 12));

      // A long thread: at its end, and the picture goes soft. Only the rows
      // in view are built.
      await tester.runAsync(() async {
        // One fixed noon, a second apart: no midnight, so no day label, falls
        // among the rows whatever the hour.
        final start = DateTime(2026, 12, 20, 12).toUtc();
        await HiveService.instance.coachBox.putAll({
          for (var i = 0; i < 600; i++)
            'coach_${start.add(Duration(seconds: i)).millisecondsSinceEpoch}':
                {
              'id': 'r$i',
              'user_message': 'question $i',
              // Short ones first, long ones last: the length guessed from
              // the rows above is always too short, on every clock.
              'ai_response': i < 560 ? 'Aye.' : 'A longer answer. ' * 12,
              'model_used': 'gemini',
              'mode': 'quick',
              'created_at': start.add(Duration(seconds: i))
                  .toIso8601String(),
            }
        });
      });
      c.read(chatHistoryProvider.notifier).refreshFromHive();
      await rig.settle(tester);
      await rig.settle(tester);
      expect(c.read(chatHistoryProvider).length, greaterThan(100));
      expect(soft(), isTrue);
      expect(find.byType(ChatBubble, skipOffstage: false).evaluate().length,
          lessThan(40));
      final scroll = tester
          .state<ScrollableState>(find
              .ancestor(
                  of: find.byType(ChatBubble).last,
                  matching: find.byType(Scrollable))
              .first)
          .position;
      expect(scroll.pixels, closeTo(scroll.maxScrollExtent, 1));
      expect(find.textContaining('A longer answer'), findsWidgets);

      // A new line eases the list down from far above. Its first end is a
      // guess, so jumps follow: a finger that takes the list over then keeps it.
      scroll.jumpTo(0);
      await rig.settle(tester);
      c.read(chatHistoryProvider.notifier).addMessage(ChatMessage(
          text: 'A new line. ' * 20, isUser: false, timestamp: DateTime.now()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.isScrollingNotifier.value, isTrue);
      for (var i = 0; i < 40 && scroll.isScrollingNotifier.value; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final finger = await tester.startGesture(const Offset(200, 400));
      await finger.moveBy(const Offset(0, 40));
      await finger.moveBy(const Offset(0, 160));
      await tester.pump();
      final held = scroll.pixels;
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scroll.pixels, held, reason: 'the finger holds the list');
      expect(scroll.maxScrollExtent - held, greaterThan(50));
      await finger.up();
      await rig.settle(tester);

      // Large system text on a small phone.
      tester.view.physicalSize = const Size(320, 568);
      for (final scale in [1.3, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await rig.settle(tester);
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    expect(over, isEmpty);
  });

  group('the compass', () {
    test('turns at rest, faster while the coach works, never leaps', () {
      final rest = CompassMotion(), busy = CompassMotion();
      final a = rest.turns.first, b = busy.turns.first;
      final needle = <double>[], searching = <double>[];
      for (var i = 0; i < 60; i++) {
        rest.advance(1 / 30, thinking: false);
        busy.advance(1 / 30, thinking: true);
        needle.add(rest.heading);
        searching.add(busy.heading);
      }
      double swing(List<double> v) => v.reduce(math.max) - v.reduce(math.min);
      expect(rest.turns.first - a, greaterThan(0.5));
      expect(busy.turns.first - b, greaterThan(2 * (rest.turns.first - a)));
      expect(swing(needle), lessThan(0.1));
      expect(swing(searching), greaterThan(1));
      final was = rest.turns.first;
      rest.advance(3600, thinking: false); // an hour in the background
      expect(rest.turns.first - was, lessThan(0.2));
    });

    testWidgets('stands still when the phone asks for no animations or the '
        'tab is hidden', (tester) async {
      Future<void> pump({bool still = false, bool shown = true}) =>
          tester.pumpWidget(MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: TickerMode(
                enabled: shown,
                child: const Center(child: CoachCompass(thinking: false))),
          ));
      await pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isTrue);
      await pump(still: true);
      expect(tester.hasRunningAnimations, isFalse);
      await pump();
      expect(tester.hasRunningAnimations, isTrue);
      await pump(shown: false);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('the orders fit a small phone with large text, no word broken',
      (tester) async {
    // Measured in the app's own fonts: the test font is twice as wide.
    await tester.runAsync(() async {
      for (final (family, file) in [
        (AppTypography.dmSans, 'DMSans'),
        (AppTypography.fraunces, 'Fraunces'),
        (AppTypography.jetBrainsMono, 'JetBrainsMono'),
      ]) {
        final loader = FontLoader(family);
        for (final f in Directory('assets/fonts')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.contains('$file-'))) {
          loader.addFont(f.readAsBytes().then(ByteData.sublistView));
        }
        await loader.load();
      }
    });
    for (final scale in [1.0, 1.3, 2.0]) {
      useLargeTextPhone(tester, textScale: scale, height: 1400);
      final over = await collectOverflows(() async {
        await tester.pumpWidget(MaterialApp(
            key: UniqueKey(),
            home: Scaffold(
                body: CompassToolsSheet(onSelect: (_, _) {}, isPro: false))));
      });
      expect(over, isEmpty);
      for (final e in find.byType(RichText).evaluate()) {
        final text = e.widget as RichText;
        final box = e.renderObject! as RenderBox;
        for (final word in text.text.toPlainText().split(' ')) {
          final tp = TextPainter(
              text: TextSpan(text: word, style: text.text.style),
              textScaler: text.textScaler,
              textDirection: TextDirection.ltr)
            ..layout();
          expect(tp.width, lessThanOrEqualTo(box.size.width + 0.5),
              reason: '"$word" at $scale');
          tp.dispose();
        }
      }
    }
  });

  group('the bubble', () {
    Future<void> pump(WidgetTester tester, String text, {bool isUser = true}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: ListView(children: [
              ChatBubble(text: text, isUser: isUser, timestamp: '19:42'),
            ]),
          ),
        ));

    testWidgets('the time stands beside the last words, or under them',
        (tester) async {
      for (final scale in [1.0, 1.3, 2.0]) {
        useLargeTextPhone(tester, textScale: scale, height: 640);
        await pump(tester, 'ok');
        final words = tester.getRect(find.text('ok'));
        final time = tester.getRect(find.text('19:42'));
        expect(time.left, greaterThan(words.right), reason: '$scale');
        expect(time.center.dy, inInclusiveRange(words.top, words.bottom));

        // Every length: the time never lies on the words.
        for (var n = 1; n < 60; n++) {
          final text = List.filled(n, 'ab').join(' ');
          await pump(tester, text);
          expect(tester.takeException(), isNull);
          final box = find.byWidgetPredicate(
              (w) => w is Text && w.textSpan?.toPlainText() == text);
          final p = tester.renderObject<RenderBox>(find.descendant(
              of: box, matching: find.byType(RichText)));
          final para = tester.widget<RichText>(find.descendant(
              of: box, matching: find.byType(RichText)));
          final tp = TextPainter(
              text: para.text,
              textScaler: para.textScaler,
              textDirection: TextDirection.ltr)
            ..layout(maxWidth: p.size.width);
          final origin = p.localToGlobal(Offset.zero);
          final t = tester.getRect(find.text('19:42'));
          for (final line in tp.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: text.length))) {
            expect(line.toRect().shift(origin).overlaps(t.deflate(0.5)), isFalse,
                reason: '$n words at $scale');
          }
          tp.dispose();
        }
      }
    });

    testWidgets('a failed answer: an opaque ground, the time at the right, a '
        'button a finger can hit', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChatBubble(
              text: 'no answer',
              isUser: false,
              isError: true,
              timestamp: '19:42',
              onRetry: () {}),
        ),
      ));
      final box = tester
          .widgetList<Container>(find.byType(Container))
          .firstWhere((c) => c.decoration is BoxDecoration);
      expect((box.decoration! as BoxDecoration).color!.a, 1);
      final button = find.ancestor(
          of: find.text('RETRY'), matching: find.byType(GestureDetector));
      expect(tester.getSize(button.first).height, greaterThanOrEqualTo(44));
      // As wide as its widest part (here the button), the time at that edge.
      expect(tester.getRect(find.text('19:42')).right,
          closeTo(tester.getRect(button.first).right, 2));
    });

    test('everything on a bubble is readable', () {
      for (final ink in [AppColors.textPrimary, AppColors.textDim]) {
        expect(_contrast(ink, ChatBubble.userFill), greaterThan(3.2));
        expect(_contrast(ink, AppColors.cardTop), greaterThan(4.5));
      }
      expect(_contrast(AppColors.textPrimary, ChatBubble.userFill),
          greaterThan(4.5));
    });

    testWidgets('no black ink is left on the dark user bubble', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ChatBubble(
            text: 'a **b** !!c!! ++d++',
            isUser: true,
            timestamp: '19:42',
            bulletItems: const ['one'],
            subText: 'more',
            mediaUrl: null,
          ),
        ),
      ));
      final inks = <Color>{};
      for (final t in tester.widgetList<RichText>(find.byType(RichText))) {
        t.text.visitChildren((s) {
          if (s.style?.color != null) inks.add(s.style!.color!);
          return true;
        });
      }
      expect(inks, isNotEmpty);
      for (final ink in inks) {
        expect(_contrast(ink, ChatBubble.userFill), greaterThan(3.2),
            reason: '$ink');
      }
    });
  });

  test('what stands on the picture is readable on its brightest spot',
      () async {
    final bytes = await File(CoachBackdrop.picture).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    final data = (await image.toByteData())!;
    Color at(int x, int y) {
      final i = (y * image.width + x) * 4;
      return Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1),
          data.getUint8(i + 2));
    }

    Color brightest(double fromY, double toY, [double fromX = 0, double toX = 1]) {
      var best = const Color(0xFF000000);
      for (var y = (fromY * image.height).round();
          y < (toY * image.height).round();
          y += 3) {
        for (var x = (fromX * image.width).round();
            x < (toX * image.width).round();
            x += 3) {
          final c = at(x, y);
          if (c.computeLuminance() > best.computeLuminance()) best = c;
        }
      }
      return best;
    }

    // Small things take a ground of their own.
    final ground = Color.alphaBlend(
        AppColors.bg.withValues(alpha: 0.8), brightest(0, 1));
    for (final ink in [AppColors.textDim, AppColors.accent]) {
      expect(_contrast(ink, ground), greaterThan(4.5), reason: '$ink');
    }
    // The header stands on the veil alone: at its foot the veil is thinnest.
    Color under(double fromX, double toX) => Color.alphaBlend(
        CoachBackdrop.veil.colors[1], brightest(0, 0.13, fromX, toX));
    expect(
        _contrast(
            Color.alphaBlend(AppColors.textPrimary.withValues(alpha: 0.9),
                under(0.15, 0.66)),
            under(0.15, 0.66)),
        greaterThan(4.5));
    expect(_contrast(AppColors.textPrimary, under(0.85, 1)), greaterThan(3),
        reason: 'the menu');
  });

  test('a day is named on the clock of the phone', () {
    final now = DateTime(2027, 1, 1, 0, 5);
    expect(chatDayLabel(DateTime(2027, 1, 1, 0, 1), now: now), 'Today');
    expect(chatDayLabel(DateTime(2026, 12, 31, 23, 59), now: now), 'Yesterday');
    expect(chatDayLabel(DateTime(2026, 12, 28, 9), now: now), 'Mon 28 Dec 2026');
    expect(
        chatDayLabel(DateTime(2027, 3, 1, 9), now: DateTime(2027, 3, 9)),
        'Mon 1 Mar');
    expect(chatDayLabel(now.toUtc(), now: now), 'Today');
  });

  group('a photo that is ready waits for its turn (c4a7e2)', () {
    const step = Duration(milliseconds: 1);
    test('sent after the reply, also when a new turn starts at once', () async {
      final answers = [true, true, false];
      var asked = 0;
      expect(
          await waitForCoachTurn(
              busy: () => answers[asked++], stillHere: () => true, step: step),
          CoachTurn.free);
      expect(asked, 3);
    });

    test('never sent when the screen or the account is gone', () async {
      var n = 0;
      expect(
          await waitForCoachTurn(
              busy: () => true,
              stillHere: () => n++ < 2,
              step: step,
              limit: const Duration(milliseconds: 20)),
          CoachTurn.gone);
      // Free, but on another account: gone wins.
      expect(
          await waitForCoachTurn(
              busy: () => false, stillHere: () => false, step: step),
          CoachTurn.gone);
    });

    test('a turn that never ends does not keep it for ever', () async {
      expect(
          await waitForCoachTurn(
              busy: () => true,
              stillHere: () => true,
              step: step,
              limit: const Duration(milliseconds: 5)),
          CoachTurn.tooLong);
    });

    // PRESENCE only: the picker, the compressor and Storage do not run here.
    test('nothing is awaited between that answer and the send', () {
      final src = File('lib/features/ai_coach/screens/ai_coach/media_picker.dart')
          .readAsStringSync();
      final wait = src.indexOf('await waitForCoachTurn(');
      final send = src.indexOf('.sendWithMedia(', wait);
      final clear = src.indexOf('_messageController.clear()', wait);
      expect(wait, greaterThan(0));
      expect(send, greaterThan(wait));
      expect(clear, greaterThan(send), reason: 'cleared once it is on its way');
      final between = src
          .substring(wait + 5, send)
          .split('\n')
          .where((l) => !l.trim().startsWith('//'))
          .join('\n');
      expect(between.contains('await '), isFalse);
    });
  });
}
