// Plan docs/plans/scale2a-request-gate.md 2.1: the one gate of the Supabase requests, with a simulated clock and server.
import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/core/services/sync_retry_controller.dart' show isOutageShapedFailure;

final _url = Uri.parse('https://x.test');
String _token(String sub, [String sig = 's']) =>
    'Bearer h.${base64Url.encode(utf8.encode(jsonEncode({'sub': sub}))).replaceAll('=', '')}.$sig';

class _Call {
  _Call(this.request, this.at);
  final http.Request request;
  final Duration at;
  final reply = Completer<http.StreamedResponse>();
  bool aborted = false;
  void answer(int status, {String body = '[]', Map<String, String> headers = const {}}) => reply.complete(
      http.StreamedResponse(Stream.value(utf8.encode(body)), status, headers: headers, request: request));
}

class _Server extends http.BaseClient {
  _Server(this.async);
  final FakeAsync async;
  final calls = <_Call>[];
  FutureOr<void> Function(_Call)? auto;
  bool deaf = false; // a platform that ignores the abort
  int get open => calls.where((c) => !c.reply.isCompleted).length;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final call = _Call(request as http.Request, async.elapsed);
    calls.add(call);
    if (request is http.Abortable) {
      unawaited((request as http.Abortable).abortTrigger?.then((_) {
        call.aborted = true;
        if (!deaf && !call.reply.isCompleted) call.reply.completeError(http.RequestAbortedException(request.url));
      }));
    }
    final a = auto;
    if (a != null) a(call);
    return call.reply.future;
  }
}

class _Rig {
  _Rig(this.async) {
    server = _Server(async);
    gate = RequestGate(server,
        clock: () => DateTime.utc(2026).add(async.elapsed - back), random: () => roll, liveToken: () => live == null ? null : _token(live!, sig).substring(7));
  }
  final FakeAsync async;
  late final _Server server;
  late final RequestGate gate;
  double roll = 0.5;
  Duration back = Duration.zero;
  String? live = 'a';
  String sig = 's';
  final done = <String>[];

  /// Sends and records how it ended: a status, or the type of the error.
  void send(String name,
      {String path = '/rest/v1/t', String method = 'GET', bool bg = true, String? user, Future<void>? abort, bool once = false}) {
    http.Request make() => abort == null
        ? http.Request(method, _url.resolve(path))
        : http.AbortableRequest(method, _url.resolve(path), abortTrigger: abort);
    Future<void> run() async {
      try {
        final request = make()..headers.addAll({'Accept': 'application/json', if (user != null) 'Authorization': _token(user)});
        final r = await gate.send(request);
        done.add('$name ${r.statusCode}');
      } catch (e) {
        done.add('$name ${e.runtimeType}');
      }
    }

    Future<void> call() => once ? RequestGate.once(run) : run();
    unawaited(bg ? RequestGate.background(call) : call());
    async.flushMicrotasks();
  }

  void answer(int i, int status, {Map<String, String> headers = const {}}) {
    server.calls[i].answer(status, headers: headers);
    async.flushMicrotasks();
  }

  void wait(Duration d) => async.elapse(d);
  void s(num seconds) => wait(Duration(milliseconds: (seconds * 1000).round()));

  /// Uses up the budget: three reads that hit the time limit.
  void makeSlow() {
    for (var i = 0; i < 3; i++) {
      send('x$i');
    }
    wait(RequestGate.readTimeLimit);
    expect(gate.slow, isTrue);
    expect(gate.running, 0);
    server.calls.clear();
    done.clear();
  }
}

