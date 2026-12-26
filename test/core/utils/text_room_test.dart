// OI-715: `textRoomIsTight` and `smallTextScale`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/text_room.dart';

class _Uneven extends TextScaler {
  const _Uneven();

  /// 10 -> 20, 100 -> 130: small text grows more than big text, as newer
  /// Android versions do.
  @override
  double scale(double fontSize) => fontSize <= 10 ? fontSize * 2 : fontSize * 1.3;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => 1.3;
}

Future<T> _read<T>(
  WidgetTester tester, {
  required double width,
  required TextScaler scaler,
  required T Function(BuildContext) read,
}) async {
  late T out;
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: Size(width, 800), textScaler: scaler),
    child: Builder(builder: (context) {
      out = read(context);
      return const SizedBox();
    }),
  ));
  return out;
}

void main() {
  testWidgets('360 wide: not tight at 1.0 and 1.3, tight at 1.4', (tester) async {
    for (final (scale, tight) in [(1.0, false), (1.3, false), (1.4, true)]) {
      expect(
        await _read(tester,
            width: 360,
            scaler: TextScaler.linear(scale),
            read: textRoomIsTight),
        tight,
        reason: 'scale $scale at 360',
      );
    }
  });

  testWidgets('320 wide: not tight at 1.0 and 1.15, tight at 1.3', (tester) async {
    for (final (scale, tight) in [(1.0, false), (1.15, false), (1.3, true)]) {
      expect(
        await _read(tester,
            width: 320,
            scaler: TextScaler.linear(scale),
            read: textRoomIsTight),
        tight,
        reason: 'scale $scale at 320',
      );
    }
  });

  testWidgets('a row that needs more says so: 360 points are tight at 359 and '
      'not at 360', (tester) async {
    bool read(BuildContext context) => textRoomIsTight(context, needs: 360);
    for (final (width, tight) in [(320.0, true), (359.0, true), (360.0, false)]) {
      expect(
        await _read(tester,
            width: width, scaler: TextScaler.noScaling, read: read),
        tight,
        reason: '$width wide',
      );
    }
  });

  testWidgets('smallTextScale asks for a SMALL size: 10 -> 20 gives 2, though '
      '100 -> 130', (tester) async {
    const scaler = _Uneven();
    expect(scaler.scale(10), 20);
    expect(scaler.scale(100), 130);
    expect(
      await _read(tester, width: 360, scaler: scaler, read: smallTextScale),
      2,
    );
    expect(
      await _read(tester,
          width: 360, scaler: TextScaler.noScaling, read: smallTextScale),
      1,
    );
  });
}
