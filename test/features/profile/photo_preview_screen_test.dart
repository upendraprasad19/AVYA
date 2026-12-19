import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/widgets/photo_preview_screen.dart';

Widget _host(Future<bool> Function() onDelete) => MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
            builder: (_) => PhotoPreviewScreen(
                imageUrl: 'http://invalid.test/x.png',
                title: 'T',
                onDelete: onDelete),
          )),
          child: const Text('open'),
        ),
      ),
    );

void main() {
  testWidgets('delete button closes the preview when the photo is gone',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(_host(() async {
      calls++;
      return true;
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('photo_preview_delete')), findsOneWidget);
    await tester.tap(find.byKey(const Key('photo_preview_delete')));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(PhotoPreviewScreen), findsNothing);
  });

  testWidgets('a failed or cancelled delete keeps the preview open',
      (tester) async {
    await tester.pumpWidget(_host(() async => false));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photo_preview_delete')));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoPreviewScreen), findsOneWidget);
  });

  testWidgets('a second tap while the delete runs does not start another',
      (tester) async {
    var calls = 0;
    final gate = Completer<bool>();
    await tester.pumpWidget(_host(() {
      calls++;
      return gate.future;
    }));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photo_preview_delete')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('photo_preview_delete')),
        warnIfMissed: false);
    await tester.pump();
    expect(calls, 1);
    gate.complete(false);
    await tester.pumpAndSettle();
  });

  // PRESENCE pins for the two tile wirings (the screens need Hive + a live
  // repository, so the tap is pinned in source; the preview itself is behavioral
  // above).
  for (final f in const [
    'lib/features/profile/screens/progress_photos_screen.dart',
    'lib/features/profile/screens/saved_coach_photos_screen.dart',
  ]) {
    test('$f: a tap opens the preview, null url is not tappable, delete is the '
        'screen\'s own _delete', () {
      final src = File(f).readAsStringSync();
      expect(src.contains('onTap: url == null'), isTrue);
      expect(src.contains('PhotoPreviewScreen('), isTrue);
      expect(RegExp(r'onDelete: \(\) => _delete\(').hasMatch(src), isTrue);
      expect(src.contains('onLongPress: () => _delete('), isTrue,
          reason: 'long-press stays as the shortcut');
    });
  }
}
