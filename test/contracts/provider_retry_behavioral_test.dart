// OI-649: a real ProviderContainer wired with `retry: appProviderRetry` (the
// argument lib/main*.dart pass), under fake time.
//
// The symptom: /admin answered 403 in 0.2 s and the screen stayed on skeleton
// boxes for ~50 s, because Riverpod 3 asked 10 times. A final answer must reach
// the error state at once and the provider body must have run ONCE.
//
// Mutants: isFinalLoadError returns false (the admin case runs 3 times);
// `retry:` dropped (the counter-case below is the library default, 11 runs).
library;

import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/provider_retry.dart';
import 'package:icanbefitter/features/admin/repositories/admin_dashboard_repository.dart';

void main() {
  int runs = 0;

  FutureProvider<int> failing(Object Function() error) =>
      FutureProvider<int>((ref) async {
        runs++;
        throw error();
      });

  setUp(() => runs = 0);

  test('a final answer: loading at t=0, error after one flush, ONE run in 60 s',
      () {
    fakeAsync((async) {
      final container = ProviderContainer(retry: appProviderRetry);
      addTearDown(container.dispose);
      final p = failing(() => const AdminNotAuthorizedException());
      container.listen(p, (_, _) {});
      expect(container.read(p).isLoading, isTrue);
      async.flushMicrotasks();
      final state = container.read(p);
      expect(state.hasError, isTrue);
      expect(state.isLoading, isFalse,
          reason: 'a final answer must not sit in a retrying loading state');
      async.elapse(const Duration(seconds: 60));
      expect(runs, 1);
      expect(container.read(p).error, isA<AdminNotAuthorizedException>());
    });
  });

  test('a socket failure: exactly 3 runs by 1.5 s, then the error state', () {
    fakeAsync((async) {
      final container = ProviderContainer(retry: appProviderRetry);
      addTearDown(container.dispose);
      final p = failing(() => const SocketException('down'));
      container.listen(p, (_, _) {});
      async.flushMicrotasks();
      // While a retry is pending the provider reads loading AND has an error.
      expect(container.read(p).isLoading, isTrue);
      expect(container.read(p).hasError, isTrue);
      async.elapse(const Duration(milliseconds: 600));
      async.flushMicrotasks();
      expect(runs, 2);
      async.elapse(const Duration(milliseconds: 1000));
      async.flushMicrotasks();
      expect(runs, 3);
      expect(container.read(p).isLoading, isFalse);
      expect(container.read(p).hasError, isTrue);
      async.elapse(const Duration(seconds: 60));
      expect(runs, 3);
    });
  });

  test('(counter-case) without `retry:` the library default asks 11 times', () {
    fakeAsync((async) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final p = failing(() => const AdminNotAuthorizedException());
      container.listen(p, (_, _) {});
      for (var i = 0; i < 60; i++) {
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
      }
      expect(runs, 11, reason: 'proves the harness sees the ladder at all');
    });
  });
}
