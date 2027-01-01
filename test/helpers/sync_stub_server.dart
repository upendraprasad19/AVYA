// A local stand-in for PostgREST + Edge Functions, for tests that drive the
// real SyncService (day-swapper + sync-load plan D6). Verified 2026-09-26: a
// real SupabaseClient pointed at a local HttpServer records every upsert,
// select, delete, rpc and functions call with its query and body inside
// `flutter test`, provided HttpOverrides.global is cleared (flutter_test
// installs an HttpClient that answers 400 to everything).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class StubRequest {
  StubRequest(this.method, this.path, this.query, this.headers, this.body,
      [Map<String, List<String>>? queryAll])
      : queryAll = queryAll ??
            {
              for (final e in query.entries) e.key: [e.value],
            };

  final String method;
  final String path;

  /// Each parameter's LAST value (`Uri.queryParameters`): a column filtered
  /// twice (`gte` and `lte` on one column) collapses here; use [queryAll].
  final Map<String, String> query;

  /// Every value of every parameter (`Uri.queryParametersAll`), so a range on
  /// one column keeps both bounds (OI-505 push tests).
  final Map<String, List<String>> queryAll;
  final Map<String, String> headers;

  /// Decoded JSON body (a Map or a List), the raw string if it is not JSON,
  /// or null when empty.
  final Object? body;

  /// The PostgREST table, or null for rpc / functions / anything else.
  String? get table {
    if (!path.startsWith('/rest/v1/') || path.startsWith('/rest/v1/rpc/')) {
      return null;
    }
    return path.substring('/rest/v1/'.length);
  }

  bool get isWrite => table != null && method != 'GET';

  /// The rpc function name for a `/rest/v1/rpc/<name>` path, else null.
  String? get rpcName {
    const prefix = '/rest/v1/rpc/';
    return path.startsWith(prefix) ? path.substring(prefix.length) : null;
  }

  /// The Edge Function name for a `/functions/v1/<name>` path, else null.
  String? get functionName {
    const prefix = '/functions/v1/';
    return path.startsWith(prefix) ? path.substring(prefix.length) : null;
  }

  /// The row maps in a write body (an upsert may send one map or a list).
  List<Map<String, dynamic>> get rows {
    final b = body;
    if (b is Map) return [Map<String, dynamic>.from(b)];
    if (b is List) {
      return [for (final r in b) if (r is Map) Map<String, dynamic>.from(r)];
    }
    return const [];
  }
}

/// A canned answer for an rpc function (C2, diagnose a3c8f1). [dropConnection]
/// closes the socket without a response, which the client surfaces as a
/// transport error.
class StubRpcReply {
  const StubRpcReply(this.status, this.body, {this.dropConnection = false});
  final int status;
  final Object? body;
  final bool dropConnection;
}

/// A canned answer for a table's GETs (status + body). A String body is sent
/// verbatim (a Cloudflare-style plain-text 521); anything else is JSON-encoded.
class StubReadReply {
  const StubReadReply(this.status, this.body);
  final int status;
  final Object? body;
}

/// A held write (OI-538 4e-i-b1, plan B1.6 / fold L5; a paged GET too since
/// OI-579): the FIRST request that
/// matches [method], [table] and [predicate] waits until [release] is called.
/// One-shot: later matches pass through. [arrived] completes when the matched
/// request is being held.
class StubHold {
  StubHold(this.method, this.table, this.predicate);
  final String method;
  final String table;
  final bool Function(StubRequest) predicate;
  final Completer<void> _release = Completer<void>();
  final Completer<StubRequest> _arrived = Completer<StubRequest>();
  bool _matched = false;

  /// Whether a request matched (and is, or was, held).
  bool get matched => _matched;

  /// Completes with the held request once it arrives; a request that never
  /// comes fails the wait after 20 s instead of hanging the test.
  Future<StubRequest> get arrived =>
      _arrived.future.timeout(const Duration(seconds: 20));