void main() {
  void rig(String name, void Function(_Rig r) body) => test(name, () => fakeAsync((async) => body(_Rig(async))));

  group('the line', () {
    rig('at most four at once, first in first out, and every place comes back', (r) {
      for (var i = 0; i < 10; i++) {
        r.send('$i', path: '/rest/v1/t$i');
      }
      expect([r.server.calls.length, r.gate.running, r.gate.waiting], [4, 4, 6]);
      for (var i = 0; i < 10; i++) {
        r.answer(i, 200);
        expect(r.server.open, lessThanOrEqualTo(4));
      }
      expect([for (final c in r.server.calls) c.request.url.path], [for (var i = 0; i < 10; i++) '/rest/v1/t$i']);
      expect(r.done, [for (var i = 0; i < 10; i++) '$i 200']);
      expect([r.gate.running, r.gate.waiting], [0, 0]);
    });
    rig('what is not background, sign-in, storage and telemetry pass a full line', (r) {
      for (var i = 0; i < 6; i++) {
        r.send('$i');
      }
      expect(r.server.calls, hasLength(4));
      r.send('screen', bg: false);
      for (final p in ['/auth/v1/token', '/storage/v1/object/a', '/functions/v1/log-client-error', '/rest/v1/client_errors']) {
        r.send(p, path: p, method: 'POST');
      }
      expect(r.server.calls, hasLength(9));
    });
    rig('foreground inside background does not wait', (r) {
      for (var i = 0; i < 4; i++) {
        r.send('$i');
      }
      RequestGate.background(() => RequestGate.foreground(() => unawaited(r.gate.get(_url.resolve('/rest/v1/t')))));
      r.async.flushMicrotasks();
      expect(r.server.calls, hasLength(5));
    });
    rig('functions have two places of their own; one in the foreground does not wait', (r) {
      for (var i = 0; i < 3; i++) {
        r.send('f$i', path: '/functions/v1/daily-snapshot', method: 'POST');
      }
      expect(r.server.calls, hasLength(2));
      r.send('read');
      r.send('coach', path: '/functions/v1/ai-proxy', method: 'POST', bg: false);
      expect(r.server.calls, hasLength(4));
    });
    rig('a late answer after the hold does not free a second place', (r) {
      r.server.deaf = true;
      r.send('f', path: '/functions/v1/a', method: 'POST');
      r.s(151);
      expect(r.gate.running, 0);
      r.answer(0, 200);
      expect(r.gate.running, 0);
      expect(r.done, ['f 200']);
    });
    rig('a function holds its place for 150 s at most', (r) {
      r.server.deaf = true;
      for (var i = 0; i < 2; i++) {
        r.send('f$i', path: '/functions/v1/a', method: 'POST');
      }
      r.send('late', path: '/functions/v1/a', method: 'POST');
      r.s(149.9);
      expect(r.server.calls, hasLength(2));
      r.s(0.2); // the hold ends, although the platform ignored the abort
      expect(r.server.calls, hasLength(3));
    });
    rig('three minutes in line, then an outage-shaped error', (r) {
      r.server.auto = (c) => c.answer(200);
      Object? error;
      // The line is held by a server that names a time (renewed below), so slow mode stays out of it.
      void hold() {
        r.server.auto = (c) => c.answer(429, headers: {'retry-after': '30'});
        r.send('screen', method: 'POST', bg: false);
      }

      hold();
      RequestGate.background(() => unawaited(r.gate.get(_url.resolve('/rest/v1/t')).then<void>((_) {}, onError: (Object e) => error = e)));
      r.async.flushMicrotasks();
      for (var i = 0; i < 8; i++) {
        r.s(20);
        hold();
      }
      r.s(19.9);
      expect(error, isNull);
      r.s(0.2);
      expect(error, isA<GateTimeout>());
      expect(isOutageShapedFailure(error!), isTrue);
      expect(r.gate.waiting, 0);
    });
    rig('waiting has an end', (r) {
      // The server names a time again and again: nothing is sent.
      r.send('a', method: 'POST');
      r.answer(0, 429, headers: {'retry-after': '30'});
      r.send('b', method: 'POST');
      for (var i = 0; i < 7; i++) {
        r.s(29);
        r.send('screen$i', method: 'POST', bg: false);
        r.server.calls.last.answer(429, headers: {'retry-after': '30'});
        r.async.flushMicrotasks();
      }
      expect(r.done, contains('b GateTimeout'));
      expect(r.gate.waiting, 0);
    });
    rig('a caller that aborts leaves the line', (r) {
      for (var i = 0; i < 4; i++) {
        r.send('$i');
      }
      final abort = Completer<void>();
      r.send('gone', abort: abort.future);
      expect(r.gate.waiting, 1);
      abort.complete();
      r.async.flushMicrotasks();
      expect(r.gate.waiting, 0);
      expect(r.done, ['gone RequestAbortedException']);
    });
    rig('a request of another account is not sent after the wait', (r) {
      for (var i = 0; i < 4; i++) {
        r.send('$i', user: 'a');
      }
      r.send('old', user: 'a');
      r.live = 'b';
      r.send('new', user: 'b');
      r.send('anon');
      r.answer(0, 200);
      r.answer(1, 200);
      expect(r.done, containsAllInOrder(['0 200', 'old GateException']));
      expect(r.server.calls, hasLength(6));
      expect(r.gate.waiting, 0);
    });
  });

  test('a token that cannot be read stops nothing', () => fakeAsync((async) {
        final server = _Server(async)..auto = (c) => c.answer(200);
        final gate = RequestGate(server, liveToken: () => throw StateError('not started'));
        int? status;
        RequestGate.background(() => unawaited(gate.get(_url.resolve('/rest/v1/t')).then((r) => status = r.statusCode)));
        async.flushMicrotasks();
        expect(status, 200);
      }));
  rig('the token is the one of the moment it is sent, of the same user only', (r) {
    for (var i = 0; i < 4; i++) {
      r.send('$i');
    }
    r.send('waited', user: 'a');
    r.sig = 'renewed';
    r.answer(0, 200);
    expect(r.server.calls.last.request.headers['Authorization'], _token('a', 'renewed'));
    // A pinned token of somebody else, in the foreground: left as it is.
    r.send('pinned', user: 'b', bg: false);
    expect(r.server.calls.last.request.headers['Authorization'], _token('b'));
    r.live = null;
    r.send('signed out', user: 'a', bg: false);
    expect(r.server.calls.last.request.headers['Authorization'], _token('a'));
  });

  group('the time limit', () {
    rig('45 s from the send, then aborted, not sent again, place free', (r) {
      for (var i = 0; i < 5; i++) {
        r.send('$i');
      }
      r.s(20);
      r.answer(0, 200); // the fifth is sent at 20 s
      r.s(25);
      expect([for (final c in r.server.calls) c.aborted], [false, true, true, true, false]);
      expect(r.done, ['0 200', '1 GateTimeout', '2 GateTimeout', '3 GateTimeout']);
      r.s(19.9);
      expect(r.server.calls[4].aborted, isFalse);
      r.s(0.2);
      expect(r.server.calls[4].aborted, isTrue);
      expect(r.server.calls, hasLength(5));
      expect(r.gate.running, 0);
    });
    rig('a write has 150 s, and says nothing about the server', (r) {
      for (var i = 0; i < 3; i++) {
        r.send('$i', method: 'POST');
      }
      r.s(149.9);
      expect(r.done, isEmpty);
      r.s(0.2);
      expect(r.done, ['0 GateTimeout', '1 GateTimeout', '2 GateTimeout']);
      expect(r.gate.slow, isFalse);
      expect(r.gate.running, 0);
    });
    rig('also on a platform that ignores the abort', (r) {
      r.server.deaf = true;
      r.send('a');
      r.s(45);
      expect(r.done, ['a GateTimeout']);
      expect(r.gate.running, 0);
    });
    rig('a body that never ends does not keep the place', (r) {
      final body = StreamController<List<int>>();
      r.server.auto = (c) => c.reply.complete(http.StreamedResponse(body.stream, 200));
      r.send('a');
      expect(r.gate.running, 1);
      r.s(45);
      expect(r.gate.running, 0);
      expect(r.done, ['a GateTimeout']);
    });
    rig('none for a request the user waits for', (r) {
      r.send('a', bg: false);
      r.s(300);
      r.answer(0, 200);
      expect(r.done, ['a 200']);
    });
  });

  group('sent again', () {
    for (final status in [502, 503, 520]) {
      rig('a read answered $status: after 0.5 s and 1.5 s, then given up', (r) {
        r.server.auto = (c) => c.answer(status);
        r.send('a');
        r.s(10);
        expect([for (final c in r.server.calls) c.at.inMilliseconds], [0, 500, 2000]);
        expect(r.done, ['a 502'], reason: 'postgrest repeats 503 and 520 itself');
      });
    }
    rig('a network error too, in the foreground too, and with the same headers', (r) {
      var n = 0;
      r.server.auto = (c) => n++ == 0 ? c.reply.completeError(http.ClientException('x')) : c.answer(200);
      r.send('a', bg: false, user: 'a');
      r.s(3);
      expect(r.done, ['a 200']);
      expect(r.server.calls[1].request.headers, r.server.calls[0].request.headers);
      expect(r.server.calls[1].request.headers['Accept'], 'application/json');
    });
    rig('also a failure that is no ClientException, and it leaves wrapped', (r) {
      r.server.auto = (c) => c.reply.completeError(const FormatException('handshake'));
      r.send('a');
      r.s(10);
      expect(r.server.calls, hasLength(3));
      expect(r.done, ['a GateException']);
      expect(r.gate.running, 0);
    });
    for (final status in [429, 500, 504, 524, 404]) {
      rig('not $status', (r) {
        r.server.auto = (c) => c.answer(status);
        r.send('a');
        r.s(10);
        expect(r.server.calls, hasLength(1));
      });
    }
    rig('a HEAD too', (r) {
      r.server.auto = (c) => c.answer(503);
      r.send('a', method: 'HEAD');
      r.s(10);
      expect(r.server.calls, hasLength(3));
    });
    rig('never a write, and nothing inside once', (r) {
      r.server.auto = (c) => c.answer(503);
      for (final m in ['POST', 'PATCH', 'DELETE', 'PUT']) {
        r.send(m, method: m);
      }
      r.send('probe', once: true, bg: false);
      r.s(10);
      expect(r.server.calls, hasLength(5));
    });
    rig('it gives its place back while it waits, and then goes first', (r) {
      r.send('r');
      for (var i = 0; i < 5; i++) {
        r.send('$i', path: '/rest/v1/w$i');
      }
      expect([r.gate.running, r.gate.waiting], [4, 2]);
      r.answer(0, 503);
      expect(r.server.calls.last.request.url.path, '/rest/v1/w3');
      r.s(0.6); // the retry is in line now, before w4
      r.answer(1, 200);
      expect(r.server.calls.last.request.url.path, '/rest/v1/t');
    });
    rig('also after a network error', (r) {
      r.send('r');
      expect(r.gate.running, 1);
      r.server.calls[0].reply.completeError(http.ClientException('x'));
      r.async.flushMicrotasks();
      expect(r.gate.running, 0);
      r.s(0.6);
      expect(r.gate.running, 1);
    });
    test('the waits: 0 to 1 s, then 0 to 3 s', () {
      expect(RequestGate.retryDelay(0, 0), Duration.zero);
      expect(RequestGate.retryDelay(0, 1), const Duration(seconds: 1));
      expect(RequestGate.retryDelay(1, 1), const Duration(seconds: 3));
    });
  });

  group('slow mode', () {
    rig('three retries, then none, and one request at a time; ten answers end it', (r) {
      r.server.auto = (c) => c.answer(503);
      r.send('a');
      r.send('b');
      r.s(10);
      expect(r.server.calls, hasLength(5), reason: '2 sends and 3 retries');
      expect(r.gate.slow, isTrue);
      r.server
        ..auto = null
        ..calls.clear();
      for (var i = 0; i < 12; i++) {
        r.send('$i');
      }
      expect(r.server.calls, hasLength(1));
      for (var i = 0; i < 9; i++) {
        r.answer(i, 200);
        expect(r.server.open, 1);
      }
      r.answer(9, 200);
      expect(r.gate.slow, isFalse);
      expect(r.server.open, 2, reason: 'both that were left');
    });
    rig('it ends by itself after a minute', (r) {
      r.makeSlow();
      r.s(61);
      expect(r.gate.slow, isFalse);
    });
    rig('nothing is refused: the next goes when the first is over', (r) {
      r.makeSlow();
      r.server.deaf = true;
      r.send('a');
      r.send('b');
      expect(r.server.calls, hasLength(1));
      r.s(45);
      expect(r.server.calls, hasLength(2));
    });
    rig('one function at a time too', (r) {
      r.makeSlow();
      for (var i = 0; i < 2; i++) {
        r.send('f$i', path: '/functions/v1/a', method: 'POST');
      }
      expect(r.server.calls, hasLength(1));
    });
    rig('the banner: after five seconds of waiting, gone with the wait', (r) {
      r.makeSlow();
      r.send('a', method: 'POST');
      r.s(6);
      expect(r.gate.slowAndWaiting.value, isFalse, reason: 'nobody waits');
      r.send('b', method: 'POST');
      r.s(4.9);
      expect(r.gate.slowAndWaiting.value, isFalse);
      r.s(0.2);
      expect(r.gate.slowAndWaiting.value, isTrue);
      r.answer(0, 200);
      expect(r.gate.slowAndWaiting.value, isFalse);
    });
    rig('the functions of callFunction share the budget', (r) {
      expect([for (var i = 0; i < 4; i++) r.gate.tryTakeRetry()], [true, true, true, false]);
      expect(r.gate.slow, isTrue);
    });
  });

  group('Retry-After', () {
    rig('holds the background back, not the screen, for 30 s at most', (r) {
      r.send('a', method: 'POST');
      r.answer(0, 503, headers: {'retry-after': '600'});
      r.send('b');
      r.send('screen', bg: false);
      expect(r.server.calls, hasLength(2));
      r.s(29.9);
      expect(r.server.calls, hasLength(2));
      r.s(0.2);
      expect(r.server.calls, hasLength(3));
    });
    rig('a timer that fires early does not strand the queue', (r) {
      r.send('a', method: 'POST');
      r.answer(0, 503, headers: {'retry-after': '10'});
      r.send('b');
      r.back = const Duration(milliseconds: 3); // the clock is a little behind the timer
      r.s(10.1);
      expect(r.server.calls, hasLength(2));
    });
    rig('also from a function', (r) {
      r.send('f', path: '/functions/v1/x', method: 'POST');
      r.answer(0, 503, headers: {'retry-after': '20'});
      r.send('b');
      r.s(19.9);
      expect(r.server.calls, hasLength(1));
      r.s(0.2);
      expect(r.server.calls, hasLength(2));
    });
    rig('a retry waits for it up to 10 s, else it is not sent', (r) {
      r.server.auto = (c) => c.answer(503, headers: {'retry-after': '8'});
      r.send('a', bg: false);
      r.s(7.9);
      expect(r.server.calls, hasLength(1));
      r.s(0.2);
      expect(r.server.calls, hasLength(2));
      r.server
        ..calls.clear()
        ..auto = (c) => c.answer(503, headers: {'retry-after': '11'});
      r.send('b', bg: false);
      r.s(30);
      expect(r.server.calls.where((c) => c.at.inSeconds > 9), hasLength(1));
    });
    test('seconds only', () {
      expect(RequestGate.parseRetryAfter(' 5 '), const Duration(seconds: 5));
      for (final bad in [null, '', '-1', 'Wed, 21 Oct 2026 07:28:00 GMT']) {
        expect(RequestGate.parseRetryAfter(bad), isNull);
      }
    });
  });

  test('a failure reads like its cause, and postgrest takes it for an abort', () {
    final t = GateTimeout(TimeoutException('request time limit', const Duration(seconds: 45)), _url);
    expect(t, allOf(isA<TimeoutException>(), isA<http.RequestAbortedException>()));
    expect('$t', 'TimeoutException after 0:00:45.000000: request time limit');
    expect(isOutageShapedFailure(t), isTrue);
    final e = GateException(http.ClientException('Failed to fetch', _url), _url);
    expect('$e', contains('Failed to fetch'));
    expect(isOutageShapedFailure(e), isTrue);
    expect(isOutageShapedFailure(GateException(http.ClientException('the account changed while this request waited'), _url)), isFalse);
  });

  test('the body, the status and the original request reach the caller', () async {
    final gate = RequestGate(_Echo());
    final request = http.Request('POST', _url.resolve('/rest/v1/t'))
      ..headers['Prefer'] = 'return=representation'
      ..body = '{"a":"é"}';
    final streamed = await RequestGate.background(() => gate.send(request));
    // postgrest decodes a large body off the UI thread only when it knows the length.
    expect(streamed.contentLength, utf8.encode('{"a":"é"}').length);
    final r = await http.Response.fromStream(streamed);
    expect(r.statusCode, 201);
    expect(r.body, '{"a":"é"}');
    expect(r.request, same(request));
    expect(r.headers['x-prefer'], 'return=representation');
  });
}

class _Echo extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => http.StreamedResponse(
      request.finalize(), 201,
      headers: {'content-type': 'application/json; charset=utf-8', 'x-prefer': request.headers['Prefer']!});
}
