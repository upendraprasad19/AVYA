// Scale phase 2a: who hands work to the request gate (SoT concept `request_gate`; Gate 9 requires this file by name).
// SOURCE SCAN, presence only; the behaviour is test/core/request_gate_test.dart and test/sync/request_gate_wiring_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _code(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) => l.contains('//') ? l.substring(0, l.indexOf('//')) : l)
    .join('\n');

int _count(String path, String what) => what.allMatches(_code(path)).length;

void main() {
  const services = 'lib/core/services';

  test('Supabase starts with the gate, and exactly one of the two retries', () {
    final code = _code('$services/supabase_service.dart');
    expect(code, contains('final gate = RequestGate.start('));
    expect(code, contains('httpClient: gate,'));
    expect(code, contains('PostgrestClientOptions(retryEnabled: gate == null)'));
  });

  test('what is background work, and nothing else', () {
    final marked = <String, int>{
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && _count(f.path, 'RequestGate.background(') > 0)
          f.path.replaceAll('\\', '/'): _count(f.path, 'RequestGate.background('),
    };
    expect(marked, {
      '$services/sync_coalescer.dart': 1, // every push after a write, and the daily summary
      '$services/sync/sync_restore_failure_collector.dart': 1, // the full restore
      '$services/sync_service.dart': 1, // the retry sweep
      'lib/features/auth/screens/splash_screen.dart': 1, // checkAndSync at launch
    });
  });

  test('what background work wakes on a screen is marked as foreground', () {
    expect(_count('$services/sync_service.dart', 'RequestGate.foreground('), 4); // two ticks, restore-complete, nutrition slots
    expect(_code('$services/sync_service.dart'), contains('RequestGate.foreground(() => _restoreCompleteController.add(null))'));
    expect(_code('$services/sync_service.dart'), contains('RequestGate.foreground(NutritionWriteService.invalidateAfterSync)'));
    expect(_code('$services/sync_service.dart'), contains('RequestGate.foreground(() => restoreGaveUpTick.value++)'));
    expect(_code('$services/sync/sync_nutrition.dart'), contains('RequestGate.foreground(NutritionWriteService.invalidateAfterSync)'));
  });

  test('the coach and a photo are sent again once at most', () {
    expect(_count('$services/ai_service.dart', 'maxColdStartRetries: _coachResends'), 3);
  });

  // Presence only: the text of the old Predictions is asked for nowhere.
  test('no file of the app sends a request for a prediction', () {
    // The word itself, however it reaches the request.
    final word = RegExp(r'''['"](future-)?prediction['"]''');
    expect({
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') && word.hasMatch(f.readAsStringSync()))
          f.path: word.allMatches(f.readAsStringSync()).length,
    }, {
      // A key that a JSON-shaped reply may hold.
      'lib/features/ai_coach/providers/ai_coach_provider.dart': 1,
    });
    expect(word.hasMatch("const kind = 'prediction';"), isTrue);
  });
}
