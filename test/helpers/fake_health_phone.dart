import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _health = MethodChannel('flutter_health');
const _device = MethodChannel('dev.fluttercommunity.plus/device_info');

/// The phone's health store behind the `health` plugin, for tests: answers its
/// channel and writes down every call. (`Health().configure()` asks the device
/// plugin for its id, so that one is answered too.)
class FakeHealthPhone {
  final List<String> calls = [];
  bool granted = false;

  /// Left out while the rest is [granted]: 'STEPS' or 'WEIGHT'.
  String? without;

  /// It gives no answer to what is allowed, as an iPhone always does.
  bool silent = false;

  /// It cannot say what is allowed.
  bool confused = false;

  /// The call whose answer never comes, by the channel's name for it.
  String? hangsOn;

  /// What the question for the permission waits for.
  Future<void>? waitFor;
  int? steps = 4321;

  /// Last night's sleep.
  ({DateTime from, DateTime to})? slept;

  TestDefaultBinaryMessenger get _messenger =>
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  void install() {
    _messenger.setMockMethodCallHandler(
      _device,
      (_) async => <String, dynamic>{
        for (final k in const [
          'name', 'systemName', 'systemVersion', 'model', 'modelName',
          'localizedModel', 'identifierForVendor',
        ])
          k: 'x',
        for (final k in const [
          'freeDiskSize', 'totalDiskSize', 'physicalRamSize',
          'availableRamSize',
        ])
          k: 1,
        'isPhysicalDevice': true,
        'isiOSAppOnMac': false,
        'utsname': {
          for (final k in const [
            'sysname', 'nodename', 'release', 'version', 'machine',
          ])
            k: 'x',
        },
      },
    );
    _messenger.setMockMethodCallHandler(_health, (call) async {
      calls.add(call.method);
      if (call.method == 'getData') {
        calls.add('getData ${(call.arguments as Map)['dataTypeKey']}');
      }
      if (call.method == hangsOn) await Completer<void>().future;
      if (call.method == 'hasPermissions') await waitFor;
      return switch (call.method) {
        'hasPermissions' when confused => throw PlatformException(code: 'x'),
        'hasPermissions' when silent => null,
        'hasPermissions' => granted &&
            !((call.arguments as Map)['types'] as List).contains(without),
        'requestAuthorization' => granted,
        'getTotalStepsInInterval' => steps,
        'getData' when slept != null &&
            ('${(call.arguments as Map)['dataTypeKey']}').startsWith('SLEEP') => [
            {
              'value': slept!.to.difference(slept!.from).inMinutes,
              'date_from': slept!.from.millisecondsSinceEpoch,
              'date_to': slept!.to.millisecondsSinceEpoch,
              'source_id': 'x',
              'source_name': 'x',
            },
          ],
        _ => null,
      };
    });
  }

  void remove() {
    _messenger.setMockMethodCallHandler(_health, null);
    _messenger.setMockMethodCallHandler(_device, null);
  }
}
