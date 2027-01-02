import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'hive_service.dart';

/// The one place every Supabase request passes (plan
/// `docs/plans/scale2a-request-gate.md` 2.1). The server is small: one opening of
/// the app used to send it 28 requests in 10 seconds, and each failed read was
/// sent three more times.
///
/// - BACKGROUND work ([background]) runs at most [restLimit] reads and writes and
///   [functionLimit] functions at once; the rest waits in line. Everything that
///   is not marked goes straight through.
/// - A failed read is sent again at most twice, at a random moment, and only
///   while a small budget lasts. Budget empty = SLOW MODE: no retry, and
///   background work one request at a time. Nothing is ever refused for it.
/// - A place in line is always given back: every background request has a time
///   limit after which it is really aborted.
///
/// Sign-in, storage and telemetry never wait: a token refresh inside a waiting
/// request would deadlock, and reports about trouble must not queue behind it.
class RequestGate extends http.BaseClient {
  /// [clock], [random] are test seams. [liveToken]: the access token now.
  RequestGate(
    this._inner, {
    String? Function()? liveToken,
    DateTime Function()? clock,
    double Function()? random,
  })  : _liveToken = liveToken,
        _clock = clock ?? DateTime.now,
        _random = random ?? Random().nextDouble {
    _refilledAt = _clock();
  }

  /// The gate the app runs with; null with the switch set, and in tests.
  static RequestGate? current;

  /// Makes [current] for `Supabase.initialize`; null with the switch set.
  static RequestGate? start({required String? Function() liveToken}) =>
      current = enabled ? RequestGate(http.Client(), liveToken: liveToken) : null;

  static const String disableKey = 'disable_request_gate';

