// OI-713: what the screens do after a weigh-in from the phone's health app.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/target_impact_copy.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_surface_invalidation.dart';
import 'package:icanbefitter/features/profile/services/imported_weigh_in_shown.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart';

void main() {
  testWidgets('the screens: the charts and the profile are read again, moved targets are said', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    final read = <ProviderOrFamily>[];
    showImportedWeighIn(read.add, null, context: context);
    await tester.pump();
    expect(read, containsAll([weightHistoryProvider, todayWeightLoggedProvider, ...profileDerivedSurfaceProviders]));
    expect(find.byType(SnackBar), findsNothing);

    showImportedWeighIn(read.add, const WeighInRefresh(caloriesFrom: 2000, proteinFrom: 150), context: context);
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing, reason: 'targets that stay are not called updated');

    showImportedWeighIn(
        read.add,
        const WeighInRefresh(
            targetsMoved: true, caloriesFrom: 2000, caloriesTo: 1900, proteinFrom: 150, proteinTo: 144),
        context: context);
    await tester.pump();
    expect(
        find.text(TargetImpactCopy.importedWeighInSnackbar(
            caloriesFrom: 2000, caloriesTo: 1900, proteinFrom: 150, proteinTo: 144)),
        findsOneWidget);
    expect(find.textContaining('1,900 kcal, 144 g protein (was 2,000 kcal, 150 g)'), findsOneWidget);
  });
}
