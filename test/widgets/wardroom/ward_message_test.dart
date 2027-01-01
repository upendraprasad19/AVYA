// wardMessage: what the person sees, and that it always leaves.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/theme/app_theme.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../../helpers/large_text.dart';

Future<ScaffoldMessengerState> _open(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark, home: const Scaffold(body: SizedBox.expand())));
  return tester.state(find.byType(ScaffoldMessenger));
}

Color? _paint(WidgetTester tester) => tester
    .widget<Material>(find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first)
    .color;

void main() {
  testWidgets('each tone has its background, plain the theme\'s', (tester) async {
    final messenger = await _open(tester);
    for (final (tone, color) in [
      (WardMessageTone.plain, AppColors.card),
      (WardMessageTone.ok, AppColors.ok),
      (WardMessageTone.bad, AppColors.bad),
    ]) {
      messenger.showSnackBar(wardMessage('x', tone: tone));
      await tester.pumpAndSettle();
      expect(_paint(tester), color, reason: '$tone');
      messenger.removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the words have the theme\'s style', (tester) async {
    final messenger = await _open(tester);
    messenger.showSnackBar(wardMessage('Saved.'));
    await tester.pumpAndSettle();
    final style = DefaultTextStyle.of(tester.element(find.text('Saved.'))).style;
    expect(style.fontSize, 12);
    expect(style.color, AppColors.textPrimary);
  });

  testWidgets('it leaves after its time, with UNDO too, and UNDO runs once',
      (tester) async {
    final messenger = await _open(tester);
    var undone = 0;
    SnackBar bar() => wardMessage('Deleted.',
        duration: const Duration(seconds: 5),
        action: SnackBarAction(label: 'UNDO', onPressed: () => undone++));
    messenger.showSnackBar(bar());
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Deleted.'), findsNothing);

    messenger.showSnackBar(bar());
    await tester.pumpAndSettle();
    await tester.tap(find.text('UNDO'));
    await tester.tap(find.text('UNDO'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Deleted.'), findsNothing);
  });

  testWidgets('the action can be read on every background', (tester) async {
    final messenger = await _open(tester);
    for (final (tone, color) in [
      (WardMessageTone.plain, AppColors.accent),
      (WardMessageTone.ok, AppColors.textPrimary),
      (WardMessageTone.bad, AppColors.textPrimary),
    ]) {
      messenger.showSnackBar(wardMessage('x',
          tone: tone,
          action: SnackBarAction(key: const Key('a'), label: 'RETRY', onPressed: () {})));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('a')), findsOneWidget);
      expect(DefaultTextStyle.of(tester.element(find.text('RETRY'))).style.color,
          color, reason: '$tone');
      messenger.removeCurrentSnackBar();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a second one waits for the first', (tester) async {
    final messenger = await _open(tester);
    var seen = 0;
    messenger.showSnackBar(wardMessage('one'));
    messenger.showSnackBar(wardMessage('two', onVisible: () => seen++));
    await tester.pumpAndSettle();
    expect(find.text('two'), findsNothing);
    expect(seen, 0);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('two'), findsOneWidget);
    expect(seen, 1);
  });

  testWidgets('floating stands off the edge, the other one does not',
      (tester) async {
    final messenger = await _open(tester);
    double left() => tester
        .getRect(find
            .descendant(
                of: find.byType(SnackBar), matching: find.byType(Material))
            .first)
        .left;
    messenger.showSnackBar(wardMessage('x'));
    await tester.pumpAndSettle();
    expect(left(), 0);
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(wardMessage('x', floating: true));
    await tester.pumpAndSettle();
    expect(left(), greaterThan(0));
  });

  testWidgets('a long Hindi message at large text fits a small phone',
      (tester) async {
    useLargeTextPhone(tester, textScale: 2);
    final reports = await collectOverflows(() async {
      final messenger = await _open(tester);
      messenger.showSnackBar(wardMessage(
          'आपका वज़न सेव नहीं हो सका, कृपया इंटरनेट देखकर फिर से कोशिश करें। ' * 2,
          action: SnackBarAction(label: 'RETRY', onPressed: () {})));
      await tester.pumpAndSettle();
    });
    expect(reports, isEmpty, reason: reports.join('\n'));
    expect(find.text('RETRY'), findsOneWidget);
  });
}
