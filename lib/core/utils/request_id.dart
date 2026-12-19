// lib/core/utils/request_id.dart
//
// OI-428 (docs/plans/ai-gateway-retry-no-double-spend.md, 3.1): the id of ONE
// tap on a food, scan or cart AI call. It is minted once before the first send
// and goes in the body as `client_request_id` on every send of that tap, so the
// server can answer a re-send from the first run instead of spending a second
// daily unit.
//
// The server (`supabase/functions/_shared/request_replay.ts`) accepts exactly
// this shape and treats anything else as "no id" (today's behaviour), so the
// format below is pinned by `test/core/request_id_test.dart`: a 19-character
// mutant would be silently ignored by the server and nothing else would notice.
import 'dart:math';

/// The only shape the server accepts: `req_` plus 20 lowercase hex digits.
final RegExp kClientRequestIdPattern = RegExp(r'^req_[0-9a-f]{20}$');

final Random _secureRandom = Random.secure();

/// A new request id. [random] is injectable for tests; the default is
/// `Random.secure()`.
String newRequestId({Random? random}) {
  final r = random ?? _secureRandom;
  final buffer = StringBuffer('req_');
  for (var i = 0; i < 20; i++) {
    buffer.write(r.nextInt(16).toRadixString(16));
  }
  return buffer.toString();
}
