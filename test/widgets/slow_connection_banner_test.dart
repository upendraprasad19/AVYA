// Scale phase 2a: "Slow connection" shows only while background work waits for a struggling server, and never in the
// place of the queued and paused states.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/shared/providers/sync_state_provider.dart';
import 'package:icanbefitter/shared/widgets/sync_banner.dart';

class _Fixed extends SyncStateNotifier {
  _Fixed(this._s);
  final SyncState _s;
  @override
  SyncState build() => _s;
}

void main() {
  const words = 'Slow connection. Your data is safe.';
  tearDown(() => RequestGate.current = null);

  Future<void> pump(WidgetTester t, SyncState s) => t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [syncStateProvider.overrideWith(() => _Fixed(s))],
        child: const MaterialApp(home: Scaffold(body: Column(children: [SyncBanner()]))),
      ));

  testWidgets('comes and goes with the wait, and takes no room otherwise', (t) async {
    t.view
      ..physicalSize = const Size(320, 600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final gate = RequestGate.current = RequestGate(http.Client());
    await pump(t, const SyncIdle());
    expect(find.text(words), findsNothing);
    expect(t.getSize(find.byType(SyncBanner)).height, 0);
    gate.slowAndWaiting.value = true;
    await t.pump();
    expect(find.text(words), findsOneWidget);
    expect(t.takeException(), isNull);
    expect(t.widget<Semantics>(find.ancestor(of: find.text(words), matching: find.byType(Semantics)).first).properties.liveRegion,
        isTrue);
    gate.slowAndWaiting.value = false;
    await t.pump();
    expect(find.text(words), findsNothing);
  });

  testWidgets('a push that is owed says so instead', (t) async {
    RequestGate.current = RequestGate(http.Client())..slowAndWaiting.value = true;
    for (final s in [const SyncPaused(), const SyncQueued(2)]) {
      await pump(t, s);
      expect(find.text(words), findsNothing);
    }
  });

  testWidgets('no gate, no banner', (t) async {
    await pump(t, const SyncIdle());
    expect(t.getSize(find.byType(SyncBanner)).height, 0);
  });
}
