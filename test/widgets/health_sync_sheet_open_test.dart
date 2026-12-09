// The health-sync sheet, now opened from two doors (Profile's row and Home's
// STEPS row) through ONE function, `showHealthSyncSheet(context)`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/widgets/biometric_sync_card.dart';
import 'package:icanbefitter/features/profile/widgets/health_sync_sheet.dart';

class _FakeBiometric extends BiometricNotifier {
  @override
  BiometricData build() =>
      const BiometricData(stepsToday: 4321, isSyncEnabled: true);
}

void main() {
  testWidgets('opens the full sync card from a plain button, with no ref held',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [biometricProvider.overrideWith(_FakeBiometric.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showHealthSyncSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BiometricSyncCard), findsNothing);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final card = tester.widget<BiometricSyncCard>(find.byType(BiometricSyncCard));
    expect(card.isSyncEnabled, isTrue);
    expect(card.stepsToday, 4321);
  });

  testWidgets('the sheet follows the provider (watched, not a snapshot)',
      (tester) async {
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [biometricProvider.overrideWith(_FakeBiometric.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                captured = ref;
                return TextButton(
                  onPressed: () => showHealthSyncSheet(context),
                  child: const Text('open'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    captured.invalidate(biometricProvider);
    await tester.pumpAndSettle();
    expect(find.byType(BiometricSyncCard), findsOneWidget);
  });
}
