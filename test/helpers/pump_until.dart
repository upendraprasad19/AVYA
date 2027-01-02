import 'package:flutter_test/flutter_test.dart';

/// Real time for a save's disk writes, then the frames that follow, until [done]:
/// the writes take as long as they take, and a fixed wait (150 ms) is too short
/// on a busy machine. Fails with [what] after 30 s.
Future<void> pumpUntil(WidgetTester tester, bool Function() done,
    {required String what}) async {
  for (var i = 0; !done(); i++) {
    if (i == 600) fail('$what never finished');
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50)); // the sheet closes
  }
  await tester.pumpAndSettle();
}
