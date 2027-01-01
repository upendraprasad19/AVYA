// "Export My Data" did nothing in a browser and said nothing: there is no folder
// for a temporary file there. Now the file is handed over from memory, and a
// failure is said.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/services/share_user_data_export.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  final at = DateTime.utc(2031, 3, 4);
  const failed = 'Could not export your data. Please try again.';

  Future<BuildContext> page(WidgetTester tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox(key: Key('page')))));
    return tester.element(find.byKey(const Key('page')));
  }

  testWidgets('in a browser the file comes from memory', (tester) async {
    final context = await page(tester);
    final shared = <XFile>[];
    await shareUserDataExport(context,
        data: () => {'name': 'Asha', 'note': 'नमस्ते'},
        at: at,
        web: true,
        share: (file) async => shared.add(file));
    await tester.pump();
    expect(shared, hasLength(1));
    expect(shared.single.mimeType, 'application/json');
    // A file made in memory keeps its name in a browser only: read, not run.
    final src = File('lib/features/profile/services/share_user_data_export.dart')
        .readAsStringSync();
    expect(src, contains(r"final name = 'avya_export_${at.millisecondsSinceEpoch}.json';"));
    expect(src, contains("name: name, mimeType: 'application/json'"));
    final text = await tester.runAsync(
        () async => utf8.decode(await shared.single.readAsBytes()));
    expect(jsonDecode(text!), {'name': 'Asha', 'note': 'नमस्ते'});
    expect(find.text(failed), findsNothing);
  });

  testWidgets('on a phone the file is written, then shared', (tester) async {
    final context = await page(tester);
    final dir = Directory.systemTemp.createTempSync('export_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final texts = <String>[];
    await tester.runAsync(() => shareUserDataExport(context,
        data: () => {'name': 'Asha'},
        at: at,
        web: false,
        folder: () async => dir,
        share: (file) async => texts.add(File(file.path).readAsStringSync())));
    await tester.pump();
    expect(jsonDecode(texts.single), {'name': 'Asha'});
    expect(find.text(failed), findsNothing);
  });

  testWidgets('a share that fails is said', (tester) async {
    final context = await page(tester);
    await shareUserDataExport(context,
        data: () => const {}, at: at, web: true, share: (_) async => throw StateError('no'));
    await tester.pump();
    expect(find.text(failed), findsOneWidget);
  });

  testWidgets('a share that fails after its page is gone breaks nothing', (tester) async {
    final context = await page(tester);
    final share = Completer<void>();
    final done = shareUserDataExport(context,
        data: () => const {}, at: at, web: true, share: (_) => share.future);
    await tester.pumpWidget(const SizedBox());
    share.completeError(StateError('late'));
    await done;
    expect(tester.takeException(), isNull);
  });

  testWidgets('data that cannot be read is said too', (tester) async {
    final context = await page(tester);
    await shareUserDataExport(context,
        data: () => throw StateError('box closed'),
        at: at,
        web: true,
        share: (_) async => fail('nothing to share'));
    await tester.pump();
    expect(find.text(failed), findsOneWidget);
  });
}
