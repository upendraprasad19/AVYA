// Android: a newer version on Google Play, offered by the update bar
// (docs/plans/play-update-prompt.md). Every answer of Play is held by the test:
// one that comes at once proves none of the races.

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/copy/play_update_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/play_update.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:in_app_update/in_app_update.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/play_answer.dart';

AppUpdateInfo _info({
  UpdateAvailability available = UpdateAvailability.updateAvailable,
  InstallStatus install = InstallStatus.unknown,
  bool flexible = true,
}) =>
    AppUpdateInfo(
      updateAvailability: available,
      immediateUpdateAllowed: true,
      immediateAllowedPreconditions: const [],
      flexibleUpdateAllowed: flexible,
      flexibleAllowedPreconditions: const [],
      availableVersionCode: 99,
      installStatus: install,
      packageName: 'p',
      clientVersionStalenessDays: 1,
      updatePriority: 0,
    );

final _none = _info(available: UpdateAvailability.updateNotAvailable);
final _ready = _info();
final _loading = _info(install: InstallStatus.downloading);
final _loaded = _info(install: InstallStatus.downloaded);

class _Play extends PlayUpdateApi {
  final looks = <Completer<AppUpdateInfo>>[];
  final starts = <Completer<AppUpdateResult>>[];
  final log = <String>[];
  final stream = StreamController<InstallStatus>.broadcast(sync: true);
  Object? startThrows;

  @override
  Future<AppUpdateInfo> check() {
    log.add('look');
    looks.add(Completer());
    return looks.last.future;
  }

  @override
  Future<AppUpdateResult> start() {
    log.add(stream.hasListener ? 'start' : 'start, nobody listens');
    if (startThrows case final e?) throw e;
    starts.add(Completer());
    return starts.last.future;
  }

  @override
  Future<void> complete() {
    log.add('complete');
    return Completer<void>().future;
  }

  @override
  Stream<InstallStatus> get events => stream.stream;
}