  /// Lets the held request go on. Idempotent.
  void release() {
    if (!_release.isCompleted) _release.complete();
  }
}

/// One APPLIED upsert (plan B1.6 "apply order", fold L7): appended only when a
/// POST write is answered 2xx by the default or the `return=representation`
/// branch, in the order the answers are decided (after any hold), so a held
/// write released later is logged later.
class StubApplied {
  StubApplied(this.seq, this.table, this.onConflict, this.rows);
  final int seq;
  final String table;

  /// The `on_conflict` columns of the request's query (empty when absent).
  final List<String> onConflict;
  final List<Map<String, dynamic>> rows;
}

/// Filtering is NOT applied here unless the table is registered in
/// [SyncStubServer.pagedTables]: a GET answers whatever its table's
/// `getResponders` closure returns, whatever the `select=` / `eq.` query.
/// A test whose assertion depends on filtering must filter inside its
/// responder (it gets the full `StubRequest`, `query` included), or it
/// passes vacuously (plan-review round 2, slice A F2) -- or register the table
/// in [SyncStubServer.pagedTables], which models PostgREST's filters, order,
/// offset/limit and 1000-row response clamp for real (addendum A, Slice B2).
class SyncStubServer {
  HttpServer? _server;
  final List<StubRequest> requests = [];

  /// Day-swapper + sync-load Task 17 (diagnose a9d3f6). Set the instant
  /// [stop] is called, BEFORE the actual close -- narrows the dropped-
  /// connection catch in [_handle] to genuinely in-progress shutdowns only,
  /// so it can never mask a real client/network fault during ordinary test
  /// execution (only during the deliberate window this class itself opens).
  bool _stopping = false;

  /// Writes to these tables answer 500, so a push throws PostgrestException.
  final Set<String> failWritesTo = {};

  /// Optional per-table 500 body for [failWritesTo] -- lets a test make the
  /// failure carry a real Postgres `details` shape (e.g. `Failing row
  /// contains (...)`) instead of the fixed `stub failure` body. Hermes h6F2.
  final Map<String, Map<String, Object?>> failBodies = {};

  /// Per-table CONDITIONAL write failure: return a Postgres error body to
  /// fail this request with 409, or null to let it succeed. Checked before
  /// [failWritesTo]. Lets a test model state the cloud holds, e.g. a
  /// 23503 FK violation until the parent row is written again.
  final Map<String, Map<String, Object?>? Function(StubRequest)> writeFailers =
      {};

  /// Per-table AWAITED hook run before any write to that table is answered
  /// (OI-532): lets a test land real async app work (a day swap, a push)
  /// while the app's write request is in flight, deterministically.
  final Map<String, Future<void> Function(StubRequest)> beforeWrite = {};

  /// Per-function rpc answers, keyed by function name (`update_user_progress_snapshot`).
  /// An rpc without an entry keeps the historical default: 200 with body
  /// `null`. The closure sees the request, so a test can answer by body.
  final Map<String, FutureOr<StubRpcReply> Function(StubRequest)> rpcResponders =
      {};

  /// Per-function Edge Function answers, keyed by function name
  /// (`log-client-error`), awaited so a test can act while the call is in
  /// flight (OI-559). A function without an entry keeps the historical
  /// default: 200 with body `{}`.
  final Map<String, FutureOr<StubRpcReply> Function(StubRequest)>
      functionResponders = {};

  /// Write answers per table (L1a-2 U4): a closure that returns the JSON a
  /// PostgREST write would answer with (a list of rows for a filtered UPDATE
  /// with `Prefer: return=representation`), or null to keep the default. The
  /// closure sees the whole request (query filters, body), so a test can model
  /// state the cloud holds. Checked after [writeFailers] / [failWritesTo].
  final Map<String, Object? Function(StubRequest)> writeResponders = {};

  /// The answer to `POST /auth/v1/token` (a token refresh), or null to keep the
  /// default, which no real client accepts (9b4e27).
  Object? Function(StubRequest)? authTokenResponder;

