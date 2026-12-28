import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

/// How long writes are gathered before a provider is worked out again.
const Duration kBoxWritesGatheredFor = Duration(milliseconds: 250);

/// Has the provider of [ref] worked out anew after any write to [boxes],
/// whoever made it (a screen, a sheet, the coach, a sync, a restore). Call it
/// in `build`, behind the signed-out guard. Writes that follow each other, as a
/// restore makes them, count as one. Nobody looking: nothing is worked out.
void rebuildAfterWrites(Ref ref, List<Box> boxes) {
  Timer? soon;
  final listening = [
    for (final box in boxes)
      box.watch().listen((_) {
        soon ??= Timer(kBoxWritesGatheredFor, ref.invalidateSelf);
      }),
  ];
  ref.onDispose(() {
    soon?.cancel();
    for (final l in listening) {
      l.cancel();
    }
  });
}