void main() {
  late Directory dir;
  late _Play play;
  late PlayUpdate update;
  var start = DateTime.utc(2031, 3, 4, 6);
  late bool front;
  late List<String> events;

  setUpAll(() async => dir = await setUpHiveForTests());
  // Not closed: that waits for the writes made in faked time, for ever.
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() {
    front = true;
    events = [];
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) => events.add('$op $message');
  });
  tearDown(() {
    resetTestClock();
    debugDefaultTargetPlatformOverride = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
  });

  /// In faked time, with a clock that runs with it. Each on a later day: what
  /// one hid is not hidden for the next (a write in faked time never ends, so
  /// nothing can be deleted after it).
  void run(void Function(FakeAsync time) body) => fakeAsync((time) {
        start = start.add(const Duration(days: 30));
        setTestClockTo(start);
        play = _Play();
        update = PlayUpdate(
            api: play,
            clock: () => start.add(time.elapsed),
            inFront: () => front);
        body(time);
        update.dispose();
        time.flushMicrotasks();
        expect(time.pendingTimers, isEmpty, reason: 'a timer outlived it');
      });

  void answer(FakeAsync time, Object what) {
    what is AppUpdateInfo
        ? play.looks.last.complete(what)
        : play.looks.last.completeError(what);
    time.flushMicrotasks();
  }

  void look(FakeAsync time, Object what) {
    unawaited(update.check());
    time.flushMicrotasks();
    answer(time, what);
  }

  /// A tap, its own look answered, Google's window open.
  void startDownload(FakeAsync time) {
    look(time, _ready);
    unawaited(update.act());
    time.flushMicrotasks();
    answer(time, _ready);
    expect(update.state, PlayUpdateState.downloading);
    expect(play.log, ['look', 'look', 'start']);
  }

  test('what a look at Play means', () {
    for (final (info, state) in [
      (_none, PlayUpdateState.none),
      (_ready, PlayUpdateState.available),
      (_info(flexible: false), PlayUpdateState.none),
      (_info(install: InstallStatus.pending), PlayUpdateState.downloading),
      (_loading, PlayUpdateState.downloading),
      (_info(install: InstallStatus.installing), PlayUpdateState.downloading),
      (_loaded, PlayUpdateState.downloaded),
      // After a restart of the app during or after a download.
      (
        _info(
            available: UpdateAvailability.developerTriggeredUpdateInProgress,
            install: InstallStatus.downloaded,
            flexible: false),
        PlayUpdateState.downloaded
      ),
      (
        _info(
            available: UpdateAvailability.developerTriggeredUpdateInProgress,
            install: InstallStatus.failed),
        PlayUpdateState.none
      ),
      (_info(install: InstallStatus.failed), PlayUpdateState.available),
      (_info(install: InstallStatus.canceled), PlayUpdateState.available),
    ]) {
      expect(stateFrom(info), state, reason: '$info');
    }
  });

  test('the bar stands there only with something to do, in its own words', () {
    run((time) {
      expect(update.showable, isFalse);
      look(time, _ready);
      expect((update.showable, update.restarts), (true, false));
      expect(update.words, PlayUpdateCopy.available);
      time.elapse(PlayUpdate.restAfterAnswer);
      look(time, _loading);
      expect(update.showable, isFalse);
      time.elapse(PlayUpdate.restWhileDownloading);
      answer(time, _loaded);
      expect((update.showable, update.restarts), (true, true));
      expect(update.words, PlayUpdateCopy.downloaded);
    });
  });

  test('rests 6 hours after an answer, half an hour without one', () {
    run((time) {
      void asksAfter(Duration rest, int before) {
        time.elapse(rest - const Duration(seconds: 1));
        unawaited(update.check());
        expect(play.looks, hasLength(before));
        time.elapse(const Duration(seconds: 1));
        unawaited(update.check());
        expect(play.looks, hasLength(before + 1));
      }

      look(time, _none);
      asksAfter(const Duration(hours: 6), 1);
      answer(time, PlatformException(code: 'TASK_FAILURE'));
      asksAfter(const Duration(minutes: 30), 2);
      answer(time, _none);
    });
  });

  test('not in the background, not on an iPhone', () {
    run((time) {
      front = false;
      unawaited(update.check());
      expect(play.log, isEmpty);
      front = true;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      unawaited(update.check());
      expect(play.log, isEmpty);
    });
  });

  test('no answer in ten seconds: no news, and a later one goes nowhere', () {
    run((time) {
      unawaited(update.check());
      time.elapse(PlayUpdate.timeLimit);
      answer(time, _ready);
      expect(update.state, PlayUpdateState.none);
      // The next look is not held up by it.
      time.elapse(PlayUpdate.restAfterNone);
      look(time, _ready);
      expect(update.state, PlayUpdateState.available);
    });
  });

  test('a failed look keeps what is known, and each fault is reported once', () {
    run((time) {
      look(time, _ready);
      for (final error in [
        PlatformException(code: 'TASK_FAILURE', message: '-10'),
        StateError('a status the plugin does not know'),
      ]) {
        time.elapse(PlayUpdate.restAfterAnswer);
        look(time, error);
        expect(update.state, PlayUpdateState.available);
      }
      time.elapse(PlayUpdate.restAfterAnswer);
      look(time, PlatformException(code: 'TASK_FAILURE', message: '-10'));
      expect(events, [
        'play_update_failed step=look code=TASK_FAILURE -10',
        'play_update_failed step=look type=StateError',
      ]);
    });
  });

  test('a tap looks again, then opens one window; a second tap does nothing',
      () {
    run((time) {
      look(time, _ready);
      unawaited(update.act());
      expect(update.busy, isTrue);
      unawaited(update.act());
      time.flushMicrotasks();
      expect(play.log, ['look', 'look']);
      answer(time, _ready);
      expect(play.log, ['look', 'look', 'start']);
      expect((update.busy, update.showable), (false, false));
    });
  });

  test('a tap during a look takes its answer', () {
    run((time) {
      look(time, _ready);
      time.elapse(PlayUpdate.restAfterAnswer);
      unawaited(update.check());
      unawaited(update.act());
      time.flushMicrotasks();
      expect(play.looks, hasLength(2));
      answer(time, _ready);
      expect(play.log.last, 'start');
    });
  });

  test('a tap on old news opens no window', () {
    for (final (now, state) in [
      (_none, PlayUpdateState.none),
      (_loading, PlayUpdateState.downloading),
      (_loaded, PlayUpdateState.downloaded),
    ]) {
      run((time) {
        look(time, _ready);
        String? line = 'not answered';
        unawaited(update.act().then((l) => line = l));
        answer(time, now);
        expect((update.state, line), (state, null));
        expect(play.log, ['look', 'look']);
      });
    }
  });

  test('a tap Play does not answer says so, and the bar stays', () {
    run((time) {
      look(time, _ready);
      String? line;
      unawaited(update.act().then((l) => line = l));
      time.elapse(PlayUpdate.timeLimit);
      expect(line, PlayUpdateCopy.noAnswer);
      expect((update.showable, update.busy), (true, false));
      expect(play.starts, isEmpty);
    });
  });

  test('no look while Google\'s window may be open', () {
    run((time) {
      startDownload(time);
      time.elapse(const Duration(minutes: 9));
      unawaited(update.check());
      expect(play.looks, hasLength(2));
    });
  });

  test('refused or cancelled: away until tomorrow', () {
    for (final end in <void Function()>[
      () => play.starts.last.complete(AppUpdateResult.userDeniedUpdate),
      () => play.stream.add(InstallStatus.canceled),
    ]) {
      run((time) {
        startDownload(time);
        end();
        time.flushMicrotasks();
        expect((update.state, update.showable),
            (PlayUpdateState.available, false));
        setTestClockTo(start.add(const Duration(days: 1)));
        expect(update.showable, isTrue);
      });
    }
  });

  test('failed: the bar is back at once for another try', () {
    final reported = <int>[];
    for (final end in <void Function()>[
      () => play.starts.last.complete(AppUpdateResult.inAppUpdateFailed),
      () => play.starts.last.completeError(PlatformException(code: 'x')),
      () => play.stream.add(InstallStatus.failed),
    ]) {
      run((time) {
        startDownload(time);
        end();
        time.flushMicrotasks();
        expect(
            (update.state, update.showable), (PlayUpdateState.available, true));
        reported.add(events.length);
      });
    }
    // The stream's own 'failed' carries no reason.
    expect(reported, [1, 2, 2]);
  });

  test('a start that throws at once counts as failed, and is reported', () {
    run((time) {
      look(time, _ready);
      play.startThrows = StateError('no activity');
      unawaited(update.act());
      answer(time, _ready);
      expect(
          (update.showable, update.busy, events.length), (true, false, 1));
    });
  });

  test('downloaded, by the stream or by the answer, or both', () {
    for (final ends in <List<void Function()>>[
      [() => play.stream.add(InstallStatus.downloaded)],
      [() => play.starts.last.complete(AppUpdateResult.success)],
      [
        () => play.stream.add(InstallStatus.downloading),
        () => play.stream.add(InstallStatus.downloaded),
        () => play.stream.add(InstallStatus.downloaded),
        () => play.starts.last.complete(AppUpdateResult.success),
      ],
    ]) {
      run((time) {
        startDownload(time);
        for (final end in ends) {
          end();
        }
        time.flushMicrotasks();
        expect((update.showable, update.restarts), (true, true));
      });
    }
  });

  test('what comes late does not take a download back', () {
    run((time) {
      startDownload(time);
      play.stream.add(InstallStatus.downloaded);
      play.stream
        ..add(InstallStatus.canceled)
        ..add(InstallStatus.failed)
        ..add(InstallStatus.downloading);
      play.starts.last.complete(AppUpdateResult.userDeniedUpdate);
      time.flushMicrotasks();
      expect((update.showable, update.restarts), (true, true));
    });
  });

  test('a look asked before the download ended does not take it back', () {
    run((time) {
      startDownload(time);
      time.elapse(PlayUpdate.restWhileDownloading);
      expect(play.looks, hasLength(3), reason: 'the timer asked');
      play.stream.add(InstallStatus.downloaded);
      answer(time, _loading);
      expect(update.state, PlayUpdateState.downloaded);
    });
  });

  test('downloaded is taken even after the app gave the download up', () {
    run((time) {
      startDownload(time);
      time.elapse(PlayUpdate.restWhileDownloading);
      answer(time, _ready);
      expect(update.state, PlayUpdateState.available);
      play.stream.add(InstallStatus.downloaded);
      expect(update.state, PlayUpdateState.downloaded);
    });
  });

  test('a silent download is looked at every ten minutes, and only then', () {
    run((time) {
      startDownload(time);
      time.elapse(PlayUpdate.restWhileDownloading);
      answer(time, _loading);
      time.elapse(PlayUpdate.restWhileDownloading);
      answer(time, PlatformException(code: 'offline'));
      time.elapse(PlayUpdate.restWhileDownloading);
      answer(time, _loaded);
      expect(play.looks, hasLength(5));
      time.elapse(const Duration(days: 1));
      expect(play.looks, hasLength(5));
    });
  });

  test('found on its way after a restart of the app: looked at too', () {
    run((time) {
      look(time, _loading);
      time.elapse(PlayUpdate.restWhileDownloading);
      expect(play.looks, hasLength(2));
      answer(time, _loaded);
      expect(update.restarts, isTrue);
    });
  });

  test('the timer leaves an app in the background alone; the return asks', () {
    run((time) {
      startDownload(time);
      front = false;
      time.elapse(const Duration(hours: 1));
      expect(play.looks, hasLength(2));
      front = true;
      look(time, _loading);
      time.elapse(PlayUpdate.restWhileDownloading);
      expect(play.looks, hasLength(4), reason: 'and it goes on');
      answer(time, _loaded);
    });
  });

  test('Restart looks, installs, and does not wait for an answer', () {
    run((time) {
      look(time, _loaded);
      var done = false;
      unawaited(update.act().then((_) => done = true));
      answer(time, _loaded);
      expect(play.log, ['look', 'look', 'complete']);
      expect((done, update.busy), (true, false));
      // Still here: the next look tells what is true.
      look(time, _ready);
      expect((update.showable, update.restarts), (true, false));
    });
  });

  test('two taps on Restart install once', () {
    run((time) {
      look(time, _loaded);
      unawaited(update.act());
      unawaited(update.act());
      answer(time, _loaded);
      expect(play.log, ['look', 'look', 'complete']);
    });
  });

  test('Restart on a download that is gone installs nothing', () {
    run((time) {
      look(time, _loaded);
      unawaited(update.act());
      answer(time, _ready);
      expect(play.log, ['look', 'look']);
      expect((update.showable, update.restarts), (true, false));
    });
  });

  test('the x hides either line for today', () {
    for (final info in [_ready, _loaded]) {
      run((time) {
        look(time, info);
        var told = 0;
        update.addListener(() => told++);
        update.dismiss();
        expect((update.showable, told), (false, 1));
        setTestClockTo(start.add(const Duration(days: 1)));
        expect(update.showable, isTrue);
      });
    }
  });

  group('the plugin itself', () {
    const methods = MethodChannel('de.ffuf.in_app_update/methods');
    const stream = EventChannel('de.ffuf.in_app_update/stateEvents');
    late final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() {
      messenger
        ..setMockMethodCallHandler(methods, null)
        ..setMockStreamHandler(stream, null);
    });

    test('a look, the window that lets the app go on, the restart, the stream',
        () async {
      final calls = <String>[];
      messenger
        ..setMockMethodCallHandler(methods, (call) async {
          calls.add(call.method);
          return call.method == 'checkForUpdate' ? playHasAnUpdate : null;
        })
        ..setMockStreamHandler(
            stream,
            MockStreamHandler.inline(
                onListen: (_, sink) => sink.success(11)));
      const api = PlayUpdateApi();
      expect(stateFrom(await api.check()), PlayUpdateState.available);
      expect(await api.start(), AppUpdateResult.success);
      await api.complete();
      expect(await api.events.first, InstallStatus.downloaded);
      expect(calls,
          ['checkForUpdate', 'startFlexibleUpdate', 'completeFlexibleUpdate']);
    });
  });

  test('by itself it looks only with the app in front', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    void become(List<AppLifecycleState> states) =>
        states.forEach(binding.handleAppLifecycleStateChanged);
    for (final (state, looks) in [
      (null, 1),
      ([AppLifecycleState.inactive], 0),
      ([AppLifecycleState.resumed], 1),
    ]) {
      if (state != null) become(state);
      final play = _Play();
      unawaited(PlayUpdate(api: play).check());
      expect(play.looks, hasLength(looks), reason: '$state');
      if (looks == 1) play.looks.single.complete(_none);
      await Future<void>.delayed(Duration.zero);
    }
  });

  test('one file talks to the plugin, and its version is exact', () {
    final users = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('package:in_app_update/'));
    expect(users.map((f) => f.path), ['lib/core/services/play_update.dart']);
    expect(File('pubspec.yaml').readAsLinesSync(),
        contains('  in_app_update: 4.2.5'));
  });
}
