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

  /// It cannot say what is allowed.
  bool confused = false;

  /// The count never comes.
  bool hangs = false;
  int? steps = 4321;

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
      return switch (call.method) {
        'hasPermissions' when confused => throw PlatformException(code: 'x'),
        'hasPermissions' => granted &&
            !((call.arguments as Map)['types'] as List).contains(without),
        'requestAuthorization' => granted,
        'getTotalStepsInInterval' =>
          hangs ? await Completer<int?>().future : steps,
        _ => null,
      };
    });
  }

  void remove() {
    _messenger.setMockMethodCallHandler(_health, null);
    _messenger.setMockMethodCallHandler(_device, null);
  }
}