  /// Read once, when Supabase starts (the library's own retry is fixed there).
  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(disableKey) != true;
    } catch (_) {
      return true;
    }
  }

  static const int restLimit = 4;
  static const int functionLimit = 2;
  static const int maxRetries = 2;

  /// A read, from the SEND. Today's `restoreOpTimeout`.
  static const Duration readTimeLimit = Duration(seconds: 45);

  /// A write gets far longer: cut off, it would be sent again whole at the next
  /// pass, and on a slow line that never ends.
  static const Duration writeTimeLimit = Duration(seconds: 150);

  /// How long a function may keep its place. Its caller has its own limit.
  static const Duration functionHold = Duration(seconds: 150);
  static const Duration maxWait = Duration(minutes: 3);
  static const Duration maxRetryAfter = Duration(seconds: 30);

  /// A retry waits this long at most for a server that names a time.
  static const Duration maxRetryAfterForRetry = Duration(seconds: 10);
  static const Duration bannerDelay = Duration(seconds: 5);

  /// In tenths of a retry: 3 retries, one back per 10 answers or per minute.
  static const int _budgetMax = 30;
  static const int _retryCost = 10;

  static final Object _backgroundKey = Object();
  static final Object _onceKey = Object();

  /// Everything [body] sends is background work and waits its turn.
  static T background<T>(T Function() body) =>
      runZoned(body, zoneValues: {_backgroundKey: true});

  /// Undoes [background] where background work wakes up a screen.
  static T foreground<T>(T Function() body) =>
      runZoned(body, zoneValues: {_backgroundKey: false});

  /// Nothing [body] reads is sent a second time.
  static T once<T>(T Function() body) =>
      runZoned(body, zoneValues: {_onceKey: true});

  static bool get _isBackground => Zone.current[_backgroundKey] == true;

  /// Whether what is sent from HERE waits its turn.
  static bool get waitsHere => current != null && _isBackground;

  final http.Client _inner;
  final String? Function()? _liveToken;
  final DateTime Function() _clock;
  final double Function() _random;

  late final _Lane _rest = _Lane(() => _slow ? 1 : restLimit);
  late final _Lane _functions = _Lane(() => _slow ? 1 : functionLimit);

  int _budget = _budgetMax;
  late DateTime _refilledAt;
  bool _slow = false;
  Timer? _refillTimer;
  DateTime? _notBefore;
  Timer? _notBeforeTimer;
  Timer? _bannerTimer;

  /// True while background work has been waiting in slow mode for a moment.
  final ValueNotifier<bool> slowAndWaiting = ValueNotifier(false);

  @visibleForTesting
  bool get slow => _slow;
  @visibleForTesting
  int get running => _rest.running + _functions.running;
  @visibleForTesting
  int get waiting => _rest.queue.length + _functions.queue.length;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final path = request.url.path;
    if (request is! http.Request ||
        path.endsWith('/functions/v1/log-client-error') ||
        path.endsWith('/rest/v1/client_errors')) {
      return _inner.send(request);
    }
    if (path.contains('/rest/v1/')) return _sendRestFinal(request, _isBackground);
    if (path.contains('/functions/v1/') && _isBackground) {
      return _sendFunction(request);
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();

  // ── Requests ────────────────────────────────────────────────

  /// [_sendRest], in a shape postgrest does not send again. Its own retry cannot
  /// be switched off for `client.from(..)`: supabase 2.16 drops
  /// `PostgrestClientOptions.retryEnabled` there. It repeats a GET three times on
  /// 503, on 520 and on any Exception but an abort. So those two statuses leave
  /// as 502 (same body) and errors as [GateException].
  Future<http.StreamedResponse> _sendRestFinal(
      http.Request request, bool background) async {
    final http.StreamedResponse response;
    try {
      response = await _sendRest(request, background);
    } on TimeoutException catch (e) {
      throw GateTimeout(e, request.url);
    } on http.RequestAbortedException {
      rethrow;
    } on Exception catch (e) {
      // Also what is no ClientException, e.g. a failed TLS handshake.
      throw GateException(e, request.url);
    }
    if (response.statusCode != 503 && response.statusCode != 520) return response;
    return http.StreamedResponse(
      response.stream,
      502,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
    );
  }

  Future<http.StreamedResponse> _sendRest(
      http.Request request, bool background) async {
    final isRead = request.method == 'GET' || request.method == 'HEAD';
    final mayRetry = isRead && Zone.current[_onceKey] != true;
    final limit = isRead ? readTimeLimit : writeTimeLimit;
    final since = _clock();
    for (var attempt = 0;; attempt++) {
      final release = background
          ? await _rest.take(this, request, since: since, front: attempt > 0)
          : null;
      final http.StreamedResponse response;
      try {
        response = await _exchange(request, background ? limit : null);
      } on http.RequestAbortedException {
        rethrow;
      } on TimeoutException {
        if (isRead) _spend(force: true);
        rethrow;
      } on Exception {
        release?.call();
        if (!mayRetry || attempt >= maxRetries || !_spend()) rethrow;
        await _pause(attempt);
        continue;
      } finally {
        release?.call();
      }
      final retryAfter = _note(response);
      if (!mayRetry ||
          attempt >= maxRetries ||
          !_retriedStatuses.contains(response.statusCode) ||
          (retryAfter ?? Duration.zero) > maxRetryAfterForRetry ||
          !_spend()) {
        return response;
      }
      await _pause(attempt, atLeast: retryAfter);
    }
  }

  /// One attempt. The body is read HERE, so the caller cannot keep the place by
  /// not reading it. [limit] null: no limit (a request the user waits for).
  Future<http.StreamedResponse> _exchange(
      http.Request request, Duration? limit) async {
    final expired = Completer<void>();
    final timer = limit == null ? null : Timer(limit, expired.complete);
    try {
      Future<http.StreamedResponse> run() async {
        final got = await _inner.send(_copy(request, limit == null ? null : expired.future));
        final bytes = await got.stream.toBytes();
        return http.StreamedResponse(
          http.ByteStream.fromBytes(bytes),
          got.statusCode,
          contentLength: bytes.length,
          request: request,
          headers: got.headers,
          isRedirect: got.isRedirect,
          persistentConnection: got.persistentConnection,
          reasonPhrase: got.reasonPhrase,
        );
      }

      // The race covers a platform client that ignores the abort.
      if (limit == null) return await run();
      return await Future.any([
        run(),
        expired.future.then((_) => throw TimeoutException('request time limit', limit)),
      ]);
    } on http.RequestAbortedException {
      // The abort of our own limit may arrive before the line above does.
      if (expired.isCompleted) throw TimeoutException('request time limit', limit);
      rethrow;
    } finally {
      timer?.cancel();
    }
  }

  Future<http.StreamedResponse> _sendFunction(http.Request request) async {
    final release = await _functions.take(this, request, since: _clock());
    final expired = Completer<void>();
    final timer = Timer(functionHold, () {
      expired.complete();
      release();
    });
    try {
      final response = await _inner.send(_copy(request, expired.future));
      _note(response);
      return response;
    } finally {
      timer.cancel();
      release();
    }
  }

  /// A request can be sent once, so every attempt gets its own copy.
  http.Request _copy(http.Request from, Future<void>? expired) {
    final own = from is http.Abortable ? (from as http.Abortable).abortTrigger : null;
    final triggers = [?own, ?expired];
    final copy = http.AbortableRequest(from.method, from.url,
        abortTrigger: triggers.isEmpty ? null : Future.any(triggers))
      ..followRedirects = from.followRedirects
      ..maxRedirects = from.maxRedirects
      ..persistentConnection = from.persistentConnection;
    if (from.bodyBytes.isNotEmpty) copy.bodyBytes = from.bodyBytes;
    copy.headers.addAll(from.headers);
    _renewToken(copy);
    return copy;
  }

  Future<void> _pause(int attempt, {Duration? atLeast}) {
    final random = retryDelay(attempt, _random());
    return Future<void>.delayed(
        atLeast != null && atLeast > random ? atLeast : random);
  }

  /// 0 to 1 s before the first retry, 0 to 3 s before the second.
  static Duration retryDelay(int attempt, double roll) =>
      Duration(milliseconds: ((attempt == 0 ? 1000 : 3000) * roll).round());

  // ── What the answers say about the server ───────────────────

  /// Not 504 and 524: a query that took too long is not sent again.
  static const Set<int> _retriedStatuses = {502, 503, 520};
  static bool _isGateway(int s) =>
      s == 502 || s == 503 || s == 504 || (s >= 520 && s <= 524);

  /// Counts an answer; returns the server's `Retry-After`, if any.
  Duration? _note(http.BaseResponse response) {
    final status = response.statusCode;
    if (!_isGateway(status)) {
      _refill();
      _budget = min(_budgetMax, _budget + 1);
      _updateSlow();
    }
    if (status != 503 && status != 429) return null;
    final wait = parseRetryAfter(response.headers['retry-after']);
    if (wait == null) return null;
    final until = _clock().add(wait > maxRetryAfter ? maxRetryAfter : wait);
    if (_notBefore == null || until.isAfter(_notBefore!)) {
      _notBefore = until;
      _notBeforeTimer?.cancel();
      _notBeforeTimer = Timer(until.difference(_clock()), _pump);
    }
    return wait;
  }

  /// Seconds only; the date form is not used by our servers.
  static Duration? parseRetryAfter(String? header) {
    final seconds = int.tryParse(header?.trim() ?? '');
    return seconds == null || seconds < 0 ? null : Duration(seconds: seconds);
  }

  /// Takes one retry from the budget. For `SupabaseService.callFunction` too.
  bool tryTakeRetry() => _spend();

  bool _spend({bool force = false}) {
    _refill();
    if (_budget < _retryCost && !force) return false;
    _budget = max(0, _budget - _retryCost);
    _updateSlow();
    return true;
  }

  void _refill() {
    final minutes = _clock().difference(_refilledAt).inMinutes;
    if (minutes == 0) return;
    // A clock set back starts the count again.
    if (minutes > 0) _budget = min(_budgetMax, _budget + minutes * _retryCost);
    _refilledAt = _clock();
  }

  void _updateSlow() {
    final slow = _budget < _retryCost;
    if (slow == _slow) return;
    _slow = slow;
    _refillTimer?.cancel();
    if (slow) {
      _refillTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        _refill();
        _updateSlow();
      });
    }
    _pump();
  }

  void _pump() {
    // A timer may fire a moment early: then the pause still holds, and only this
    // line would wake the queue again.
    if (_paused && !(_notBeforeTimer?.isActive ?? false)) {
      _notBeforeTimer = Timer(const Duration(milliseconds: 5), _pump);
    }
    _rest.pump(this);
    _functions.pump(this);
    _updateBanner();
  }

  void _updateBanner() {
    if (!_slow || waiting == 0) {
      _bannerTimer?.cancel();
      _bannerTimer = null;
      slowAndWaiting.value = false;
    } else {
      _bannerTimer ??= Timer(bannerDelay, () => slowAndWaiting.value = true);
    }
  }

  bool get _paused => _notBefore != null && _clock().isBefore(_notBefore!);

  /// The token on [request] is another user's than the one signed in now: it was
  /// written before the wait.
  bool _isStale(http.Request request) {
    if (_liveToken == null) return false;
    final sub = subjectOf(request.headers['Authorization']);
    return sub != null && sub != subjectOf(_tokenNow());
  }

  /// The token was put on the request before it waited, and may have run out
  /// since. Only ever replaced by a token of the SAME user.
  void _renewToken(http.Request copy) {
    final now = _tokenNow();
    final sub = subjectOf(copy.headers['Authorization']);
    if (now != null && sub != null && sub == subjectOf(now)) {
      copy.headers['Authorization'] = 'Bearer $now';
    }
  }

  /// Never throws: this runs while a place is being given back.
  String? _tokenNow() {
    try {
      return _liveToken?.call();
    } catch (_) {
      return null;
    }
  }

  static String? subjectOf(String? bearer) {
    try {
      final body = bearer!.split(' ').last.split('.')[1];
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(body))));
      return claims is Map ? claims['sub'] as String? : null;
    } catch (_) {
      return null; // the anon key, or no token
    }
  }
}