  /// GET responders per table; a table without one answers `[]`.
  final Map<String, Object? Function(StubRequest)> getResponders = {};

  /// Tables answered with REAL PostgREST read semantics (addendum A, Slice
  /// B2): the `eq.` / `gt.` / `gte.` / `lt.` / `lte.` filters, the `order=` list
  /// (`col.desc.nullslast`, comma-joined, as the Dart client writes it),
  /// `offset` / `limit`, and a response clamp of [dbMaxRows] rows answered with
  /// an HTTP 200 (production's `db-max-rows`). Any other filter operator, or an
  /// `order` term that is not a column of the rows, is answered 400 / 42703 and
  /// recorded in [pagedErrors], so a request shape this stub does not model can
  /// never pass vacuously. A table not listed
  /// here keeps the [getResponders] behaviour byte for byte. Checked after
  /// [readReplies] and before [getResponders].
  final Map<String, List<Map<String, dynamic>>> pagedTables = {};

  /// The server's response clamp for [pagedTables] (production: 1000, measured
  /// 2026-10-06). A test lowers it to model a smaller cap.
  int dbMaxRows = 1000;

  /// When true, rows that tie on EVERY `order=` column come back in the
  /// opposite order on alternate [pagedTables] requests: the adversarial model
  /// of Postgres returning ties in an unstable order across separate queries.
  /// A read whose order ends in a unique column has no ties, so this changes
  /// nothing for it; a read ordered by a non-unique column skips and
  /// duplicates rows across a page seam.
  bool reshuffleTies = false;

  /// The row ids (`id` where a row has one, else its `date`) each [pagedTables]
  /// GET answered with, in answer order, keyed by table: one inner list per
  /// request. Lets a test assert, on the wire, that no row was skipped or
  /// served twice across pages.
  final Map<String, List<List<Object?>>> pagedServed = {};

  /// Messages of every [pagedTables] request this stub could not model (an
  /// unknown filter operator, or an order / filter column the seeded rows lack).
  /// Each is answered 400 / 42703 (what PostgREST answers for an undefined
  /// column) AND recorded here, so a test can assert none happened instead of
  /// a swallowed 400 passing for an empty restore.
  final List<String> pagedErrors = [];

  int _pagedRequestCount = 0;

  /// A table listed here answers EVERY GET with the given status + body (an
  /// outage / auth-rejection simulation). Checked before [getResponders]. Note
  /// the SDK retries a GET answered 503/520 three more times unless the query
  /// opts out — use 500/504 for a "one failing request" assertion.
  final Map<String, StubReadReply> readReplies = {};

  /// Holds registered by [hold], checked in order after [beforeWrite].
  final List<StubHold> holds = [];

  /// Applied upserts in apply order (see [StubApplied]).
  final List<StubApplied> applied = [];
  int _appliedSeq = 0;

  /// Registers a one-shot hold on the first [method] write to [table] whose
  /// request passes [where] (default: any).
  StubHold hold(String table,
      {String method = 'POST', bool Function(StubRequest)? where}) {
    final h = StubHold(method, table, where ?? (_) => true);
    holds.add(h);
    return h;
  }

  /// Releases every hold (teardown).
  void releaseAllHolds() {
    for (final h in holds) {
      h.release();
    }
  }

  /// The last applied row of [table] whose `on_conflict` columns equal
  /// [naturalKey]'s values (every key of [naturalKey] must be one of the
  /// request's `on_conflict` columns), or null.
  Map<String, dynamic>? finalUpsertRow(
      String table, Map<String, Object?> naturalKey) {
    for (final a in applied.reversed) {
      if (a.table != table) continue;
      if (!naturalKey.keys.every(a.onConflict.contains)) continue;
      for (final row in a.rows.reversed) {
        if (naturalKey.entries.every((e) => row[e.key] == e.value)) return row;
      }
    }
    return null;
  }

