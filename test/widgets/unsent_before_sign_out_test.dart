// Plan docs/plans/scale2b-delayed-push.md 2.3 (founder, 2026-12-23): a sign-out empties the phone, so unsent changes are
// sent first, and if that fails the user decides.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/sign_out_copy.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/auth/services/unsent_before_sign_out.dart';

class _Sync implements SyncService {
  _Sync({required this.unsent});
  bool unsent;
  final flush = Completer<bool>();
  int stayed = 0;
  int flushes = 0;
  @override
  bool get hasUnsentPushes => unsent;
  @override
  Future<bool> flushForSignOut({Duration limit = const Duration(seconds: 10)}) {
    flushes++;
    return flush.future;
  }

  @override
  void stayedSignedIn() => stayed++;
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('$i');
}

void main() {
  Future<List<bool>> open(WidgetTester t, _Sync sync, {double scale = 1}) async {
    t.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final answers = <bool>[];
    await t.pumpWidget(MaterialApp(
      builder: (_, child) => MediaQuery(
          data: MediaQueryData(size: const Size(320, 640), textScaler: TextScaler.linear(scale)), child: child!),
      home: Builder(
          builder: (context) => TextButton(
              onPressed: () async => answers.add(await confirmUnsentBeforeSignOut(context, sync: sync)),
              child: const Text('go'))),
    ));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    return answers;
  }

  testWidgets('nothing unsent: no question, no wait', (t) async {
    final sync = _Sync(unsent: false);
    expect(await open(t, sync), [true]);
    expect(sync.flushes, 0);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a sign-out that already runs is not asked about again', (t) async {
    AuthNotifier.signOutInProgress = true;
    addTearDown(() => AuthNotifier.signOutInProgress = false);
    final sync = _Sync(unsent: true);
    expect(await open(t, sync), [true]);
    expect([sync.flushes, sync.stayed], [0, 0]);
  });

  testWidgets('sent in time: it only says that it saves', (t) async {
    final sync = _Sync(unsent: true);
    final answers = await open(t, sync);
    expect(find.text(SignOutCopy.savingFirst), findsOneWidget);
    await t.tapAt(const Offset(5, 5)); // not dismissible
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text(SignOutCopy.savingFirst), findsOneWidget);
    sync.flush.complete(true);
    await t.pumpAndSettle();
    expect(answers, [true]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(sync.stayed, 0);
  });

  for (final (name, tap, goes) in [
    ('stay', () => find.text(SignOutCopy.stay), false),
    ('leave', () => find.text(SignOutCopy.leaveAnyway.toUpperCase()), true),
    ('a tap beside it', null, false),
  ]) {
    testWidgets('not sent, $name', (t) async {
      final sync = _Sync(unsent: true);
      final answers = await open(t, sync, scale: 1.5);
      sync.flush.complete(false);
      await t.pumpAndSettle();
      expect(find.text(SignOutCopy.savingFirst), findsNothing);
      expect(find.text(SignOutCopy.unsentQuestion), findsOneWidget);
      expect(t.takeException(), isNull);
      tap == null ? await t.tapAt(const Offset(5, 5)) : await t.tap(tap());
      await t.pumpAndSettle();
      expect(answers, [goes]);
      expect(sync.stayed, goes ? 0 : 1);
    });
  }
}