/// A read or write that failed for good, after the gate's own retries. An "abort"
/// only by type, so that postgrest passes it on; it reads like its [cause].
class GateException extends http.RequestAbortedException {
  GateException(this.cause, Uri super.uri);
  final Exception cause;
  @override
  String get message => cause.toString();
  @override
  String toString() => cause.toString();
}

/// The time limit, or the end of the wait.
class GateTimeout extends GateException implements TimeoutException {
  GateTimeout(TimeoutException super.cause, super.uri);
  @override
  Duration? get duration => (cause as TimeoutException).duration;
}

class _Waiter {
  _Waiter(this.request);
  final http.Request request;
  final Completer<void Function()> grant = Completer();
  Timer? timer;
}

/// A line with a number of places.
class _Lane {
  _Lane(this.limit);
  final int Function() limit;
  int running = 0;
  final List<_Waiter> queue = [];

  /// Waits for a place; the returned function gives it back (once).
  Future<void Function()> take(RequestGate gate, http.Request request,
      {required DateTime since, bool front = false}) {
    final waiter = _Waiter(request);
    front ? queue.insert(0, waiter) : queue.add(waiter);
    pump(gate);
    if (waiter.grant.isCompleted) return waiter.grant.future;
    const max = RequestGate.maxWait;
    final left = max - gate._clock().difference(since);
    waiter.timer = Timer(left.isNegative ? Duration.zero : left,
        () => _drop(gate, waiter, TimeoutException('request waited too long in line', max)));
    if (request is http.Abortable) {
      unawaited((request as http.Abortable).abortTrigger?.then((_) =>
          _drop(gate, waiter, http.RequestAbortedException(request.url))));
    }
    gate._updateBanner();
    return waiter.grant.future;
  }

  void _drop(RequestGate gate, _Waiter waiter, Object error) {
    if (!queue.remove(waiter)) return;
    waiter.timer?.cancel();
    waiter.grant.completeError(error);
    gate._updateBanner();
  }

  void pump(RequestGate gate) {
    while (queue.isNotEmpty && running < limit() && !gate._paused) {
      final next = queue.removeAt(0);
      next.timer?.cancel();
      if (gate._isStale(next.request)) {
        next.grant.completeError(http.ClientException(
            'the account changed while this request waited', next.request.url));
        continue;
      }
      running++;
      var given = false;
      next.grant.complete(() {
        if (given) return;
        given = true;
        running--;
        gate._pump();
      });
    }
  }
}