  void _logApplied(StubRequest r) {
    if (r.method != 'POST') return;
    final oc = r.query['on_conflict'];
    applied.add(StubApplied(
        _appliedSeq++,
        r.table!,
        oc == null || oc.isEmpty
            ? const []
            : [for (final c in oc.split(',')) c.trim()],
        r.rows));
  }

  Future<void> start() async {
    HttpOverrides.global = null;
    // A harness reuses one server object across a file's tests.
    releaseAllHolds();
    holds.clear();
    applied.clear();
    _appliedSeq = 0;
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = s;
    s.listen(_handle);
  }

  String get url => 'http://127.0.0.1:${_server!.port}';

  SupabaseClient client() => SupabaseClient(url, 'stub-anon-key');

  Future<void> stop() async {
    _stopping = true;
    try {
      await _server?.close(force: true);
    } catch (_) {
      // Teardown must never throw (CLAUDE.md §4.9) — a failing close here
      // must not stop the harness's other cleanup steps from running.
    } finally {
      _server = null;
    }
  }

  void clear() => requests.clear();

  List<StubRequest> writesTo(String table) =>
      requests.where((r) => r.isWrite && r.table == table).toList();

  static const _reservedParams = {
    'select',
    'order',
    'limit',
    'offset',
    'columns',
    'on_conflict',
  };

