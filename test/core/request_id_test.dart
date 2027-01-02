// test/core/request_id_test.dart
//
// OI-428 (docs/plans/ai-gateway-retry-no-double-spend.md, 3.1). The server
// accepts ONLY `^req_[0-9a-f]{20}$` and reads anything else as "no id" (today's
// behaviour), so a wrong-shaped id is silently ignored and nothing else notices:
// the shape is pinned here, over many draws, with a 19-character mutant red.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/request_id.dart';

void main() {
  test('every id has the shape the server accepts (2000 draws)', () {
    for (var i = 0; i < 2000; i++) {
      final id = newRequestId();
      expect(kClientRequestIdPattern.hasMatch(id), isTrue, reason: id);
      expect(id.length, 24);
    }
  });

  test('the pattern itself rejects a short, long, upper-case or foreign id', () {
    for (final bad in [
      'req_0123456789abcdef012', // 19 hex
      'req_0123456789abcdef01234', // 21 hex
      'req_0123456789ABCDEF0123', // upper case
      'rid_0123456789abcdef0123',
      'req_0123456789abcdef012g',
      ' req_0123456789abcdef0123',
    ]) {
      expect(kClientRequestIdPattern.hasMatch(bad), isFalse, reason: bad);
    }
  });

  test('a seeded Random gives a fixed id; two taps give two ids', () {
    expect(newRequestId(random: Random(7)), newRequestId(random: Random(7)));
    expect(newRequestId(), isNot(newRequestId()));
  });
}