  List<Map<String, dynamic>> _pagedAnswer(StubRequest r) {
    final table = r.table!;
    final request = _pagedRequestCount++;
    final rows = <Map<String, dynamic>>[
      for (final row in pagedTables[table]!)
        if (_passesFilters(row, r.queryAll)) row,
    ];
    final terms = _orderTerms(r.query['order']);
    var ordered = rows;
    if (terms.isNotEmpty) {
      // Dart's List.sort is not guaranteed stable: break ties by input index.
      final indexed = [for (var i = 0; i < rows.length; i++) (i, rows[i])]
        ..sort((a, b) {
          final c = _compareRows(a.$2, b.$2, terms);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      ordered = [for (final e in indexed) e.$2];
      if (reshuffleTies && request.isOdd) {
        final out = <Map<String, dynamic>>[];
        var runStart = 0;
        for (var i = 1; i <= ordered.length; i++) {
          if (i == ordered.length ||
              _compareRows(ordered[i - 1], ordered[i], terms) != 0) {
            out.addAll(ordered.sublist(runStart, i).reversed);
            runStart = i;
          }
        }
        ordered = out;
      }
    }
    final offset = int.tryParse(r.query['offset'] ?? '') ?? 0;
    final asked = int.tryParse(r.query['limit'] ?? '') ?? ordered.length;
    final take = asked < dbMaxRows ? asked : dbMaxRows;
    final end = (offset + take) < ordered.length ? offset + take : ordered.length;
    final page = offset >= ordered.length
        ? <Map<String, dynamic>>[]
        : ordered.sublist(offset, end);
    (pagedServed[table] ??= []).add([
      for (final row in page) row.containsKey('id') ? row['id'] : row['date'],
    ]);
    // Only what was asked for comes back (OI-755): a reader of a column it did
    // not select finds nothing, as in production. `*`, an embed or a cast in
    // the list: the whole row.
    final columns = (r.query['select'] ?? '*').split(',').toSet();
    if (!columns.every(RegExp(r'^\w+$').hasMatch)) return page;
    return [
      for (final row in page)
        {
          for (final e in row.entries)
            if (columns.contains(e.key)) e.key: e.value,
        },
    ];
  }

  bool _passesFilters(
      Map<String, dynamic> row, Map<String, List<String>> query) {
    for (final e in query.entries) {
      if (_reservedParams.contains(e.key)) continue;
      for (final value in e.value) {
        final dot = value.indexOf('.');
        if (dot < 0) {
          throw StateError('paged stub: unmodelled filter ${e.key}=$value');
        }
        final op = value.substring(0, dot);
        final operand = value.substring(dot + 1);
        if (!row.containsKey(e.key)) {
          throw StateError('paged stub: filter column ${e.key} is not a column '
              'of the seeded rows');
        }
        if (op == 'is') {
          // `is.null` (OI-505): the only `is` operand a test uses.
          if (operand != 'null') {
            throw StateError('paged stub: unmodelled is.$operand on ${e.key}');
          }
          if (row[e.key] != null) return false;
          continue;
        }
        if (op == 'in') {
          // `in.(a,b,c)` (OI-530 Landing B catch-up read): membership as text;
          // the Dart client double-quotes each value (`in.("2026-11-09")`),
          // so surrounding quotes are stripped before the comparison.
          if (!operand.startsWith('(') || !operand.endsWith(')')) {
            throw StateError('paged stub: malformed in.$operand on ${e.key}');
          }
          final members = operand
              .substring(1, operand.length - 1)
              .split(',')
              .map((v) => v.startsWith('"') && v.endsWith('"') && v.length >= 2
                  ? v.substring(1, v.length - 1)
                  : v)
              .toSet();
          if (!members.contains(row[e.key]?.toString())) return false;
          continue;
        }
        if (op == 'like') {
          // `like.` (OI-755): `%` stands for any text, `_` for one character, a
          // backslash takes the next sign as it is. PostgREST first turns every
          // `*` into `%`, one behind a backslash too.
          final pattern = operand.replaceAll('*', '%');
          final re = StringBuffer('^');
          for (var i = 0; i < pattern.length; i++) {
            final ch = pattern[i];
            if (ch == r'\' && i + 1 < pattern.length) {
              re.write(RegExp.escape(pattern[++i]));
            } else {
              re.write(switch (ch) {
                '%' => '.*',
                '_' => '.',
                _ => RegExp.escape(ch),
              });
            }
          }
          if (!RegExp('$re\$', dotAll: true)
              .hasMatch(row[e.key]?.toString() ?? '')) {
            return false;
          }
          continue;
        }
        final c = _compareValue(row[e.key], operand);
        final ok = switch (op) {
          'eq' => c == 0,
          'gt' => c > 0,
          'gte' => c >= 0,
          'lt' => c < 0,
          'lte' => c <= 0,
          _ => throw StateError(
              'paged stub: unmodelled operator $op on ${e.key}'),
        };
        if (!ok) return false;
      }
    }
    return true;
  }

  /// Compares a row value with a query operand: numerically when the row value
  /// is a number, else as text (ISO dates and uuids compare correctly as text:
  /// every seed of one column must use ONE timestamp format, since `+00:00`
  /// and `Z` spellings of one instant do not compare equal as text). A null row
  /// value compares as smaller than everything, so `lt` / `lte` would pass it
  /// where PostgREST would not; no test uses those operators on a nullable
  /// column.
  int _compareValue(Object? value, String operand) {
    if (value == null) return -1;
    if (value is num) return value.compareTo(num.parse(operand));
    return value.toString().compareTo(operand);
  }

  List<({String column, bool desc, bool nullsFirst})> _orderTerms(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    return [
      for (final term in raw.split(','))
        (
          column: term.split('.').first,
          desc: term.split('.').contains('desc'),
          // PostgREST/Postgres default when unstated: nulls sort as the largest
          // value (last ascending, first descending). The Dart client always states it.
          nullsFirst: term.contains('nullsfirst') ||
              (!term.contains('nullslast') && term.split('.').contains('desc')),
        ),
    ];
  }

  int _compareRows(Map<String, dynamic> a, Map<String, dynamic> b,
      List<({String column, bool desc, bool nullsFirst})> terms) {
    for (final t in terms) {
      if (!a.containsKey(t.column) && !b.containsKey(t.column)) {
        throw StateError('paged stub: order column ${t.column} is not a column '
            'of the seeded rows');
      }
      final x = a[t.column];
      final y = b[t.column];
      int c;
      if (x == null || y == null) {
        if (x == null && y == null) {
          c = 0;
        } else {
          // The null side goes first or last as stated, independent of direction.
          final nullIsFirst = t.nullsFirst;
          c = x == null ? (nullIsFirst ? -1 : 1) : (nullIsFirst ? 1 : -1);
          return c;
        }
      } else if (x is num && y is num) {
        c = x.compareTo(y);
      } else {
        c = x.toString().compareTo(y.toString());
      }
      if (c != 0) return t.desc ? -c : c;
    }
    return 0;
  }

  Future<void> _handle(HttpRequest req) async {
    String raw;
    try {
      raw = await utf8.decoder.bind(req).join();
    } on HttpException {
      // Day-swapper + sync-load Task 17 (diagnose a9d3f6) -- an unawaited
      // caller (e.g. SyncService._reportSyncFailure's fire-and-forget
      // log-client-error POST) can still be in flight when the OWNING
      // test's tearDown calls stop() with force:true, which destroys this
      // connection mid-read. That is a legitimate outcome of a
      // fire-and-forget call outliving its test, not a bug in the request
      // itself -- silently drop it rather than let an unhandled exception
      // surface (attributed to whichever test happens to be running next)
      // and crash the suite. Never recorded in `requests`.
      // Gated on `_stopping` so this can NEVER swallow a genuine connection
      // fault during ordinary (non-shutdown) test execution -- narrowed
      // after a full-suite run showed a DIFFERENT test's dual-post count
      // assertion (`sync_nutrition_log_payload_hash_index_writer_to_reader_
      // test.dart`) drop from 2 to 1 under contention; that turned out to be
      // a pre-existing timing flake unrelated to this catch (confirmed
      // green 3/3 in isolation), but the narrowing removes any doubt.
      if (_stopping) return;
      rethrow;
    } on SocketException {
      if (_stopping) return;
      rethrow;
    }
    Object? body;
    if (raw.isNotEmpty) {
      try {
        body = jsonDecode(raw);
      } catch (_) {
        body = raw;
      }
    }
    final headers = <String, String>{};
    req.headers.forEach((k, v) => headers[k] = v.join(','));
    final r = StubRequest(
        req.method, req.uri.path, req.uri.queryParameters, headers, body,
        req.uri.queryParametersAll);
    requests.add(r);
    final res = req.response..headers.contentType = ContentType.json;
    final before = r.isWrite ? beforeWrite[r.table] : null;
    if (before != null) await before(r);
    // OI-579: a hold may also be registered on a GET (`hold(t, method: 'GET')`).
    // The paged answer is taken BEFORE the hold (the rows as they were when the
    // request arrived), so a test can change the world while the read is held
    // and the read still returns what it fetched. A hold with the default POST
    // method never matches a GET: every other test is unchanged.
    Object? heldPage;
    final isPagedGet = r.method == 'GET' &&
        r.table != null &&
        !readReplies.containsKey(r.table) &&
        pagedTables.containsKey(r.table);
    if (r.isWrite || isPagedGet) {
      for (final h in holds) {
        if (h._matched ||
            h.method != r.method ||
            h.table != r.table ||
            !h.predicate(r)) {
          continue;
        }
        h._matched = true;
        if (isPagedGet) {
          try {
            heldPage = _pagedAnswer(r);
          } catch (_) {}
        }
        h._arrived.complete(r);
        await h._release.future;
        break;
      }
    }
    if (r.path == '/auth/v1/token' && authTokenResponder != null) {
      res
        ..statusCode = 200
        ..write(jsonEncode(authTokenResponder!(r)));
      await res.close();
      return;
    }
    final conditionalFailure =
        r.isWrite ? writeFailers[r.table]?.call(r) : null;
    if (conditionalFailure != null) {
      res
        ..statusCode = 409
        ..write(jsonEncode(conditionalFailure));
    } else if (r.isWrite && failWritesTo.contains(r.table)) {
      res
        ..statusCode = 500
        ..write(jsonEncode(failBodies[r.table] ??
            {'message': 'stub failure', 'code': 'XX000'}));
    } else if (r.rpcName != null && rpcResponders.containsKey(r.rpcName)) {
      final reply = await rpcResponders[r.rpcName]!(r);
      if (reply.dropConnection) {
        final socket = await req.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      res
        ..statusCode = reply.status
        ..write(reply.body is String ? reply.body : jsonEncode(reply.body));
    } else if (r.functionName != null &&
        functionResponders.containsKey(r.functionName)) {
      final reply = await functionResponders[r.functionName]!(r);
      if (reply.dropConnection) {
        final socket = await req.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      res
        ..statusCode = reply.status
        ..write(reply.body is String ? reply.body : jsonEncode(reply.body));
    } else if (r.method == 'GET' &&
        r.table != null &&
        readReplies.containsKey(r.table)) {
      final reply = readReplies[r.table]!;
      res
        ..statusCode = reply.status
        ..write(reply.body is String ? reply.body : jsonEncode(reply.body));
    } else if (r.method == 'GET' &&
        r.table != null &&
        pagedTables.containsKey(r.table)) {
      try {
        final page = heldPage ?? _pagedAnswer(r);
        res
          ..statusCode = 200
          ..write(jsonEncode(page));
      } catch (e) {
        // ANY failure of the model (an unmodelled operator or column, a
        // non-numeric operand against a numeric column) is answered, never left
        // hanging, and recorded.
        final message = e is StateError ? e.message : e.toString();
        pagedErrors.add(message);
        res
          ..statusCode = 400
          ..write(jsonEncode({'code': '42703', 'message': message}));
      }
    } else if (r.method == 'GET' && r.table != null) {
      res
        ..statusCode = 200
        ..write(jsonEncode(getResponders[r.table]?.call(r) ?? const []));
    } else if (r.isWrite) {
      final custom = writeResponders[r.table]?.call(r);
      final wantsRepresentation =
          (r.headers['prefer'] ?? '').contains('return=representation');
      if (custom != null) {
        res
          ..statusCode = 200
          ..write(jsonEncode(custom));
      } else if (wantsRepresentation) {
        _logApplied(r);
        // As real PostgREST answers a write that asks for the representation:
        // 200 with the rows it touched (none here). Before L1a-2 every write
        // answered 204/201 with no body, which postgrest-dart turns into a
        // null body, so a test exercised the network-failure catch instead of
        // the "0 rows touched" branch. An object-shaped Accept (`.single()`)
        // gets `{}`.
        res.statusCode = 200;
        res.write((r.headers['accept'] ?? '')
                .contains('application/vnd.pgrst.object+json')
            ? '{}'
            : '[]');
      } else {
        _logApplied(r);
        res.statusCode = r.method == 'POST' ? 201 : 204;
      }
    } else {
      res
        ..statusCode = 200
        ..write(r.path.startsWith('/functions/') ? '{}' : 'null');
    }
    await res.close();
  }
}

/// Live columns per table (backups/live_schema_columns.json).
Map<String, Set<String>> loadLiveSchemaColumns() {
  final d = jsonDecode(File('backups/live_schema_columns.json').readAsStringSync())
      as Map<String, dynamic>;
  final tables = d['tables'] as Map<String, dynamic>;
  return {
    for (final e in tables.entries)
      e.key: {for (final c in e.value as List) c as String},
  };
}

/// Every key of every recorded write body is a live column of its table —
/// strictly stronger than check_schema_column_refs.dart, which validates only
/// keys on the `.upsert({` line itself (plan D11).
void expectWritesMatchLiveSchema(SyncStubServer server) {
  final schema = loadLiveSchemaColumns();
  for (final r in server.requests.where((r) => r.isWrite)) {
    final cols = schema[r.table];
    expect(cols, isNotNull,
        reason: '${r.table} is missing from backups/live_schema_columns.json');
    for (final row in r.rows) {
      final unknown = row.keys.where((k) => !cols!.contains(k)).toList();
      expect(unknown, isEmpty,
          reason: '${r.method} ${r.table}: $unknown are not live columns');
    }
  }
}
